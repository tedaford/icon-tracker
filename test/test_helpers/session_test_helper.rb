require "webauthn/fake_client"

module SessionTestHelper
  # Signs +user+ in by planting a session cookie, skipping the passkey and
  # password ceremonies.
  #
  # By default the user counts as fully set up: if they hold no usable
  # credential, a placeholder passkey is added so the forced-setup redirect
  # does not get in the way. Pass setup_complete: false to test that redirect.
  def sign_in_as(user, setup_complete: true)
    if setup_complete && user.account_setup_required?
      user.passkey_credentials.create!(
        external_id: "test-passkey-#{SecureRandom.hex(8)}",
        public_key: "test-placeholder-public-key",
        nickname: "Test passkey"
      )
    end

    Current.session = user.sessions.create!

    ActionDispatch::TestRequest.create.cookie_jar.tap do |cookie_jar|
      cookie_jar.signed[:session_id] = Current.session.id
      cookies["session_id"] = cookie_jar[:session_id]
    end
  end

  def sign_out
    Current.session&.destroy!
    cookies.delete("session_id")
  end
end

# Helpers for exercising the real sign-in ceremonies in integration tests.
module AuthCeremonyTestHelper
  WEBAUTHN_ORIGIN = "http://localhost:3000"
  PASSWORD = "correct horse battery staple"

  def webauthn_client = WebAuthn::FakeClient.new(WEBAUTHN_ORIGIN)

  # Runs the registration ceremony for the signed-in user.
  def register_passkey(client, nickname: "My phone")
    post options_account_passkeys_path, as: :json
    challenge = response.parsed_body.fetch("challenge")
    credential = client.create(challenge:, rp_id: "localhost", user_verified: true)
    post account_passkeys_path, params: { credential:, nickname: }, as: :json
  end

  # Runs the authentication ceremony. Pass email: to request options for a
  # known user; pass user: to have the authenticator return its user handle
  # (as a discoverable credential does).
  def sign_in_with_passkey(client, email: nil, user: nil, user_verified: true)
    post options_session_passkey_path, params: { email_address: email }.compact, as: :json
    challenge = response.parsed_body.fetch("challenge")
    user_handle = WebAuthn.standard_encoder.decode(user.webauthn_id) if user
    assertion = client.get(challenge:, rp_id: "localhost", user_verified:, user_handle:)
    post session_passkey_path, params: { credential: assertion }, as: :json
  end

  def enroll_totp(user)
    ROTP::Base32.random.tap do |secret|
      user.update!(otp_secret: secret, otp_enabled_at: Time.current, otp_last_used_at: nil)
    end
  end

  def current_totp(secret, at: Time.current) = ROTP::TOTP.new(secret).at(at)

  def sign_in_with_password(user, password: PASSWORD, code: nil)
    post session_path, params: { email_address: user.email_address, password: }
    post session_totp_path, params: { code: } if code
  end

  # Rate limits count in Rails.cache, which is a null store in tests. Back
  # it with a memory store for the duration of the block.
  def with_rate_limiting
    memory = ActiveSupport::Cache::MemoryStore.new
    Rails.cache.define_singleton_method(:increment) { |*args, **options| memory.increment(*args, **options) }
    yield
  ensure
    Rails.cache.singleton_class.remove_method(:increment)
  end
end

ActiveSupport.on_load(:action_dispatch_integration_test) do
  include SessionTestHelper
  include AuthCeremonyTestHelper
end
