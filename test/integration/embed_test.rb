require "test_helper"

class EmbedTest < ActionDispatch::IntegrationTest
  setup do
    @icon = icons(:pokrov)
    @hidden = visits(:details_hidden)
    @hidden.update_columns(schedule: "SECRET-SCHEDULE", notes: "SECRET-NOTES")
  end

  test "shows upcoming visits with a link back to the full page" do
    get embed_icon_path(@icon)
    assert_response :success
    # The link carries the embed's language, so the visitor lands in it.
    assert_select "h1 a[href=?][target=_blank]", icon_url(@icon, locale: "en")
    assert_match "St. Nicholas Orthodox Church", response.body
    assert_match "Riverton, NY, US", response.body
    assert_no_match "Placeholder summary", response.body
  end

  test "applies the privacy rule" do
    get embed_icon_path(@icon)
    # 41.23 / 74.34: the hidden visit's parish coordinates (fixture
    # 41.234567, -74.345678), even rounded. Its city point is 41.2, -74.3.
    [ "Holy Trinity Cathedral", "2 Cathedral Avenue", "SECRET-SCHEDULE", "SECRET-NOTES",
      "41.23", "74.34" ].each do |secret|
      assert_no_match secret, response.body
    end
    assert_match "to be announced", response.body
  end

  test "hides cancelled visits" do
    visits(:upcoming).update!(status: "cancelled")
    get embed_icon_path(@icon)
    assert_no_match "St. Nicholas Orthodox Church", response.body
  end

  test "uses its own minimal layout without Turbo or the app stylesheet" do
    get embed_icon_path(@icon)
    assert_select "body.embed"
    assert_select "script[type=importmap]", count: 0
    assert_select "link[rel=stylesheet][href*=embed]"
    assert_select "link[rel=stylesheet][href*=application]", count: 0
    assert_select "header.site-header", count: 0
  end

  test "unpublished and unknown icons are not found" do
    get embed_icon_path(icons(:iveron))
    assert_response :not_found
    get embed_icon_path("no-such-icon")
    assert_response :not_found
  end

  test "does not start a session" do
    get embed_icon_path(@icon)
    assert_nil response.headers["Set-Cookie"]
  end
end
