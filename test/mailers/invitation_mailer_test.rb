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

  test "invite uses the site name in the subject, body and fallback From" do
    previous = Rails.configuration.x.site_name
    Rails.configuration.x.site_name = "Levkas"
    invitation = Invitation.create!(name: "Theodora", email_address: "theodora@example.org", role: "guardian",
      icon: icons(:pokrov), invited_by: users(:admin))

    mail = with_env("MAIL_FROM" => nil) { InvitationMailer.with(invitation:, token: invitation.token).invite.tap(&:deliver_now) }

    assert_equal "You're invited to Levkas", mail.subject
    assert_equal "Levkas <no-reply@localhost>", mail[:from].value
    [ mail.html_part, mail.text_part ].each do |part|
      assert_includes part.body.to_s, "up to date on Levkas"
    end
  ensure
    Rails.configuration.x.site_name = previous
  end
end
