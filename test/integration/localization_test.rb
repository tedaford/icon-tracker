require "test_helper"

class LocalizationTest < ActionDispatch::IntegrationTest
  def html_lang = css_select("html").first["lang"]

  test "English by default" do
    get root_path

    assert_equal "en", html_lang
    assert_includes response.headers["Vary"], "Accept-Language"
  end

  test "the browser's language is used when it is one we have" do
    get root_path, headers: { "Accept-Language" => "ru-RU,ru;q=0.9,en-US;q=0.8" }
    assert_equal "ru", html_lang

    get root_path, headers: { "Accept-Language" => "de-DE,de;q=0.9" }
    assert_equal "en", html_lang
  end

  test "?locale= wins over the browser and is remembered in a cookie" do
    get root_path(locale: "ru"), headers: { "Accept-Language" => "en-US" }
    assert_equal "ru", html_lang
    assert_equal "ru", cookies["locale"]
    assert_match(/httponly/i, response.headers["Set-Cookie"].to_s)

    get icon_path(icons(:pokrov)), headers: { "Accept-Language" => "en-US" }
    assert_equal "ru", html_lang, "the remembered choice outlasts the URL parameter"

    get root_path(locale: "en"), headers: { "Accept-Language" => "ru" }
    assert_equal "en", html_lang
    assert_equal "en", cookies["locale"]
  end

  test "an unknown locale is ignored" do
    get root_path(locale: "xx"), headers: { "Accept-Language" => "ru" }

    assert_equal "ru", html_lang
    assert_nil cookies["locale"]
  end

  test "the switcher links to this page in each language and marks the current one" do
    get icon_path(icons(:pokrov), locale: "ru")

    assert_select ".language-switcher [aria-current][lang=ru]", "Русский"
    assert_select ".language-switcher a[lang=en][hreflang=en][href=?]", icon_path(icons(:pokrov), locale: "en"), text: "English"
    assert_select "link[rel=alternate][hreflang=ru][href=?]", icon_url(icons(:pokrov), locale: "ru")
    assert_select "link[rel=alternate][hreflang=x-default][href=?]", icon_url(icons(:pokrov))
  end

  test "the switcher keeps other query parameters" do
    get root_path(foo: "bar")

    assert_select ".language-switcher a[href=?]", root_path(foo: "bar", locale: "ru")
  end

  test "the public JSON is the same in every language, varies by nothing and sets no cookie" do
    get icon_path(icons(:pokrov), format: :json)
    english = response.body

    get icon_path(icons(:pokrov), format: :json, locale: "ru"), headers: { "Accept-Language" => "ru" }

    assert_equal english, response.body
    assert_no_match(/Accept-Language/, response.headers["Vary"].to_s)
    assert_nil response.headers["Set-Cookie"]
  end

  test "the embed follows ?locale= or the browser, never the site's cookie" do
    get root_path(locale: "ru")
    assert_equal "ru", cookies["locale"]

    get embed_icon_path(icons(:pokrov)), headers: { "Accept-Language" => "en-US" }
    assert_equal "en", html_lang

    get embed_icon_path(icons(:pokrov)), headers: { "Accept-Language" => "ru" }
    assert_equal "ru", html_lang

    get embed_icon_path(icons(:pokrov), locale: "ru")
    assert_equal "ru", html_lang
    assert_nil response.headers["Set-Cookie"], "the embed must not set the language cookie"
  end

  test "an optional Russian site name is used in Russian" do
    previous = Rails.configuration.x.site_name_ru
    Rails.configuration.x.site_name_ru = "Левкас"

    get root_path(locale: "ru")
    assert_select ".site-title span", "Левкас"

    get root_path(locale: "en")
    assert_select ".site-title span", Rails.configuration.x.site_name
  ensure
    Rails.configuration.x.site_name_ru = previous
  end

  test "a language named on a page that needs signing in is kept through the sign-in redirect" do
    get manage_root_path(locale: "ru"), headers: { "Accept-Language" => "en" }

    assert_redirected_to new_session_path
    assert_equal "ru", cookies["locale"]
    follow_redirect!(headers: { "Accept-Language" => "en" })
    assert_equal "ru", html_lang
  end
end
