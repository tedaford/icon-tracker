require "test_helper"

class AccountSetupTest < ActionDispatch::IntegrationTest
  setup do
    @priest = users(:priest)
  end

  test "users signed in with sign_in_as count as set up" do
    sign_in_as(@priest)
    get account_security_path
    assert_response :success
  end

  test "a fallback user without TOTP is forced to the setup page" do
    sign_in_as(@priest, setup_complete: false)

    get account_security_path
    assert_redirected_to account_setup_path

    get account_setup_path
    assert_response :success
    assert_select "a[href=?]", new_account_password_path
  end

  test "JSON requests get 403 until setup is done" do
    sign_in_as(@priest, setup_complete: false)
    get account_security_path, as: :json
    assert_response :forbidden
  end

  test "public pages stay reachable during setup" do
    sign_in_as(@priest, setup_complete: false)
    get root_path
    assert_response :success
  end

  test "enrolling password and TOTP completes setup" do
    sign_in_as(@priest, setup_complete: false)

    get new_account_password_path
    assert_response :success
    assert_select "svg"
    secret = session[:pending_otp_secret]

    post account_password_path, params: {
      password: "a brand new passphrase", password_confirmation: "a brand new passphrase",
      code: current_totp(secret)
    }
    assert_redirected_to account_security_path
    @priest.reload
    assert @priest.otp_enabled?
    assert @priest.authenticate_password("a brand new passphrase")
    assert_not @priest.account_setup_required?

    get account_security_path
    assert_response :success
  end

  test "enrollment rejects a wrong code, short password, or mismatched confirmation" do
    sign_in_as(@priest, setup_complete: false)
    get new_account_password_path
    secret = session[:pending_otp_secret]

    post account_password_path, params: { password: "a brand new passphrase", password_confirmation: "a brand new passphrase", code: "000000" }
    assert_redirected_to new_account_password_path
    post account_password_path, params: { password: "short", password_confirmation: "short", code: current_totp(secret) }
    assert_redirected_to new_account_password_path
    post account_password_path, params: { password: "a brand new passphrase", password_confirmation: "something else!!", code: current_totp(secret) }
    assert_redirected_to new_account_password_path

    assert_not @priest.reload.otp_enabled?
  end

  test "the enrollment code cannot then be used to sign in" do
    sign_in_as(@priest, setup_complete: false)
    get new_account_password_path
    secret = session[:pending_otp_secret]
    code = current_totp(secret)
    post account_password_path, params: { password: "a brand new passphrase", password_confirmation: "a brand new passphrase", code: }
    delete session_path

    sign_in_with_password(@priest, password: "a brand new passphrase", code:)
    assert_redirected_to new_session_totp_path
  end

  test "changing an enrolled password requires the current one" do
    enroll_totp(@priest)
    sign_in_as(@priest)
    get new_account_password_path
    secret = session[:pending_otp_secret]

    post account_password_path, params: {
      current_password: "wrong", password: "a brand new passphrase",
      password_confirmation: "a brand new passphrase", code: current_totp(secret)
    }
    assert_redirected_to new_account_password_path
    assert @priest.reload.authenticate_password(PASSWORD)
  end

  test "an admin without an exception cannot enroll a password" do
    admin = users(:admin)
    sign_in_as(admin)

    get new_account_password_path
    assert_redirected_to account_security_path
    post account_password_path, params: { password: "a brand new passphrase", password_confirmation: "a brand new passphrase", code: "123456" }
    assert_redirected_to account_security_path
    assert_nil admin.reload.password_digest
  end

  test "the password can be removed only when a passkey remains" do
    enroll_totp(@priest)
    sign_in_as(@priest)

    delete account_password_path
    assert_match(/Add a passkey/, flash[:alert])
    assert @priest.reload.otp_enabled?

    register_passkey(webauthn_client)
    delete account_password_path
    @priest.reload
    assert_nil @priest.password_digest
    assert_not @priest.otp_enabled?
  end

  test "revoking a guardian's exception forces passkey setup on the next request" do
    guardian = users(:guardian)
    enroll_totp(guardian)
    sign_in_as(guardian)
    get account_security_path
    assert_response :success

    guardian.revoke_auth_exception!
    get account_security_path
    assert_redirected_to account_setup_path
  end

  test "a disabled user's existing session stops working" do
    sign_in_as(@priest)
    @priest.disable!

    get account_security_path
    assert_redirected_to new_session_path
  end

  test "a disabled user's session is rejected even if it still exists" do
    sign_in_as(@priest)
    @priest.update_column(:disabled_at, Time.current)

    get account_security_path
    assert_redirected_to new_session_path
    assert_equal 0, @priest.sessions.count
  end

  test "sessions expire after the TTL" do
    sign_in_as(@priest)

    travel Authentication::SESSION_TTL + 1.day do
      get account_security_path
      assert_redirected_to new_session_path
    end
  end
end
