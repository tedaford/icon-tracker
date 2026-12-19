require_relative "../test_helpers/public_system_test_case"

# Every public page, loaded in a real browser, logs no errors: no uncaught
# exceptions, failed loads or Content Security Policy violations. A cheap
# guard against CSP regressions (an inline script or style, a new
# third-party origin, a map page without its connect-src or worker-src).
class PublicPagesConsoleTest < PublicSystemTestCase
  test "home page" do
    visit root_path
    assert_selector "h1", text: "Traveling icons"
    assert_clean_page
  end

  test "icon page, with its map" do
    visit icon_path(icons(:pokrov))
    assert_selector "h1", text: icons(:pokrov).name
    assert_map_loaded
    assert_clean_page
  end

  test "embed" do
    visit embed_icon_path(icons(:pokrov))
    assert_selector "h1", text: icons(:pokrov).name
    assert_clean_page
  end

  test "embed with a map" do
    visit embed_icon_path(icons(:pokrov), map: 1)
    assert_map_loaded
    assert_clean_page
  end

  test "privacy page" do
    visit privacy_path
    assert_selector "h1"
    assert_clean_page
  end

  test "the public pages in Russian" do
    visit root_path(locale: "ru")
    assert_selector "h1", text: "Путешествующие иконы"
    assert_clean_page

    visit icon_path(icons(:pokrov))
    assert_selector "#upcoming-heading", text: "Предстоящие посещения"
    assert_button "Показать путь", wait: MAP_LOAD_TIMEOUT
    assert_clean_page

    visit embed_icon_path(icons(:pokrov), locale: "ru", map: 1)
    assert_button "Показать путь", wait: MAP_LOAD_TIMEOUT
    assert_clean_page

    visit privacy_path
    assert_selector "h1", text: "Конфиденциальность"
    assert_clean_page
  end

  test "sign-in page" do
    visit new_session_path
    assert_selector "h1", text: "Sign in"
    assert_button "Sign in with a passkey"
    assert_clean_page
  end

  private

  # Waits for the window's load event (images, icons, stylesheets) so late
  # failures are in the log too.
  def assert_clean_page
    wait_until { evaluate_script("document.readyState") == "complete" }
    assert_clean_console
  end
end
