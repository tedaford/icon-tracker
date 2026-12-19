require "test_helper"

# Every /manage page in Russian. Missing translations raise in tests, so
# rendering a page here also proves none of its text is missing.
class Manage::RussianTest < ActionDispatch::IntegrationTest
  setup do
    @pokrov = icons(:pokrov)
    @parish = parishes(:st_nicholas)
    @upcoming = visits(:upcoming)
    @pokrov.update_columns(name_ru: "Покровская икона Божией Матери")
  end

  def html_lang = css_select("html").first["lang"]

  test "the dashboard" do
    sign_in_as users(:guardian)
    get manage_root_path(locale: "ru")

    assert_response :success
    assert_equal "ru", html_lang
    assert_select "h1", text: "Обзор"
    assert_select "nav.manage-nav a[aria-current=page]", text: "Обзор"
    assert_select "#dashboard-icons", text: "Иконы на вашем попечении"
    assert_select "#dashboard-icons ~ ul a", text: "Покровская икона Божией Матери"
    assert_select "td", text: "Покровская икона Божией Матери"
    assert_select "p", text: /Вы вошли как Reader Nectarios \(хранитель иконы\)/
    assert_select ".badge--confirmed", text: "Подтверждено"
    assert_select "#dashboard-testimonies ~ p", text: /1 свидетельство ждёт рассмотрения\./
  end

  test "the dashboard counts testimonies with Russian plurals" do
    sign_in_as users(:admin)
    3.times { |n| Testimony.create!(icon: @pokrov, body: "Свидетельство #{n}", consent_to_publish: true) }
    get manage_root_path(locale: "ru")
    assert_select "#dashboard-testimonies ~ p", text: /4 свидетельства ждут рассмотрения\./

    Testimony.create!(icon: @pokrov, body: "Ещё одно", consent_to_publish: true)
    get manage_root_path
    assert_select "#dashboard-testimonies ~ p", text: /5 свидетельств ждут рассмотрения\./
  end

  test "the icon pages" do
    sign_in_as users(:admin)

    get manage_icons_path(locale: "ru")
    assert_select "h1", text: "Иконы"
    assert_select "a", text: "Добавить икону"
    assert_select "td", text: "Покровская икона Божией Матери"
    assert_select "td", { text: icons(:iveron).name }, "an icon without a Russian name shows the English one"
    assert_select ".badge--draft", text: "Черновик"
    assert_select "form[data-turbo-confirm=?]", "Удалить «Покровская икона Божией Матери»? Это действие нельзя отменить."

    get new_manage_icon_path
    assert_select "h1", text: "Новая икона"
    assert_select "label[for=icon_feast_days]", text: "Дни празднования"
    assert_select "input[type=submit][value=?]", "Создать икону"

    get edit_manage_icon_path(@pokrov)
    assert_select ".eyebrow", text: "Редактирование иконы"
    assert_select "h1", { text: "Pokrov Icon of the Theotokos" }, "the editor sees the English name it is editing"
    assert_select "#icon_russian legend", text: "По-русски (необязательно)"
    assert_select "#icon_russian_hint", text: /Если поле не заполнено, показывается английский текст\./
    assert_select "label[for=icon_name_ru]", text: "Название по-русски"
    assert_select "input[type=submit][value=?]", "Сохранить"
    assert_select "a", text: "Отменить"
  end

  test "icon flash messages and errors" do
    sign_in_as users(:admin)

    post manage_icons_path(locale: "ru"), params: { icon: { name: "Новая", slug: "novaya" } }
    assert_equal "Икона добавлена.", flash[:notice]

    patch manage_icon_path(@pokrov, locale: "ru"), params: { icon: { name: "", slug: "Bad Slug" } }
    assert_response :unprocessable_entity
    assert_select ".errors h2", text: "Не удалось сохранить — 2 ошибки:"
    assert_select ".errors li", text: "Название не может быть пустым"

    patch manage_icon_path(@pokrov, locale: "ru"), params: { icon: { feast_days_ru: "1 октября" } }
    assert_equal "Изменения сохранены.", flash[:notice]

    delete manage_icon_path(icons(:iveron), locale: "ru")
    assert_equal "Икона удалена.", flash[:notice]
  end

  test "an icon image of the wrong type is refused in Russian" do
    sign_in_as users(:guardian)
    file = Rack::Test::UploadedFile.new(StringIO.new("not an image"), "text/plain", original_filename: "notes.txt")

    patch manage_icon_path(@pokrov, locale: "ru"), params: { icon: { image: file } }
    assert_response :unprocessable_entity
    assert_select ".errors li", text: "Изображение должно быть файлом JPEG, PNG или WebP"
  end

  test "the version history" do
    sign_in_as users(:guardian)
    patch manage_icon_path(@pokrov), params: { icon: { feast_days: "October 1" } }

    get edit_manage_icon_path(@pokrov, locale: "ru")
    assert_select ".versions" do
      assert_select "h2", text: "Последние изменения"
      assert_select "th", text: "Событие"
      assert_select "td", text: "Изменение"
      assert_select "li", text: /Дни празднования: \(пусто\) → October 1/
    end
  end

  test "the parish pages" do
    sign_in_as users(:admin)
    @parish.update_columns(location_manual: false, city_location_manual: false, geocoding_status: "partial",
                           geocoding_message: "city_found:openstreetmap address_not_found", geocoded_at: 2.hours.ago)

    get manage_parishes_path(locale: "ru")
    assert_select "h1", text: "Приходы"
    assert_select "th", text: "Юрисдикция"
    map_cell = "##{ActionView::RecordIdentifier.dom_id(@parish, :map)}"
    assert_select "#{map_cell} .badge", text: "Найдено частично"
    assert_select map_cell, text: /Найдено на карте: город \(OpenStreetMap\)\. Не отмечено на карте: приход \(адрес не найден\)\./

    get new_manage_parish_path
    assert_select "h1", text: "Новый приход"
    assert_select "label[for=parish_region]", text: "Штат / регион"
    assert_select "input[type=submit][value=?]", "Создать приход"

    with_fake_geocoder do
      get edit_manage_parish_path(@parish)
      assert_select ".eyebrow", text: "Редактирование прихода"
      assert_select "#parish_map_location legend", text: "Место на карте"
      assert_select "#parish_geocoding_status", text: /последний поиск: около 2 часов назад/
      assert_select "label[for=parish_geocode_again]", text: /Найти адрес заново при сохранении/
    end
  end

  test "a failed lookup is explained in Russian" do
    sign_in_as users(:admin)
    @parish.update_columns(location_manual: false, city_location_manual: false, geocoding_status: "failed",
                           geocoding_message: "failed:timeout", geocoded_at: 1.hour.ago)
    message = "Служба поиска адресов не ответила вовремя. Попробуйте ещё раз позже."

    get manage_parishes_path(locale: "ru")
    map_cell = "##{ActionView::RecordIdentifier.dom_id(@parish, :map)}"
    assert_select "#{map_cell} .badge", text: "Поиск не удался"
    assert_select map_cell, text: /#{Regexp.escape(message)}/

    with_fake_geocoder do
      get edit_manage_parish_path(@parish)
      assert_select "#parish_geocoding_status", text: /Поиск не удался.*#{Regexp.escape(message)}/m
      assert_select "#parish_geocoding_status", text: /nominatim|Timed out/, count: 0
    end
  end

  test "parish flash messages and errors" do
    sign_in_as users(:admin)

    patch manage_parish_path(@parish, locale: "ru"), params: { parish: { city: "", website: "ftp://example.org", latitude: "1", longitude: "" } }
    assert_response :unprocessable_entity
    assert_select ".errors li", text: "Город не может быть пустым"
    assert_select ".errors li", text: "Сайт должен быть адресом, который начинается с http:// или https://"
    assert_select ".errors li", text: "Укажите и широту, и долготу прихода или оставьте оба поля пустыми"

    patch manage_parish_path(@parish, locale: "ru"), params: { parish: { jurisdiction: "OCA" } }
    assert_equal "Изменения сохранены.", flash[:notice]

    delete manage_parish_path(@parish, locale: "ru")
    assert_match "Невозможно удалить запись", flash[:alert]
    assert_match "посещения", flash[:alert]
  end

  test "the visit pages" do
    sign_in_as users(:guardian)

    get manage_visits_path(locale: "ru")
    assert_select "h1", text: "Посещения"
    assert_select "#upcoming-visits", text: "Предстоящие и текущие"
    assert_select "caption", text: "Предстоящие и текущие посещения, ближайшие сначала"
    assert_select "td", text: I18n.with_locale(:ru) { @upcoming.date_range_label }
    assert_select "td", text: "Да"
    assert_select "td", text: /\AС \d{4}-\d\d-\d\d \d\d:\d\d/
    assert_select "a[aria-label=?]", "Изменить посещение: #{I18n.with_locale(:ru) { @upcoming.date_range_label }}, #{@parish.name}"

    get new_manage_visit_path
    assert_select "h1", text: "Новое посещение"
    assert_select "select[name='visit[status]'] option[value=tentative]", text: "Предварительно"
    assert_select "select[name='visit[status]'] option[value=cancelled]", text: "Отменено"
    assert_select "select[name='visit[icon_id]'] option", text: "Покровская икона Божией Матери"
    assert_select "#visit_details_public_at_hint", text: /Оставьте поле пустым, чтобы подробности оставались скрытыми\./
    assert_select "label[for=visit_publish_details_now]", text: /Опубликовать подробности сейчас/
    assert_select "label[for=visit_starts_on]", text: "Первый день"

    get edit_manage_visit_path(@upcoming)
    assert_select ".eyebrow", text: "Редактирование посещения"
    assert_select "h1", text: "Покровская икона Божией Матери"
    assert_select "button", text: "Удалить посещение"
  end

  test "a priest sees the visit's placement in Russian" do
    sign_in_as users(:priest)
    get edit_manage_visit_path(@upcoming, locale: "ru")

    assert_select "dt", text: "Принимающий приход"
    assert_select "dd", text: "Покровская икона Божией Матери"
    assert_select "p.hint", text: /может только хранитель иконы или администратор/
  end

  test "visit flash messages and errors" do
    sign_in_as users(:guardian)

    patch manage_visit_path(@upcoming, locale: "ru"), params: { visit: { ends_on: @upcoming.starts_on - 1 } }
    assert_response :unprocessable_entity
    assert_select ".errors h2", text: "Не удалось сохранить — 1 ошибка:"
    assert_select ".errors li", text: "Последний день не может быть раньше первого дня"

    patch manage_visit_path(@upcoming, locale: "ru"), params: { visit: { notes: "Парковка за храмом." } }
    assert_equal "Изменения сохранены.", flash[:notice]

    delete manage_visit_path(@upcoming, locale: "ru")
    assert_equal "Посещение удалено.", flash[:notice]
  end

  test "the moderation queue" do
    sign_in_as users(:admin)

    get manage_testimonies_path(locale: "ru")
    assert_select "h1", text: "Свидетельства"
    assert_select ".manage-filter a", text: "Все (2)"
    assert_select ".manage-filter a", text: "На рассмотрении (1)"
    assert_select ".manage-filter a", text: "Одобрено (1)"
    assert_select ".manage-filter a", text: "Отклонено (0)"
    assert_select "h2", text: "Покровская икона Божией Матери"
    assert_select "dt", text: "Согласие на публикацию"
    assert_select "dd", text: "Да"
    assert_select "dd", text: "private@example.org"
    assert_select "button", text: "Одобрить"
    assert_select "button[aria-label=?]", "Отклонить свидетельство № #{testimonies(:pending).id} (Покровская икона Божией Матери)"

    get manage_testimonies_path(status: "rejected")
    assert_select "p.muted", text: "Нет свидетельств в состоянии «Отклонено»."
  end

  test "testimony flash messages" do
    sign_in_as users(:admin)

    patch approve_manage_testimony_path(testimonies(:pending), locale: "ru")
    assert_equal "Свидетельство одобрено.", flash[:notice]

    patch reject_manage_testimony_path(testimonies(:pending), locale: "ru")
    assert_equal "Свидетельство отклонено.", flash[:notice]
  end

  test "the browser's language is used in /manage too" do
    sign_in_as users(:priest)
    get manage_visits_path, headers: { "Accept-Language" => "ru-RU,ru;q=0.9" }

    assert_equal "ru", html_lang
    assert_select "p.muted", text: "Посещения ваших приходов."
  end

  test "Russian does not change what a priest may reach" do
    sign_in_as users(:priest)

    get manage_icons_path(locale: "ru")
    assert_response :not_found
    get edit_manage_visit_path(visits(:details_hidden), locale: "ru")
    assert_response :not_found
  end
end
