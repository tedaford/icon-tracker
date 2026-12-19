require "test_helper"

class InvitationFlowTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper

  TOKEN = "test-invitation-token" # matches test/fixtures/invitations.yml

  test "accepting an invitation creates the user, grants the scope and starts setup" do
    invitation = invitations(:pending_priest)

    get invitation_acceptance_path(token: TOKEN)
    assert_redirected_to invitation_acceptance_path, "token is moved out of the URL"
    follow_redirect!
    assert_response :success
    assert_select "button", "Accept invitation"

    assert_difference -> { User.count } do
      post invitation_acceptance_path
    end
    assert_redirected_to account_setup_path

    user = User.find_by!(email_address: "newpriest@example.org")
    assert user.priest?
    assert_equal "New Priest", user.name
    assert_equal users(:guardian), user.invited_by
    assert_includes user.parishes, parishes(:st_nicholas)
    assert invitation.reload.accepted_at.present?
    assert_equal 1, user.sessions.count

    follow_redirect!
    assert_response :success
    get account_security_path
    assert_redirected_to account_setup_path, "no credential yet"
  end

  test "the acceptance page escapes the names it interpolates, in every language" do
    invitations(:pending_priest).update!(name: "<em>New</em> Priest")
    users(:guardian).update!(name: "<b>Nectarios</b>")

    [ "en", "ru" ].each do |locale|
      get invitation_acceptance_path(token: TOKEN, locale:)
      follow_redirect!

      assert_select "strong", "<em>New</em> Priest"
      assert_select "p em", count: 0
      assert_select "p b", count: 0
      assert_includes response.body, "&lt;b&gt;Nectarios&lt;/b&gt;"
    end
  end

  test "an invitation can be used only once" do
    get invitation_acceptance_path(token: TOKEN)
    post invitation_acceptance_path
    delete session_path

    get invitation_acceptance_path(token: TOKEN)
    follow_redirect!
    assert_redirected_to new_session_path
    assert_match(/invalid or has expired/, flash[:alert])
  end

  test "expired and bogus tokens are rejected" do
    invitations(:pending_priest).update!(expires_at: 1.minute.ago)
    get invitation_acceptance_path(token: TOKEN)
    follow_redirect!
    assert_redirected_to new_session_path

    get invitation_acceptance_path(token: "nope")
    follow_redirect!
    assert_redirected_to new_session_path
  end

  test "a new user can register a passkey right after accepting" do
    get invitation_acceptance_path(token: TOKEN)
    post invitation_acceptance_path

    register_passkey(webauthn_client)
    assert_response :success
    get account_security_path
    assert_response :success
  end

  test "re-inviting an existing user wipes their old credentials and sessions" do
    priest = users(:priest)
    enroll_totp(priest)
    priest.passkey_credentials.create!(external_id: "old-key", public_key: "pk", nickname: "Old phone")
    old_session = priest.sessions.create!

    invitation = Invitation.create!(email_address: priest.email_address, name: priest.name, role: "priest",
      parish: parishes(:holy_trinity), invited_by: users(:admin))
    get invitation_acceptance_path(token: invitation.token)

    assert_no_difference -> { User.count } do
      post invitation_acceptance_path
    end
    assert_redirected_to account_setup_path

    priest.reload
    assert_empty priest.passkey_credentials
    assert_nil priest.password_digest
    assert_not priest.otp_enabled?
    assert_not Session.exists?(old_session.id)
    assert_equal 1, priest.sessions.count, "only the new session"
    assert_includes priest.parishes, parishes(:holy_trinity)
  end

  test "a disabled user cannot get back in through an invitation" do
    priest = users(:priest)
    invitation = Invitation.create!(email_address: priest.email_address, name: priest.name, role: "priest",
      parish: parishes(:st_nicholas), invited_by: users(:admin))
    priest.disable!

    get invitation_acceptance_path(token: invitation.token)
    follow_redirect!
    post invitation_acceptance_path
    assert_redirected_to new_session_path
    assert priest.reload.disabled?
    assert_equal 0, priest.sessions.count
  end

  test "an invitation dies with its inviter's authority" do
    users(:guardian).update!(role: "priest")

    get invitation_acceptance_path(token: TOKEN)
    follow_redirect!
    post invitation_acceptance_path
    assert_redirected_to new_session_path
    assert_not User.exists?(email_address: "newpriest@example.org")
  end

  test "accepting while signed in as someone else ends that session" do
    sign_in_as(users(:other_priest))
    other_session = Current.session

    get invitation_acceptance_path(token: TOKEN)
    post invitation_acceptance_path
    assert_redirected_to account_setup_path
    assert_not Session.exists?(other_session.id)
  end

  test "accepting is rate limited" do
    with_rate_limiting do
      10.times { get invitation_acceptance_path(token: "guess-#{SecureRandom.hex(4)}") }
      get invitation_acceptance_path(token: TOKEN)
      assert_redirected_to new_session_path
      assert_match(/Too many attempts/, flash[:alert])
    end
  end

  test "an admin can invite any role with any scope, and the email is sent" do
    sign_in_as(users(:admin))

    get new_invitation_path
    assert_response :success
    assert_select "select[name=?] option", "invitation[role]", count: User::ROLES.size

    assert_enqueued_emails 1 do
      post invitations_path, params: { invitation: {
        name: "Theodora", email_address: "theodora@example.org", role: "guardian", icon_id: icons(:iveron).id
      } }
    end
    assert_redirected_to invitations_path
    invitation = Invitation.find_by!(email_address: "theodora@example.org")
    assert invitation.guardian?
    assert_equal icons(:iveron), invitation.icon
  end

  test "the invitation email links to the acceptance page and works end to end" do
    sign_in_as(users(:admin))
    perform_enqueued_jobs do
      post invitations_path, params: { invitation: {
        name: "Theodora", email_address: "theodora@example.org", role: "guardian", icon_id: icons(:iveron).id
      } }
    end
    sign_out

    mail = ActionMailer::Base.deliveries.last
    assert_equal [ "theodora@example.org" ], mail.to
    url = mail.text_part.body.to_s[%r{http://\S+/invitations/accept\?locale=en&token=\S+}]
    assert url, "email contains the acceptance link"

    get url
    follow_redirect!
    post invitation_acceptance_path
    user = User.find_by!(email_address: "theodora@example.org")
    assert user.guardian?
    assert_includes user.stewarded_icons, icons(:iveron)
    assert user.passkey_required?
  end

  test "a guardian can invite a priest for a parish" do
    sign_in_as(users(:guardian))

    get new_invitation_path
    assert_response :success
    assert_select "select[name=?]", "invitation[role]", count: 0
    assert_select "select[name=?]", "invitation[icon_id]", count: 0

    assert_enqueued_emails 1 do
      post invitations_path, params: { invitation: {
        name: "Fr. Seraphim", email_address: "seraphim@example.org", parish_id: parishes(:holy_trinity).id
      } }
    end
    invitation = Invitation.find_by!(email_address: "seraphim@example.org")
    assert invitation.priest?
    assert_equal parishes(:holy_trinity), invitation.parish
  end

  test "a guardian cannot skip the parish" do
    sign_in_as(users(:guardian))

    assert_no_difference -> { Invitation.count } do
      post invitations_path, params: { invitation: { name: "X", email_address: "x@example.org" } }
    end
    assert_response :unprocessable_content
  end

  test "a guardian's forced-priest invitation ignores a requested admin role" do
    sign_in_as(users(:guardian))
    post invitations_path, params: { invitation: { name: "X", email_address: "x@example.org", role: "admin",
      parish_id: parishes(:holy_trinity).id, icon_id: icons(:pokrov).id } }

    invitation = Invitation.find_by!(email_address: "x@example.org")
    assert invitation.priest?
    assert_nil invitation.icon
  end

  test "the model also enforces the guardian's limits" do
    invitation = Invitation.new(name: "X", email_address: "x@example.org", role: "guardian",
      icon: icons(:pokrov), invited_by: users(:guardian))
    assert_not invitation.valid?
    assert invitation.errors[:role].any?
    assert invitation.errors[:icon].any?
    assert invitation.errors[:parish].any?
  end

  test "a guardian cannot re-invite an admin's email (which would reset their credentials)" do
    sign_in_as(users(:guardian))
    post invitations_path, params: { invitation: { name: "Admin", email_address: users(:admin).email_address,
      parish_id: parishes(:holy_trinity).id } }

    assert_response :unprocessable_content
    assert_not Invitation.exists?(email_address: users(:admin).email_address)
  end

  test "priests cannot invite" do
    sign_in_as(users(:priest))
    get new_invitation_path
    assert_response :forbidden
    post invitations_path, params: { invitation: { name: "X", email_address: "x@example.org", parish_id: parishes(:st_nicholas).id } }
    assert_response :forbidden
  end

  test "guardians see and revoke only their own pending invitations" do
    mine = invitations(:pending_priest)
    admins = Invitation.create!(name: "Y", email_address: "y@example.org", invited_by: users(:admin))
    sign_in_as(users(:guardian))

    get invitations_path
    assert_select "tr##{ActionView::RecordIdentifier.dom_id(mine)}"
    assert_select "tr##{ActionView::RecordIdentifier.dom_id(admins)}", count: 0

    delete invitation_path(admins)
    assert_response :not_found
    delete invitation_path(mine)
    assert_redirected_to invitations_path
    assert_not Invitation.exists?(mine.id)
  end

  test "admins see and revoke any pending invitation" do
    sign_in_as(users(:admin))
    get invitations_path
    assert_select "td", "newpriest@example.org"

    delete invitation_path(invitations(:pending_priest))
    assert_not Invitation.exists?(invitations(:pending_priest).id)
  end

  test "a revoked invitation can no longer be accepted" do
    get invitation_acceptance_path(token: TOKEN)
    invitations(:pending_priest).destroy

    follow_redirect!
    assert_redirected_to new_session_path
  end
end
