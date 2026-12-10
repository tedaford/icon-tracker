require "test_helper"

class PasswordLoginTest < ActionDispatch::IntegrationTest
  setup do
    @priest = users(:priest)
    @secret = enroll_totp(@priest)
  end

  test "password then TOTP signs a priest in" do
    post session_path, params: { email_address: @priest.email_address, password: PASSWORD }
    follow_redirect!
    assert_response :success
    assert_select "input[name=code][autocomplete=one-time-code]"

    post session_totp_path, params: { code: current_totp(@secret) }

    assert_redirected_to root_url
    assert cookies[:session_id].present?
    assert_equal 1, @priest.sessions.count
  end

  test "returns to the page the user first asked for" do
    get account_security_path
    assert_redirected_to new_session_path

    sign_in_with_password(@priest, code: current_totp(@secret))
    assert_redirected_to account_security_url
  end

  test "a wrong TOTP code does not sign in" do
    sign_in_with_password(@priest, code: "000000")

    assert_redirected_to new_session_totp_path
    assert cookies[:session_id].blank?
    assert_equal 0, @priest.sessions.count
  end

  test "a TOTP code cannot be reused" do
    code = current_totp(@secret)
    sign_in_with_password(@priest, code:)
    assert_redirected_to root_url
    delete session_path

    sign_in_with_password(@priest, code:)
    assert_redirected_to new_session_totp_path
    assert_equal 0, @priest.sessions.count
  end

  test "the TOTP step expires" do
    post session_path, params: { email_address: @priest.email_address, password: PASSWORD }

    travel 6.minutes do
      post session_totp_path, params: { code: current_totp(@secret) }
    end
    assert_redirected_to new_session_path
    assert_equal 0, @priest.sessions.count
  end

  test "the TOTP step needs a password step first" do
    post session_totp_path, params: { code: current_totp(@secret) }
    assert_redirected_to new_session_path
    assert_equal 0, @priest.sessions.count
  end

  test "a password without TOTP enrolled does not sign in" do
    @priest.update!(otp_secret: nil, otp_enabled_at: nil)
    post session_path, params: { email_address: @priest.email_address, password: PASSWORD }

    assert_redirected_to new_session_path
    assert_equal Authentication::GENERIC_FAILURE, flash[:alert]
  end

  test "unknown emails get the same generic error" do
    post session_path, params: { email_address: "nobody@example.org", password: PASSWORD }

    assert_redirected_to new_session_path
    assert_equal Authentication::GENERIC_FAILURE, flash[:alert]
  end

  test "an admin without an exception cannot use a password, even with a digest and TOTP" do
    admin = users(:admin)
    admin.update!(password: PASSWORD)
    secret = enroll_totp(admin)

    post session_path, params: { email_address: admin.email_address, password: PASSWORD }
    assert_redirected_to new_session_path
    assert_equal Authentication::GENERIC_FAILURE, flash[:alert]

    post session_totp_path, params: { code: current_totp(secret) }
    assert_redirected_to new_session_path
    assert_equal 0, admin.sessions.count
  end

  test "a guardian with an exception can use password + TOTP" do
    guardian = users(:guardian)
    secret = enroll_totp(guardian)

    sign_in_with_password(guardian, code: current_totp(secret))
    assert_redirected_to root_url
    assert_equal 1, guardian.sessions.count
  end

  test "revoking the exception between the steps blocks the TOTP step" do
    guardian = users(:guardian)
    secret = enroll_totp(guardian)

    post session_path, params: { email_address: guardian.email_address, password: PASSWORD }
    assert_redirected_to new_session_totp_path
    guardian.revoke_auth_exception!

    post session_totp_path, params: { code: current_totp(secret) }
    assert_equal 0, guardian.sessions.count
  end

  test "a disabled user cannot sign in with a password" do
    @priest.disable!

    post session_path, params: { email_address: @priest.email_address, password: PASSWORD }
    assert_redirected_to new_session_path
    assert_equal Authentication::GENERIC_FAILURE, flash[:alert]
  end

  test "the session is reset on sign-in" do
    post session_path, params: { email_address: @priest.email_address, password: PASSWORD }
    first_session_cookie = cookies["_icon_tracker_session"]

    post session_totp_path, params: { code: current_totp(@secret) }
    assert_not_equal first_session_cookie, cookies["_icon_tracker_session"]
  end

  test "the session cookie is httponly and same-site lax" do
    sign_in_with_password(@priest, code: current_totp(@secret))

    cookie = Array(response.headers["Set-Cookie"]).join("\n").lines.find { |line| line.start_with?("session_id=") }
    assert_match(/httponly/i, cookie)
    assert_match(/samesite=lax/i, cookie)
  end

  test "password sign-in is rate limited" do
    with_rate_limiting do
      10.times { post session_path, params: { email_address: @priest.email_address, password: "wrong" } }
      post session_path, params: { email_address: @priest.email_address, password: PASSWORD }

      assert_redirected_to new_session_path
      assert_match(/Too many attempts/, flash[:alert])
    end
  end

  test "TOTP guesses are rate limited per pending user" do
    with_rate_limiting do
      post session_path, params: { email_address: @priest.email_address, password: PASSWORD }
      5.times { post session_totp_path, params: { code: "000000" } }
      post session_totp_path, params: { code: current_totp(@secret) }

      assert_redirected_to new_session_path
      assert_match(/Too many attempts/, flash[:alert])
      assert_equal 0, @priest.sessions.count
    end
  end
end
