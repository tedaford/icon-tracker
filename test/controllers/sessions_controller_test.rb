require "test_helper"

class SessionsControllerTest < ActionDispatch::IntegrationTest
  setup { @user = users(:priest) }

  test "new" do
    get new_session_path
    assert_response :success
    assert_select "button", text: "Sign in with a passkey"
  end

  test "a password alone never signs in; it leads to the TOTP step" do
    enroll_totp(@user)
    post session_path, params: { email_address: @user.email_address, password: PASSWORD }

    assert_redirected_to new_session_totp_path
    assert cookies[:session_id].blank?
  end

  test "create with invalid credentials" do
    enroll_totp(@user)
    post session_path, params: { email_address: @user.email_address, password: "wrong" }

    assert_redirected_to new_session_path
    assert_equal Authentication.generic_failure, flash[:alert]
    assert_equal "That didn't work. Check your details and try again.", flash[:alert]
    assert cookies[:session_id].blank?
  end

  test "destroy" do
    sign_in_as(users(:priest))

    delete session_path

    assert_redirected_to new_session_path
    assert_empty cookies[:session_id]
  end

  test "signing out is possible before setup is finished" do
    sign_in_as(users(:admin).tap { |u| u.passkey_credentials.delete_all }, setup_complete: false)

    delete session_path
    assert_redirected_to new_session_path
  end
end
