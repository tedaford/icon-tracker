require "test_helper"

class InvitationTest < ActiveSupport::TestCase
  test "stores only a digest of the token" do
    invitation = Invitation.create!(name: "X", email_address: "x@example.org", invited_by: users(:admin))
    assert invitation.token.present?
    assert_not_equal invitation.token, invitation.token_digest
    assert_equal invitation, Invitation.find_pending_by_token(invitation.token)
  end

  test "expired invitations are not found" do
    invitation = invitations(:pending_priest)
    invitation.update!(expires_at: 1.minute.ago)
    assert_nil Invitation.find_pending_by_token("test-invitation-token")
  end
end
