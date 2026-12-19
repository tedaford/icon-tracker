require_relative "../test_helpers/public_system_test_case"

# Choosing the language in a real browser: the header switcher on the main
# site (remembered in a cookie) and the switch inside the embed's frame
# (never remembered).
class LanguageSwitcherTest < PublicSystemTestCase
  setup do
    @icon = icons(:pokrov)
  end

  test "the header switcher changes the language, which stays for the next page, and back" do
    visit root_path
    assert_selector "h1", text: "Traveling icons"
    assert_equal "en", html_lang

    within(".language-switcher") { click_on "Русский" }
    assert_selector "h1", text: "Путешествующие иконы"
    assert_equal "ru", html_lang
    assert_selector ".language-switcher [aria-current][lang=ru]", text: "Русский"

    # A plain link without ?locale=: the cookie keeps the choice.
    click_on @icon.name
    assert_selector "#upcoming-heading", text: "Предстоящие посещения"
    assert_equal "ru", html_lang
    assert_no_current_path(/locale=/)
    assert_russian_map_loaded

    within(".language-switcher") { click_on "English" }
    assert_selector "#upcoming-heading", text: "Upcoming visits"
    assert_equal "en", html_lang

    click_on "Privacy"
    assert_selector "h1", text: "Privacy"
    assert_equal "en", html_lang
    assert_clean_console
  end

  test "the embed's switch changes the language inside the frame and keeps the map" do
    visit embed_icon_path(@icon, map: 1)
    assert_map_loaded
    assert_selector ".embed-header p", text: /\AUpcoming visits\z/i

    within(".embed-languages") { click_on "Русский" }
    assert_selector ".embed-header p", text: /\AПредстоящие посещения\z/i
    assert_equal "ru", html_lang
    assert_current_path embed_icon_path(@icon, locale: "ru", map: 1)
    assert_russian_map_loaded
    assert_selector "a[target=_blank][href$='/icons/pokrov?locale=ru']", text: "Полное расписание, история и свидетельства"

    # The embed sets no cookie: the main site still follows the browser.
    visit root_path
    assert_equal "en", html_lang
    assert_clean_console
  end

  private

  def html_lang = evaluate_script("document.documentElement.lang")

  # assert_map_loaded, with the play button in Russian.
  def assert_russian_map_loaded
    assert_selector "section[data-controller=map]:not([hidden]) canvas.maplibregl-canvas", wait: MAP_LOAD_TIMEOUT
    assert_button "Показать путь", wait: MAP_LOAD_TIMEOUT
  end
end
