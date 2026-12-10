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
end
