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
      assert_match %r{/invitations/accept\?locale=en&(amp;)?token=#{Regexp.escape(invitation.token)}(?![\w-])}, body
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

  test "invite is written in the invitation's language, whatever the current one" do
    icons(:pokrov).update!(name_ru: "Покровская икона Божией Матери")
    invitation = Invitation.create!(name: "Феодора", email_address: "theodora@example.org", role: "guardian",
      icon: icons(:pokrov), invited_by: users(:admin), locale: "ru")

    mail = I18n.with_locale(:en) { InvitationMailer.with(invitation:, token: invitation.token).invite.tap(&:deliver_now) }

    assert_equal "Приглашение на сайт «Icon Tracker»", mail.subject
    assert_equal :en, I18n.locale
    assert_includes mail.html_part.body.to_s, '<html lang="ru">'
    [ mail.html_part, mail.text_part ].each do |part|
      body = part.body.to_s
      assert_includes body, "Здравствуйте, Феодора!"
      assert_includes body, "Admin Person приглашает вас в качестве хранителя иконы помогать вести расписание"
      assert_includes body, "Покровская икона Божией Матери"
      assert_match(/до \d{1,2} [а-я]+ \d{4}/, body, "the date in Russian")
      assert_match %r{/invitations/accept\?locale=ru&(amp;)?token=#{Regexp.escape(invitation.token)}(?![\w-])}, body
      assert_no_match(/invited/i, body)
    end
  end

  test "a Russian invite uses the Russian site name when there is one" do
    previous = Rails.configuration.x.site_name_ru
    Rails.configuration.x.site_name_ru = "Левкас"
    invitation = Invitation.create!(name: "Феодора", email_address: "theodora@example.org", role: "priest",
      parish: parishes(:st_nicholas), invited_by: users(:admin), locale: "ru")
    english = Invitation.create!(name: "Theodora", email_address: "theodora.en@example.org", role: "priest",
      parish: parishes(:st_nicholas), invited_by: users(:admin), locale: "en")

    mail = InvitationMailer.with(invitation:, token: invitation.token).invite
    assert_equal "Приглашение на сайт «Левкас»", mail.subject
    assert_includes mail.text_part.body.to_s, "на сайте «Левкас»"

    mail = I18n.with_locale(:ru) { InvitationMailer.with(invitation: english, token: english.token).invite }
    assert_equal "You're invited to Icon Tracker", mail.subject
  ensure
    Rails.configuration.x.site_name_ru = previous
  end
end
