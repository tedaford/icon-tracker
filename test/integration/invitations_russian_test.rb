require "test_helper"

# Invitations, their email and accepting them, in Russian. Missing
# translations raise in tests, so rendering each page in Russian also proves
# none of its text is missing.
class InvitationsRussianTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper

  RU = { "Accept-Language" => "ru-RU,ru;q=0.9" }.freeze

  setup do
    @admin = users(:admin)
    @guardian = users(:guardian)
    @priest = users(:priest)
  end

  test "the invitation form defaults the email language to the inviter's" do
    sign_in_as(@admin)

    get new_invitation_path, headers: RU
    assert_select "h1", "Новое приглашение"
    assert_select "label", "Язык письма с приглашением"
    assert_select "select[name=?] option[selected][value=ru]", "invitation[locale]", "Русский"
    assert_select "select[name=?] option[value=en]", "invitation[locale]", "English"
    assert_select "select[name=?] option[value=guardian]", "invitation[role]", "Хранитель иконы"

    get new_invitation_path(locale: "en")
    assert_select "select[name=?] option[selected][value=en]", "invitation[locale]"
  end

  test "a guardian's invitation form and its errors in Russian" do
    sign_in_as(@guardian)

    get new_invitation_path, headers: RU
    assert_select "p", "Роль приглашённого: священник."
    assert_select "option", "Выберите приход"

    post invitations_path, params: { invitation: { name: "X", email_address: "x@example.org" } }, headers: RU
    assert_response :unprocessable_content
    assert_select "h2", "Не удалось отправить приглашение:"
    assert_select "li", "Приход нужно выбрать, если приглашает хранитель иконы"
  end

  test "sending and revoking invitations, and the list, in Russian" do
    sign_in_as(@admin)

    assert_enqueued_emails 1 do
      post invitations_path, params: { invitation: { name: "Феодора", email_address: "theodora@example.org",
        role: "priest", parish_id: parishes(:st_nicholas).id, locale: "ru" } }, headers: RU
    end
    assert_equal "Приглашение отправлено на адрес theodora@example.org.", flash[:notice]
    assert_equal "ru", Invitation.find_by!(email_address: "theodora@example.org").locale

    get invitations_path, headers: RU
    assert_select "h1", "Ожидающие приглашения"
    assert_select "td", "священник"
    assert_select "td[lang=ru]", "Русский"
    assert_select "td", text: "Без иконы и прихода", count: 0

    delete invitation_path(invitations(:pending_priest)), headers: RU
    assert_equal "Приглашение для newpriest@example.org отозвано.", flash[:notice]
  end

  test "a Russian invitation email links to the site in Russian, and acceptance continues in it" do
    sign_in_as(@admin)
    perform_enqueued_jobs do
      post invitations_path, params: { invitation: { name: "Феодора", email_address: "theodora@example.org",
        role: "priest", parish_id: parishes(:st_nicholas).id, locale: "ru" } }
    end
    sign_out

    mail = ActionMailer::Base.deliveries.last
    assert_equal "Приглашение на сайт «Icon Tracker»", mail.subject
    url = mail.text_part.body.to_s[%r{http://\S+/invitations/accept\?locale=ru&token=\S+}]
    assert url, "the link carries the email's language"

    get url, headers: { "Accept-Language" => "en-US" }
    follow_redirect!
    assert_select "html[lang=ru]"
    assert_select "h1", "Добро пожаловать на сайт «Icon Tracker»"
    assert_select "p", /Admin Person приглашает Феодора \(theodora@example\.org\) участвовать в работе сайта в качестве священника\./
    assert_select "p", "Вы сможете помогать с расписанием: St. Nicholas Orthodox Church."

    post invitation_acceptance_path
    assert_redirected_to account_setup_path
    assert_equal "Добро пожаловать, Феодора! Теперь настройте способ входа.", flash[:notice]
  end

  test "an unusable invitation link in Russian" do
    get invitation_acceptance_path(token: "nope", locale: "ru")
    follow_redirect!

    assert_redirected_to new_session_path
    assert_equal "Ссылка-приглашение недействительна или срок её действия истёк. Попросите прислать новую.", flash[:alert]
  end
end
