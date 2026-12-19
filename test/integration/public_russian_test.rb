require "test_helper"

# The public site and the embed in Russian. Missing translations raise in
# tests, so rendering each page in Russian also proves none is missing.
class PublicRussianTest < ActionDispatch::IntegrationTest
  RU = { "Accept-Language" => "ru-RU,ru;q=0.9" }.freeze

  def ru = RU.dup
  SECRETS = [ "Holy Trinity Cathedral", "2 Cathedral Avenue", "SECRET-SCHEDULE", "SECRET-NOTES",
              "41.23", "74.34" ].freeze

  setup do
    @icon = icons(:pokrov)
    @hidden = visits(:details_hidden)
    @hidden.update_columns(schedule: "SECRET-SCHEDULE", notes: "SECRET-NOTES")
    visits(:past).update_columns(parish_id: parishes(:st_nicholas).id)
  end

  def html_lang = css_select("html").first["lang"]

  # ---- Home and icon pages ----

  test "the home page in Russian" do
    get root_path(locale: "ru")
    assert_response :success
    assert_equal "ru", html_lang
    assert_select "h1", "Путешествующие иконы"
    assert_select "title", /Путешествующие иконы/
    assert_match "Ближайшее посещение:", response.body
  end

  test "icon text falls back to English, marked lang=en, until the guardian writes it in Russian" do
    get icon_path(@icon), headers: ru
    assert_select "h1[lang=en]", "Pokrov Icon of the Theotokos"
    assert_select ".icon-hero__summary[lang=en]", text: /Placeholder summary/

    @icon.update!(name_ru: "Покровская икона Божией Матери", summary_ru: "Краткое описание.",
                  history_ru: "История иконы.", feast_days_ru: "1 (14) октября", history: "History.", feast_days: "October 1")
    get icon_path(@icon), headers: ru
    assert_select "h1", "Покровская икона Божией Матери"
    assert_select "h1[lang]", count: 0
    assert_select "title", /\AПокровская икона Божией Матери · /
    assert_select "meta[name=description][content=?]", "Краткое описание."
    assert_select ".icon-hero__summary", text: /Краткое описание/
    assert_select ".icon-hero__summary[lang]", count: 0
    assert_select "dd", "1 (14) октября"
    assert_match "История иконы.", response.body
    assert_no_match "Placeholder summary", response.body

    get root_path, headers: ru
    assert_select "h2 a", "Покровская икона Божией Матери"

    get icon_path(@icon), headers: { "Accept-Language" => "en" }
    assert_select "h1", "Pokrov Icon of the Theotokos"
    assert_select "h1[lang]", count: 0
  end

  test "the icon page in Russian" do
    testimonies(:approved).update_columns(created_at: Time.zone.local(2026, 12, 5))
    get icon_path(@icon), headers: ru
    assert_response :success
    assert_equal "ru", html_lang
    assert_select "#upcoming-heading", "Предстоящие посещения"
    assert_select "#past-heading", "Прошедшие посещения"
    assert_select "#testimonies-heading", "Свидетельства"
    assert_select "#embed-heading", "Встроить на свой сайт"
    assert_select ".badge--confirmed", "Подтверждено"
    assert_select "figcaption", text: /A parishioner,\s+декабрь 2026/
    assert_select "#map-heading", "Карта пути иконы"
    assert_select "button.visit-map__play", "Показать путь"
    messages = JSON.parse(css_select("[data-controller=map]").first["data-map-messages-value"])
    assert_equal "Остановка %{index} из %{total}: %{description}", messages["stop_of"]
  end

  test "a hidden visit shows no parish detail in Russian either" do
    get icon_path(@icon), headers: ru
    assert_select "#visit_#{@hidden.id}", text: /Riverton, NY, US/
    assert_select "#visit_#{@hidden.id}", text: /Принимающий приход и расписание будут объявлены \d+ [а-я]+ \d{4}\./
    SECRETS.each { |secret| assert_no_match secret, response.body }

    @hidden.update!(details_public_at: nil)
    get icon_path(@icon), headers: ru
    assert_select "#visit_#{@hidden.id}", text: /будут объявлены позже/
    SECRETS.each { |secret| assert_no_match secret, response.body }

    get embed_icon_path(@icon, locale: "ru", map: 1)
    assert_match "Приход и расписание будут объявлены позже.", response.body
    SECRETS.each { |secret| assert_no_match secret, response.body }
  end

  test "a managers' draft preview in Russian" do
    sign_in_as users(:admin)
    get icon_path(icons(:iveron)), headers: ru
    assert_select ".callout", text: /Черновик\./
  end

  # ---- Embed snippets ----

  test "the embed snippets follow the browser by default and offer each language" do
    get icon_path(@icon)
    assert_select "textarea#embed-iframe-pokrov", text: %r{src="http://www.example.com/embed/icons/pokrov"\n}
    assert_select ".embed-language a[aria-current=page]", "Each visitor's browser language"
    assert_select ".embed-language a[lang=ru][hreflang=ru][href=?]", icon_path(@icon, embed_locale: "ru", anchor: "embed-heading"), text: "Русский"
    assert_select ".embed-language a[lang=en][href=?]", icon_path(@icon, embed_locale: "en", anchor: "embed-heading"), text: "English"
  end

  test "choosing Russian for the embed puts ?locale=ru in both snippets" do
    @icon.update!(name_ru: "Покровская икона Божией Матери")
    get icon_path(@icon, embed_locale: "ru")
    assert_equal "en", html_lang, "the page itself stays in its own language"
    assert_select ".embed-language a[aria-current=page][lang=ru]", "Русский"
    assert_select "textarea#embed-iframe-pokrov", text: %r{src="http://www.example.com/embed/icons/pokrov\?locale=ru"}
    assert_select "textarea#embed-iframe-pokrov", text: /title="Предстоящие посещения: Покровская икона Божией Матери"/
    assert_select "textarea#embed-auto-pokrov", text: %r{/embed/icons/pokrov\?locale=ru"}
    assert_select "textarea#embed-auto-pokrov", text: /integrity="sha384-/
    assert_select "a[href=?]", embed_icon_path(@icon, locale: "ru"), text: "Preview the embed"
  end

  test "an unknown embed language is ignored" do
    get icon_path(@icon, embed_locale: "xx")
    assert_select ".embed-language a[aria-current=page]", "Each visitor's browser language"
    assert_select "textarea#embed-iframe-pokrov", text: %r{/embed/icons/pokrov"}
  end

  test "the Russian page explains the embed language choice" do
    get icon_path(@icon), headers: ru
    assert_select ".embed-language a[aria-current=page]", "Язык браузера посетителя"
    assert_match "Расписание не может само узнать, на каком языке ваш сайт.", response.body
    assert_select "textarea#embed-iframe-pokrov", text: /title="Предстоящие посещения: Pokrov Icon of the Theotokos"/
  end

  # ---- Embed ----

  test "the embed in Russian, with links out in Russian" do
    get embed_icon_path(@icon, locale: "ru")
    assert_response :success
    assert_equal "ru", html_lang
    assert_select ".embed-header p", "Предстоящие посещения"
    assert_select "title", /\AПредстоящие посещения · Pokrov Icon of the Theotokos/
    assert_select "h1 a[lang=en][target=_blank][href=?]", icon_url(@icon, locale: "ru")
    assert_select ".embed-footer a[target=_blank][href=?]", icon_url(@icon, locale: "ru"), text: "Полное расписание, история и свидетельства"
    assert_select ".badge--confirmed", "Подтверждено"
    assert_nil response.headers["Set-Cookie"]
  end

  test "the embed's language switch stays in the frame and keeps the map" do
    get embed_icon_path(@icon, map: 1), headers: ru
    assert_select "nav.embed-languages[aria-label=?]", "Язык" do
      assert_select "[aria-current][lang=ru]", "Русский"
      assert_select "a[lang=en][hreflang=en][href=?]", embed_icon_path(@icon, map: 1, locale: "en"), text: "English"
      assert_select "a[target]", count: 0
    end
    assert_select "button.visit-map__play", "Показать путь"

    get embed_icon_path(@icon, map: 1, locale: "en"), headers: ru
    assert_equal "en", html_lang
    assert_select "nav.embed-languages a[lang=ru][href=?]", embed_icon_path(@icon, map: 1, locale: "ru"), text: "Русский"
    assert_nil response.headers["Set-Cookie"], "the embed never remembers the choice"
  end

  # ---- Testimony form ----

  test "the testimony form in Russian" do
    get icon_path(@icon), headers: ru
    assert_select "label[for=testimony_body]", "Ваше свидетельство"
    assert_select "label[for=testimony_display_name]", "Имя для публикации (необязательно)"
    assert_select "#testimony-name-hint", /«Аноним»/
    assert_select "input[type=submit][value=?]", "Отправить свидетельство"
    assert_select "select#testimony_visit_id option", text: "Не о конкретном посещении"
  end

  test "a testimony sent in Russian is thanked in Russian" do
    post icon_testimonies_path(@icon), headers: ru, params: valid_params
    follow_redirect! headers: ru
    assert_select ".flash--notice", "Спасибо! Ваше свидетельство получено и появится на сайте после проверки модератором."
  end

  test "validation errors in Russian" do
    post icon_testimonies_path(@icon), headers: ru, params: valid_params(body: "", consent_to_publish: "0")
    assert_response :unprocessable_entity
    assert_select ".errors h2", "Пожалуйста, исправьте следующее:"
    assert_select ".errors li", "Текст свидетельства не может быть пустым"
    assert_select ".errors li", "Согласие на публикацию нужно подтвердить"
    assert_select "title", /\AПоделиться свидетельством · /
  end

  test "a failed robot check in Russian" do
    previous = TurnstileVerification.verifier
    TurnstileVerification.verifier = ->(token:, remote_ip:) { false }
    with_env("TURNSTILE_SITE_KEY" => "site-key", "TURNSTILE_SECRET_KEY" => "secret") do
      get icon_path(@icon), headers: ru
      messages = JSON.parse(css_select("[data-controller=turnstile]").first["data-turnstile-messages-value"])
      assert_match "Не удалось загрузить защиту от спама", messages["load_failed"]

      post icon_testimonies_path(@icon), headers: ru, params: valid_params.merge("cf-turnstile-response" => "bad")
      assert_response :unprocessable_entity
      assert_select ".errors li", "Не удалось проверить, что вы не робот. Пожалуйста, попробуйте ещё раз."

      post icon_testimonies_path(@icon), params: valid_params.merge("cf-turnstile-response" => "bad")
      assert_select ".errors li", "We could not verify that you are not a robot. Please try again."
    end
  ensure
    TurnstileVerification.verifier = previous
  end

  test "the rate limit is explained in Russian, and in English" do
    with_rate_limiting do
      5.times { post icon_testimonies_path(@icon), headers: ru, params: valid_params }
      post icon_testimonies_path(@icon), headers: ru, params: valid_params
      assert_redirected_to icon_path(@icon)
      assert_equal "Слишком много отправок. Пожалуйста, попробуйте позже.", flash[:alert]

      post icon_testimonies_path(@icon), params: valid_params
      assert_equal "Too many submissions. Please try again later.", flash[:alert]
    end
  end

  test "a testimony about another icon's visit is refused, in either language" do
    testimony = @icon.testimonies.new(body: "x", consent_to_publish: true, visit: other_icon_visit)
    assert_not testimony.valid?
    assert_includes testimony.errors.full_messages, "Visit must be a visit of this icon"
    I18n.with_locale(:ru) do
      assert_not testimony.valid?
      assert_includes testimony.errors.full_messages, "Посещение должно быть посещением этой иконы"
    end
  end

  test "an anonymous testimony is signed in the reader's language, and in English in the JSON" do
    testimonies(:approved).update_columns(display_name: nil)
    get icon_path(@icon), headers: ru
    assert_select "figcaption", text: /Аноним/
    get icon_path(@icon, format: :json), headers: ru
    assert_equal [ "Anonymous" ], response.parsed_body["testimonies"].pluck("display_name")
  end

  private

  def valid_params(**overrides)
    { testimony: { body: "Мы молились перед иконой.", display_name: "Мария", contact: "", consent_to_publish: "1" }.merge(overrides) }
  end

  def other_icon_visit
    other = Icon.create!(name: "Other", slug: "other-icon", published: true)
    Visit.create!(icon: other, parish: parishes(:st_nicholas), starts_on: 1.month.from_now.to_date, ends_on: 1.month.from_now.to_date + 1, status: "confirmed")
  end
end
