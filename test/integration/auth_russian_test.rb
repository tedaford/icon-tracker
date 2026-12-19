require "test_helper"

# Signing in and the account pages in Russian. Missing translations raise in
# tests, so rendering each page in Russian also proves none of its text is
# missing.
class AuthRussianTest < ActionDispatch::IntegrationTest
  RU = { "Accept-Language" => "ru-RU,ru;q=0.9" }.freeze

  setup do
    @admin = users(:admin)
    @guardian = users(:guardian)
    @priest = users(:priest)
  end

  test "the sign-in page" do
    get new_session_path(locale: "ru")

    assert_select "html[lang=ru]"
    assert_select "h1", "Вход"
    assert_select "button", "Войти с ключом доступа"
    assert_select "label", "Адрес электронной почты"
    assert_select "input[type=submit][value=?]", "Продолжить с паролем"
  end

  test "the passkey controller gets its messages in Russian" do
    get new_session_path, headers: RU

    messages = css_select("[data-passkey-messages-value]").map { |node| JSON.parse(node["data-passkey-messages-value"]) }
    assert_equal 2, messages.size
    messages.each do |message|
      assert_equal "Запрос ключа доступа отменён или время ожидания истекло.", message["cancelled"]
      assert_equal I18n.t("js.passkey", locale: :en).keys.map(&:to_s).sort, message.keys.sort
    end
  end

  test "every failed password sign-in gets the same Russian message" do
    enroll_totp(@priest)
    failures = []

    post session_path, params: { email_address: @priest.email_address, password: "wrong" }, headers: RU
    failures << flash[:alert]
    post session_path, params: { email_address: "nobody@example.org", password: PASSWORD }, headers: RU
    failures << flash[:alert]
    post session_path, params: { email_address: @admin.email_address, password: PASSWORD }, headers: RU
    failures << flash[:alert]
    post session_path, params: { email_address: @priest.email_address, password: PASSWORD }, headers: RU
    post session_totp_path, params: { code: "000000" }, headers: RU
    failures << flash[:alert]

    assert_equal [ "Войти не удалось. Проверьте введённые данные и попробуйте ещё раз." ], failures.uniq
    assert_not_equal Authentication.generic_failure, failures.first, "English in English, Russian in Russian"
  end

  test "a failed passkey sign-in answers in Russian with the same generic message" do
    post options_session_passkey_path, as: :json, headers: RU
    post session_passkey_path, params: { credential: { id: "x", rawId: "x", type: "public-key", response: { clientDataJSON: "!!" } } },
      as: :json, headers: RU

    assert_response :unprocessable_content
    assert_equal I18n.t("authentication.generic_failure", locale: :ru), response.parsed_body["error"]
  end

  test "a failed passkey registration answers in Russian" do
    sign_in_as(@admin, setup_complete: false)
    post account_passkeys_path, params: { credential: { id: "x" }, nickname: "Телефон" }, as: :json, headers: RU

    assert_response :unprocessable_content
    assert_equal "Не удалось зарегистрировать ключ доступа. Попробуйте ещё раз.", response.parsed_body["error"]
  end

  test "rate limits answer in Russian" do
    with_rate_limiting do
      10.times { post session_path, params: { email_address: @priest.email_address, password: "wrong" }, headers: RU }
      post session_path, params: { email_address: @priest.email_address, password: PASSWORD }, headers: RU

      assert_redirected_to new_session_path
      assert_equal "Слишком много попыток. Повторите через несколько минут.", flash[:alert]
    end
  end

  test "the TOTP step, its expiry and signing out" do
    secret = enroll_totp(@priest)
    post session_path, params: { email_address: @priest.email_address, password: PASSWORD }, headers: RU
    follow_redirect! headers: RU.dup

    assert_select "h1", "Введите код из приложения-аутентификатора"
    assert_select "p", /шестизначный код для «Icon Tracker»/

    travel 6.minutes do
      post session_totp_path, params: { code: current_totp(secret) }, headers: RU
    end
    assert_equal "Время на вход истекло. Начните заново.", flash[:alert]

    sign_in_as(@priest)
    delete session_path, headers: RU
    assert_equal "Вы вышли из учётной записи.", flash[:notice]
  end

  test "account setup for an administrator and for a priest" do
    sign_in_as(@admin.tap { |admin| admin.passkey_credentials.delete_all }, setup_complete: false)
    get account_setup_path, headers: RU
    assert_select "h1", "Настройте способ входа"
    assert_select "p", "Администратор должен входить с ключом доступа. Добавьте ключ, чтобы продолжить."
    assert_select "legend", "Добавить ключ доступа"
    sign_out

    sign_in_as(@priest, setup_complete: false)
    get account_setup_path, headers: RU
    assert_select "a", "Использовать пароль и приложение-аутентификатор"
  end

  test "account security lists passkeys in Russian" do
    sign_in_as(@admin)
    @admin.passkey_credentials.create!(external_id: "used-key", public_key: "pk", nickname: "Телефон", last_used_at: 3.hours.ago)

    get account_security_path, headers: RU

    assert_select "h1", "Безопасность учётной записи"
    assert_select "p", "Вы вошли как Admin Person (admin@example.org), администратор."
    assert_select "td", "Ещё не использовался"
    assert_select "td", "около 3 часов назад"
    assert_select "input[type=submit][value=?]", "Переименовать"
    assert_select "form[data-turbo-confirm=?]", "Удалить ключ доступа «Телефон»?"
    assert_select "p", "Для вашей учётной записи вход возможен только с ключом доступа. Вход по паролю недоступен."
  end

  test "passkey flashes in Russian" do
    sign_in_as(@admin)
    only = @admin.passkey_credentials.sole

    patch account_passkey_path(only), params: { passkey_credential: { nickname: "Ноутбук" } }, headers: RU
    assert_equal "Ключ доступа переименован.", flash[:notice]

    delete account_passkey_path(only), headers: RU
    assert_equal "Для вашей учётной записи ключ доступа обязателен, поэтому последний ключ удалить нельзя.", flash[:alert]
  end

  test "password and authenticator enrolment in Russian, with its errors" do
    sign_in_as(@priest, setup_complete: false)
    get new_account_password_path, headers: RU

    assert_select "h1", "Пароль и приложение-аутентификатор"
    assert_select "legend", "1. Добавьте «Icon Tracker» в приложение-аутентификатор"
    assert_select "svg[aria-label=?]", "QR-код для приложения-аутентификатора"
    secret = session[:pending_otp_secret]

    post account_password_path, params: { password: "short", password_confirmation: "short", code: current_totp(secret) }, headers: RU
    assert_equal "Пароль должен содержать не менее 12 символов", flash[:alert]

    post account_password_path, params: { password: "a brand new passphrase", password_confirmation: "something else!!",
      code: current_totp(secret) }, headers: RU
    assert_equal "Подтверждение пароля не совпадает с паролем", flash[:alert]

    post account_password_path, params: { password: "a brand new passphrase", password_confirmation: "a brand new passphrase",
      code: "000000" }, headers: RU
    assert_match(/\AКод из приложения-аутентификатора не подошёл/, flash[:alert])

    post account_password_path, params: { password: "a brand new passphrase", password_confirmation: "a brand new passphrase",
      code: current_totp(secret) }, headers: RU
    assert_equal "Пароль и приложение-аутентификатор настроены.", flash[:notice]
  end
end
