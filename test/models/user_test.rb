require "test_helper"

class UserTest < ActiveSupport::TestCase
  test "admins and guardians need a passkey unless granted an exception" do
    assert users(:admin).passkey_required?
    assert_not users(:guardian).passkey_required?, "guardian fixture has an exception"
    assert_not users(:priest).passkey_required?
  end

  test "an auth exception requires a recorded reason" do
    user = users(:admin)
    user.auth_exception = true
    assert_not user.valid?
    assert user.errors[:auth_exception_reason].any?
  end

  test "email addresses are normalized" do
    user = User.new(email_address: "  Fr.John@Example.ORG ")
    assert_equal "fr.john@example.org", user.email_address
  end

  test "a WebAuthn user handle is generated" do
    user = User.create!(name: "New", email_address: "new@example.org")
    assert user.webauthn_id.present?
  end

  test "priests manage visits at their own parish only" do
    assert users(:priest).can_manage_visit?(visits(:upcoming))
    assert_not users(:priest).can_manage_visit?(visits(:past))
    assert users(:guardian).can_manage_visit?(visits(:past))
  end

  test "TOTP secrets are encrypted at rest" do
    user = users(:priest)
    user.update!(otp_secret: "JBSWY3DPEHPK3PXP")
    raw = User.connection.select_value("SELECT otp_secret FROM users WHERE id = #{user.id}")
    assert_not_includes raw, "JBSWY3DPEHPK3PXP"
  end

  test "password authentication returns nil for unknown emails, missing digests and wrong passwords" do
    password = "correct horse battery staple"
    assert_equal users(:priest), User.authenticate_with_password(email_address: " Priest@Example.org ", password:)
    assert_nil User.authenticate_with_password(email_address: "priest@example.org", password: "wrong")
    assert_nil User.authenticate_with_password(email_address: "nobody@example.org", password:)
    assert_nil User.authenticate_with_password(email_address: "admin@example.org", password:)
    assert_nil User.authenticate_with_password(email_address: "priest@example.org", password: "")
  end

  test "password login needs the fallback to be allowed and TOTP enrolled" do
    priest = users(:priest)
    assert_not priest.password_login_allowed?, "no TOTP yet"
    priest.update!(otp_secret: ROTP::Base32.random, otp_enabled_at: Time.current)
    assert priest.password_login_allowed?

    admin = users(:admin)
    admin.update!(password: "correct horse battery staple", otp_secret: ROTP::Base32.random, otp_enabled_at: Time.current)
    assert_not admin.password_login_allowed?
  end

  test "TOTP codes are single use" do
    priest = users(:priest)
    secret = ROTP::Base32.random
    priest.update!(otp_secret: secret, otp_enabled_at: Time.current)
    code = ROTP::TOTP.new(secret).now

    assert priest.verify_otp!(code)
    assert_not priest.verify_otp!(code)
    assert_not priest.verify_otp!("not-a-code")
  end

  test "account setup is required until a usable credential exists" do
    admin = users(:admin)
    assert_not admin.account_setup_required?
    admin.passkey_credentials.destroy_all
    assert admin.account_setup_required?

    priest = users(:priest)
    assert priest.account_setup_required?, "password without TOTP is not usable"
    priest.update!(otp_secret: ROTP::Base32.random, otp_enabled_at: Time.current)
    assert_not priest.account_setup_required?
  end

  test "reset_credentials! removes passkeys, password, TOTP and sessions" do
    admin = users(:admin)
    admin.sessions.create!
    admin.update!(password: "correct horse battery staple", otp_secret: ROTP::Base32.random, otp_enabled_at: Time.current)

    admin.reset_credentials!
    admin.reload
    assert_empty admin.passkey_credentials
    assert_empty admin.sessions
    assert_nil admin.password_digest
    assert_not admin.otp_enabled?
  end

  test "demoting a guardian removes icon authority even if the stewardship remains" do
    guardian = users(:guardian)
    assert guardian.can_manage_icon?(icons(:pokrov))
    assert_includes Visit.manageable_by(guardian), visits(:past)

    guardian.update!(role: "priest", auth_exception: false, auth_exception_reason: nil)

    assert guardian.icon_stewardships.exists?, "stewardship row is kept"
    assert_not guardian.can_manage_icon?(icons(:pokrov))
    assert_empty Icon.manageable_by(guardian)
    assert_not_includes Visit.manageable_by(guardian), visits(:past)
    assert_not_includes Testimony.moderatable_by(guardian), testimonies(:approved)
  end
end
