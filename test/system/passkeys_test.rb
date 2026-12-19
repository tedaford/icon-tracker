require "application_system_test_case"

# Real passkey ceremonies in a browser: the Stimulus passkey controller calls
# navigator.credentials.create()/get(), which a WebDriver virtual
# authenticator answers like a phone or laptop would. The integration tests
# cover the server side with a fake client; these prove the JavaScript, the
# CSP and the server agree end to end.
class PasskeysTest < ApplicationSystemTestCase
  GUARDIAN_EMAIL = "new.guardian@example.org".freeze

  test "an invited guardian creates a passkey and signs back in with it" do
    authenticator = add_virtual_authenticator
    accept_guardian_invitation

    create_passkey "Laptop"
    assert_passkey_listed "Laptop"
    user = User.find_by!(email_address: GUARDIAN_EMAIL)
    assert_equal 1, user.passkey_credentials.count
    assert_equal 1, authenticator.credentials.size

    sign_out
    visit new_session_path
    click_on "Sign in with a passkey"

    assert_signed_in
    assert_not_nil user.passkey_credentials.sole.reload.last_used_at
    assert_empty browser_console_errors
  end

  test "signing in with an email address first, then the passkey" do
    add_virtual_authenticator
    accept_guardian_invitation
    create_passkey "Phone"
    assert_passkey_listed "Phone"
    sign_out

    visit new_session_path
    fill_in "Email address", with: GUARDIAN_EMAIL
    click_on "Continue with passkey"

    assert_signed_in
  end

  test "the same device cannot register a second passkey, another device can" do
    first_device = add_virtual_authenticator
    accept_guardian_invitation
    create_passkey "Laptop"
    assert_passkey_listed "Laptop"

    create_passkey "Laptop again"
    assert_selector "[role=alert]", text: "This device already has a passkey for your account."
    assert_equal 1, User.find_by!(email_address: GUARDIAN_EMAIL).passkey_credentials.count

    first_device.remove!
    @virtual_authenticators.delete(first_device)
    add_virtual_authenticator
    create_passkey "Phone"

    assert_passkey_listed "Phone"
    assert_passkey_listed "Laptop"
    assert_equal 2, User.find_by!(email_address: GUARDIAN_EMAIL).passkey_credentials.count
  end

  test "cancelling the passkey prompt shows a message and signs no one in" do
    with_declining_authenticator do
      visit new_session_path
      click_on "Sign in with a passkey"

      assert_selector "[role=alert]", text: "The passkey request was cancelled or timed out.", wait: 10
      assert_button "Sign in with a passkey", disabled: false
      assert_no_button "Sign out"
    end
  end

  test "in Russian, a cancelled passkey prompt says so in Russian" do
    with_declining_authenticator do
      visit new_session_path(locale: "ru")
      click_on "Войти с ключом доступа"

      assert_selector "[role=alert]", text: "Запрос ключа доступа отменён или время ожидания истекло.", wait: 10
      assert_button "Войти с ключом доступа", disabled: false
      assert_no_button "Выйти"
      assert_empty browser_console_errors
    end
  end

  test "a passkey removed from the account no longer signs in" do
    add_virtual_authenticator
    accept_guardian_invitation
    create_passkey "Laptop"
    assert_passkey_listed "Laptop"
    sign_out

    # The device still holds the credential, but the server forgot it (for
    # example after a new invitation replaced the account's passkeys).
    User.find_by!(email_address: GUARDIAN_EMAIL).passkey_credentials.delete_all
    visit new_session_path
    click_on "Sign in with a passkey"

    assert_selector "[role=alert]", text: Authentication.generic_failure
    assert_no_button "Sign out"
  end

  test "an account that has to set up sign-in cannot skip to the management area" do
    add_virtual_authenticator
    accept_guardian_invitation

    visit manage_root_path
    assert_selector "h1", text: "Set up how you sign in"
  end

  private

  # A guardian with a registered passkey, signed out, whose device now
  # declines every passkey prompt.
  def with_declining_authenticator
    add_virtual_authenticator
    accept_guardian_invitation
    create_passkey "Laptop"
    assert_passkey_listed "Laptop"
    sign_out

    @virtual_authenticators.each(&:remove!)
    @virtual_authenticators.clear
    add_virtual_authenticator(user_consenting: false)
    # Chrome treats a declined prompt like one nobody answered: the request
    # fails when its timeout runs out. Shorten that from two minutes.
    timeout = WebAuthn.configuration.credential_options_timeout
    WebAuthn.configuration.credential_options_timeout = 1_000
    yield
  ensure
    WebAuthn.configuration.credential_options_timeout = timeout if timeout
  end

  def accept_guardian_invitation
    invitation = Invitation.create!(email_address: GUARDIAN_EMAIL, name: "New Guardian", role: "guardian",
      icon: icons(:pokrov), invited_by: users(:admin))
    visit invitation_acceptance_path(token: invitation.token)
    click_on "Accept invitation"
    assert_selector "h1", text: "Set up how you sign in"
  end

  def create_passkey(nickname)
    fill_in "Name for this passkey", with: nickname
    click_on "Create passkey"
  end

  def assert_passkey_listed(nickname)
    assert_selector "h1", text: "Account security"
    assert_field "Name", with: nickname
  end

  def assert_signed_in
    within("header") { assert_button "Sign out" }
    assert_no_current_path new_session_path
  end

  def sign_out
    within("header") { click_on "Sign out" }
    assert_no_button "Sign out"
  end
end
