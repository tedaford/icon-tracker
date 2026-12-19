require "test_helper"

class PrivacyPageTest < ActionDispatch::IntegrationTest
  test "anyone can read the privacy page" do
    get privacy_path
    assert_response :success
    assert_select "h1", "Privacy"
  end

  test "the notice describes the site's data practices" do
    get privacy_path
    body = response.body
    assert_includes body, "OpenFreeMap"
    assert_match(/testimon/i, body)
    assert_match(/passkey/i, body)
    assert_includes body, "session cookie"
  end

  test "the page has no inline scripts or styles" do
    get privacy_path
    assert_response :success
    # The shared layout contributes the importmap and module scripts in
    # <head>; check the page's own content for anything else.
    content = response.body[/<main\b.*<\/main>/m]
    assert_not_nil content
    assert_no_match(/<script(?![^>]*\bsrc=)/, content)
    assert_not_includes response.body, 'style="'
  end

  test "the page is not frameable" do
    get privacy_path
    assert_response :success
    assert_equal "DENY", response.headers["X-Frame-Options"]
  end

  test "the footer links to the privacy page" do
    get root_path
    assert_select "footer a[href=?]", privacy_path, text: "Privacy"
  end

  test "the privacy page in Russian mentions both cookies" do
    get privacy_path(locale: "ru")
    assert_response :success
    assert_select "h1", "Конфиденциальность"
    assert_match "cookie сеанса", response.body
    assert_select "code", "locale"
    assert_match "OpenFreeMap", response.body
    assert_select "footer a[href=?]", privacy_path, text: "Конфиденциальность"
  end

  test "the English privacy page explains the language cookie" do
    get privacy_path
    assert_select "code", "locale"
    assert_match "remembers for a year the language", response.body
  end
end
