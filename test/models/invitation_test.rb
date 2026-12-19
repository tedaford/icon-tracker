require "test_helper"

class InvitationTest < ActiveSupport::TestCase
  test "stores only a digest of the token" do
    invitation = Invitation.create!(name: "X", email_address: "x@example.org", invited_by: users(:admin))
    assert invitation.token.present?
    assert_not_equal invitation.token, invitation.token_digest
    assert_equal invitation, Invitation.find_pending_by_token(invitation.token)
  end

  test "the email language is one of the interface languages, English by default" do
    invitation = Invitation.new(name: "X", email_address: "x@example.org", invited_by: users(:admin))
    assert_equal "en", invitation.locale
    assert invitation.valid?

    invitation.locale = "ru"
    assert invitation.valid?

    invitation.locale = "de"
    assert_not invitation.valid?
    assert invitation.errors[:locale].any?
  end

  test "a guardian's limits are explained in Russian" do
    invitation = Invitation.new(name: "X", email_address: "x@example.org", role: "guardian",
      icon: icons(:pokrov), invited_by: users(:guardian))

    I18n.with_locale(:ru) do
      assert_not invitation.valid?
      assert_includes invitation.errors.full_messages, "Роль может быть только «священник», если приглашает хранитель иконы"
      assert_includes invitation.errors.full_messages, "Икона может назначить только администратор"
      assert_includes invitation.errors.full_messages, "Приход нужно выбрать, если приглашает хранитель иконы"
    end
  end

  test "the scope label uses the icon's Russian name in Russian" do
    icons(:pokrov).update!(name_ru: "Покровская икона Божией Матери")
    invitation = Invitation.new(icon: icons(:pokrov), parish: parishes(:st_nicholas))

    assert_equal "#{icons(:pokrov).name}, #{parishes(:st_nicholas).name}", invitation.scope_label
    assert_equal "Покровская икона Божией Матери, #{parishes(:st_nicholas).name}",
      I18n.with_locale(:ru) { invitation.scope_label }
    assert_equal "Без иконы и прихода", I18n.with_locale(:ru) { Invitation.new.scope_label }
  end

  test "expired invitations are not found" do
    invitation = invitations(:pending_priest)
    invitation.update!(expires_at: 1.minute.ago)
    assert_nil Invitation.find_pending_by_token("test-invitation-token")
  end

  test "accepting grants the scope and can only happen once" do
    invitation = invitations(:pending_priest)
    user = invitation.accept!

    assert user.persisted?
    assert_includes user.parishes, parishes(:st_nicholas)
    assert_nil invitation.accept!
  end

  test "admins can invite any role; guardians only priests with a parish; priests nobody" do
    assert_equal User::ROLES, Invitation.assignable_roles_for(users(:admin))
    assert_equal %w[priest], Invitation.assignable_roles_for(users(:guardian))
    assert_empty Invitation.assignable_roles_for(users(:priest))

    assert Invitation.new(name: "A", email_address: "a@example.org", role: "admin", invited_by: users(:admin)).valid?
    assert Invitation.new(name: "B", email_address: "b@example.org", parish: parishes(:st_nicholas), invited_by: users(:guardian)).valid?
    assert_not Invitation.new(name: "C", email_address: "c@example.org", parish: parishes(:st_nicholas), invited_by: users(:priest)).valid?
  end

  test "disabled accounts cannot be invited" do
    users(:other_priest).disable!
    invitation = Invitation.new(name: "P", email_address: users(:other_priest).email_address, invited_by: users(:admin))
    assert_not invitation.valid?
    assert invitation.errors[:email_address].any?
  end

  test "only guardian invitations may carry an icon scope" do
    invitation = Invitation.new(name: "P", email_address: "p@example.org", role: "priest",
      icon: icons(:pokrov), invited_by: users(:admin))
    assert_not invitation.valid?
    assert invitation.errors[:icon].any?

    invitation.role = "guardian"
    assert invitation.valid?, invitation.errors.full_messages.to_sentence
  end

  test "testimony contact and TOTP codes are filtered from logs" do
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    filtered = filter.filter("testimony" => { "contact" => "me@example.org" }, "code" => "123456")
    assert_equal "[FILTERED]", filtered["testimony"]["contact"]
    assert_equal "[FILTERED]", filtered["code"]
  end
end
