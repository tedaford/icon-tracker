require "test_helper"

# /admin in Russian. Missing translations raise in tests, so rendering each
# page in Russian also proves none of its text is missing.
class AdminRussianTest < ActionDispatch::IntegrationTest
  RU = { "Accept-Language" => "ru-RU,ru;q=0.9" }.freeze

  setup do
    @admin = users(:admin)
    @guardian = users(:guardian)
    @priest = users(:priest)
  end

  test "the user list counts passkeys with Russian plurals" do
    sign_in_as(@admin)
    3.times { |i| @priest.passkey_credentials.create!(external_id: "priest-#{i}", public_key: "pk", nickname: "Ключ #{i}") }
    5.times { |i| users(:other_priest).passkey_credentials.create!(external_id: "other-#{i}", public_key: "pk", nickname: "Ключ #{i}") }

    get admin_users_path, headers: RU

    assert_select "h1", "Пользователи"
    assert_select "tr#user_#{@admin.id} td", /1 ключ доступа\b/
    assert_select "tr#user_#{@priest.id} td", /3 ключа доступа/
    assert_select "tr#user_#{users(:other_priest).id} td", /5 ключей доступа/
    assert_select "tr#user_#{@guardian.id} td", /0 ключей доступа/
    assert_select "td", "хранитель иконы"
  end

  test "the user list keeps English plurals in English" do
    sign_in_as(@admin)

    get admin_users_path
    assert_select "tr#user_#{@admin.id} td", /1 passkey\b/
    assert_select "tr#user_#{@guardian.id} td", /0 passkeys/
  end

  test "a user's page and its history in Russian" do
    sign_in_as(@admin)
    @priest.update!(title: "Archpriest")
    patch admin_user_path(@priest), params: { user: { role: "guardian" } }

    get admin_user_path(@priest), headers: RU

    assert_select "title", /\AArchpriest John · Пользователи/
    assert_select "dt", "Обязателен ключ доступа"
    assert_select "select[name=?] option[value=admin]", "user[role]", "Администратор"
    assert_select "h2", "Изменения этой учётной записи"
    assert_select "td", "изменение: пользователь №#{@priest.id}"
    assert_select "li", /Сан: "Fr." → "Archpriest"/
    assert_select "td", "Система", "a change made outside a request"
    assert_select "td", "Admin Person"
    assert_select "li", /Роль: "priest" → "guardian"/
  end

  test "an excepted guardian's page in Russian" do
    sign_in_as(@admin)

    get admin_user_path(@guardian), headers: RU

    assert_select "h2", "Исключение: вход по паролю"
    assert_select "p", /Кем разрешено: Admin Person\./
    assert_select "form[data-turbo-confirm=?]", "Требовать от пользователя Reader Nectarios входа с ключом доступа?"
  end

  test "admin flashes in Russian" do
    sign_in_as(@admin)

    patch admin_user_path(@priest), params: { user: { role: "guardian" } }, headers: RU
    assert_equal "Новая роль пользователя Fr. John: хранитель иконы.", flash[:notice]

    post admin_user_auth_exception_path(@priest), params: { user: { auth_exception_reason: "" } }, headers: RU
    assert_equal "Укажите причину исключения.", flash[:alert]

    post admin_user_disablement_path(@priest), headers: RU
    assert_equal "Учётная запись пользователя Fr. John отключена, все её сеансы завершены.", flash[:notice]

    post admin_user_disablement_path(@admin), headers: RU
    assert_equal "Изменить вашу собственную учётную запись может только другой администратор.", flash[:alert]
  end

  test "admin settings in Russian" do
    sign_in_as(@admin)
    with_fake_geocoder do
      get admin_settings_path, headers: RU
      assert_select "h2", "Автоматическое определение координат"
      assert_select "#geocoding_state", "Включено"

      patch admin_settings_path, params: { site_setting: { geocoding_enabled: "false", geocoding_disabled_reason: "" } }, headers: RU
      assert_response :unprocessable_entity
      assert_select "[role=alert]", "Причина обязательна, чтобы выключить определение координат"

      patch admin_settings_path, params: { site_setting: { geocoding_enabled: "false", geocoding_disabled_reason: "Плохие результаты" } }, headers: RU
      assert_equal "Автоматическое определение координат выключено.", flash[:notice]
    end
  end
end
