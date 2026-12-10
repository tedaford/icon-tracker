require "test_helper"

class PasskeyTest < ActionDispatch::IntegrationTest
  setup do
    @admin = users(:admin)
    PasskeyCredential.where(user: @admin).delete_all
    # Fixture handles are not valid base64url; real ones are generated.
    @admin.update!(webauthn_id: WebAuthn.generate_user_id)
    @client = webauthn_client
  end

  test "an admin without a passkey is forced to set one up" do
    sign_in_as(@admin, setup_complete: false)

    get account_security_path
    assert_redirected_to account_setup_path

    get account_setup_path
    assert_response :success
    assert_select "legend", "Add a passkey"
    assert_select "a[href=?]", new_account_password_path, count: 0
  end

  test "registering a passkey stores it and completes setup" do
    sign_in_as(@admin, setup_complete: false)

    register_passkey(@client, nickname: "Office laptop")
    assert_response :success
    assert_equal account_security_url, response.parsed_body["redirect_to"]

    passkey = @admin.passkey_credentials.sole
    assert_equal "Office laptop", passkey.nickname
    assert passkey.public_key.present?

    get account_security_path
    assert_response :success
    assert_select "input[value=?]", "Office laptop"
  end

  test "registration options exclude existing passkeys and require a discoverable credential" do
    sign_in_as(@admin, setup_complete: false)
    register_passkey(@client)

    post options_account_passkeys_path, as: :json
    options = response.parsed_body
    assert_equal [ @admin.passkey_credentials.sole.external_id ], options["excludeCredentials"].pluck("id")
    assert_equal "required", options.dig("authenticatorSelection", "residentKey")
    assert_equal @admin.webauthn_id, options.dig("user", "id")
    assert_equal "Icon Tracker", options.dig("rp", "name")
  end

  test "registration fails against the wrong challenge" do
    sign_in_as(@admin, setup_complete: false)

    post options_account_passkeys_path, as: :json
    credential = @client.create(challenge: WebAuthn.standard_encoder.encode(SecureRandom.random_bytes(32)), rp_id: "localhost", user_verified: true)
    post account_passkeys_path, params: { credential:, nickname: "Phone" }, as: :json

    assert_response :unprocessable_content
    assert_empty @admin.passkey_credentials
  end

  test "registration fails from another origin" do
    sign_in_as(@admin, setup_complete: false)

    register_passkey(WebAuthn::FakeClient.new("https://evil.example"))
    assert_response :unprocessable_content
    assert_empty @admin.passkey_credentials
  end

  test "registration requires user verification" do
    sign_in_as(@admin, setup_complete: false)

    post options_account_passkeys_path, as: :json
    credential = @client.create(challenge: response.parsed_body["challenge"], rp_id: "localhost", user_verified: false)
    post account_passkeys_path, params: { credential:, nickname: "Key" }, as: :json
    assert_response :unprocessable_content
  end

  test "registration needs a signed-in user" do
    post options_account_passkeys_path, as: :json
    assert_response :unauthorized
  end

  test "usernameless sign-in with a discoverable passkey" do
    register_for(@admin)

    sign_in_with_passkey(@client, user: @admin)
    assert_response :success
    assert_equal root_url, response.parsed_body["redirect_to"]
    assert cookies[:session_id].present?

    passkey = @admin.passkey_credentials.sole
    assert passkey.sign_count.positive?
    assert passkey.last_used_at.present?

    get account_security_path
    assert_response :success
  end

  test "sign-in after entering an email lists that user's passkeys" do
    register_for(@admin)

    post options_session_passkey_path, params: { email_address: @admin.email_address }, as: :json
    assert_equal [ @admin.passkey_credentials.sole.external_id ], response.parsed_body["allowCredentials"].pluck("id")

    sign_in_with_passkey(@client, email: @admin.email_address)
    assert_response :success
    assert_equal 1, @admin.sessions.count
  end

  test "an unknown email gets a stable decoy credential, so accounts can't be enumerated" do
    post options_session_passkey_path, params: { email_address: "nobody@example.org" }, as: :json
    assert_response :success
    decoy = response.parsed_body["allowCredentials"].pluck("id")
    assert_equal 1, decoy.size
    assert_equal 22, decoy.first.length, "same length as a real 16-byte credential id"

    post options_session_passkey_path, params: { email_address: "nobody@example.org" }, as: :json
    assert_equal decoy, response.parsed_body["allowCredentials"].pluck("id")

    post options_session_passkey_path, as: :json
    assert_empty response.parsed_body["allowCredentials"], "usernameless request"
  end

  test "sign count is checked to catch cloned authenticators" do
    register_for(@admin)
    @admin.passkey_credentials.sole.update!(sign_count: 1_000)

    sign_in_with_passkey(@client)
    assert_response :unprocessable_content
    assert_equal 0, @admin.sessions.count
  end

  test "a user handle belonging to someone else is rejected" do
    register_for(@admin)
    other = users(:priest)
    other.update!(webauthn_id: WebAuthn.generate_user_id)

    sign_in_with_passkey(@client, user: other)
    assert_response :unprocessable_content
    assert_equal 0, other.sessions.count
    assert_equal 0, @admin.sessions.count
  end

  test "sign-in requires user verification" do
    register_for(@admin)

    sign_in_with_passkey(@client, user_verified: false)
    assert_response :unprocessable_content
  end

  test "a challenge can only be used once" do
    register_for(@admin)

    post options_session_passkey_path, as: :json
    challenge = response.parsed_body["challenge"]
    assertion = @client.get(challenge:, rp_id: "localhost", user_verified: true)
    post session_passkey_path, params: { credential: assertion }, as: :json
    assert_response :success
    delete session_path

    post session_passkey_path, params: { credential: assertion }, as: :json
    assert_response :unprocessable_content
  end

  test "a disabled user cannot sign in with a passkey" do
    register_for(@admin)
    @admin.disable!

    sign_in_with_passkey(@client)
    assert_response :unprocessable_content
    assert_equal 0, @admin.sessions.count
  end

  test "malformed credentials fail cleanly" do
    post options_session_passkey_path, as: :json
    post session_passkey_path, params: { credential: { id: "x", rawId: "x", type: "public-key", response: { clientDataJSON: "!!" } } }, as: :json
    assert_response :unprocessable_content
  end

  test "passkeys can be renamed and removed, but not the last required one" do
    register_for(@admin)
    sign_in_as(@admin)
    register_passkey(webauthn_client, nickname: "Backup key")
    first, second = @admin.passkey_credentials.order(:created_at).to_a

    patch account_passkey_path(first), params: { passkey_credential: { nickname: "Phone" } }
    assert_equal "Phone", first.reload.nickname

    delete account_passkey_path(second)
    assert_redirected_to account_security_path
    assert_not PasskeyCredential.exists?(second.id)

    delete account_passkey_path(first)
    assert_redirected_to account_security_path
    assert_match(/can't remove the last one/, flash[:alert])
    assert PasskeyCredential.exists?(first.id)
  end

  test "a priest may remove their only passkey" do
    priest = users(:priest)
    enroll_totp(priest)
    sign_in_as(priest)
    register_passkey(@client)

    delete account_passkey_path(priest.passkey_credentials.sole)
    assert_empty priest.passkey_credentials
  end

  test "users cannot touch other users' passkeys" do
    sign_in_as(users(:priest))
    victim = users(:admin).passkey_credentials.create!(external_id: "victim", public_key: "pk", nickname: "Victim")

    delete account_passkey_path(victim)
    assert_response :not_found
    assert PasskeyCredential.exists?(victim.id)
  end

  test "passkey endpoints are rate limited" do
    with_rate_limiting do
      20.times { post options_session_passkey_path, as: :json }
      post options_session_passkey_path, as: :json
      assert_response :too_many_requests
    end
  end

  private
    # Registers a passkey for +user+ on @client through the real ceremony,
    # then signs out again.
    def register_for(user)
      sign_in_as(user, setup_complete: false)
      register_passkey(@client)
      assert_response :success
      delete session_path
      user.sessions.delete_all
    end
end
