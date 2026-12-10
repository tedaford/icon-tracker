require "test_helper"

class InvitationMailerTest < ActionMailer::TestCase
  test "invite" do
    invitation = Invitation.create!(name: "Theodora", email_address: "theodora@example.org", role: "guardian",
      icon: icons(:pokrov), invited_by: users(:admin))

    mail = InvitationMailer.with(invitation:, token: invitation.token).invite

    assert_equal [ "theodora@example.org" ], mail.to
    assert_equal "You're invited to Icon Tracker", mail.subject
    [ mail.html_part, mail.text_part ].each do |part|
      body = part.body.to_s
      assert_includes body, "Theodora"
      assert_includes body, "Pokrov Icon of the Theotokos"
      assert_includes body, "/invitations/accept?token=#{invitation.token}"
    end
  end
end
