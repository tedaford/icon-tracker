require "test_helper"

# Conditional GET on the anonymous public endpoints (PublicHttpCaching).
# The ETag must follow what is shown, including changes that come from the
# clock alone, and caching must never weaken the visit privacy rule.
class PublicHttpCachingTest < ActionDispatch::IntegrationTest
  # As in PublicIconsTest: the hidden visit's parish name, address,
  # schedule, notes and pin (41.234567, -74.345678; its city is 41.2, -74.3).
  SECRETS = [ "Holy Trinity Cathedral", "2 Cathedral Avenue", "SECRET-SCHEDULE", "SECRET-NOTES",
              "41.23", "74.34" ].freeze

  setup do
    @icon = icons(:pokrov)
    @hidden = visits(:details_hidden)
    # Details due in an hour, so travelling past it changes nothing else
    # (no fixture visit starts or ends today).
    @hidden.update_columns(schedule: "SECRET-SCHEDULE", notes: "SECRET-NOTES", details_public_at: 1.hour.from_now)
    visits(:past).update_columns(parish_id: parishes(:st_nicholas).id)
  end

  def json_paths = [ icons_path(format: :json), icon_path(@icon, format: :json) ]
  def embed_paths = [ embed_icon_path(@icon), embed_icon_path(@icon, map: 1) ]
  def all_paths = json_paths + embed_paths

  def etag_for(path)
    get path
    assert_response :success
    response.headers["ETag"].presence || flunk("no ETag for #{path}")
  end

  def get_if_none_match(path, etag)
    get path, headers: { "If-None-Match" => etag }
  end

  test "each endpoint answers 304 to a matching If-None-Match" do
    all_paths.each do |path|
      etag = etag_for(path)
      get_if_none_match(path, etag)

      assert_response :not_modified, path
      assert_empty response.body, path
      assert_equal etag, response.headers["ETag"], path
    end
  end

  test "a different ETag gets the full response" do
    all_paths.each do |path|
      get_if_none_match(path, 'W/"something-else"')
      assert_response :success, path
      assert_not_empty response.body, path
    end
  end

  test "JSON may be cached publicly for a minute and keeps CORS on a 304" do
    json_paths.each do |path|
      etag = etag_for(path)
      assert_equal "max-age=60, public", response.headers["Cache-Control"], path

      get_if_none_match(path, etag)
      assert_response :not_modified
      assert_equal "max-age=60, public", response.headers["Cache-Control"], path
      assert_equal "*", response.headers["Access-Control-Allow-Origin"], path
    end
  end

  test "JSON chosen by an Accept header on an HTML URL is not shared-cacheable" do
    get icon_path(icons(:pokrov)), headers: { "Accept" => "application/json" }
    assert_response :success
    assert_equal "application/json", response.media_type
    assert_no_match(/public/, response.headers["Cache-Control"])
  end

  test "the embed is never stored by shared caches and is always revalidated" do
    embed_paths.each do |path|
      get path
      cache_control = response.headers["Cache-Control"]
      assert_equal "max-age=0, private, must-revalidate", cache_control, path
      assert_no_match(/public/, cache_control)
    end
  end

  test "the embed ETag ignores the per-request nonce" do
    embed_paths.each do |path|
      get path
      first_nonce = response.headers["Content-Security-Policy"][/'nonce-([^']+)'/, 1]
      first_etag = response.headers["ETag"]
      assert_includes response.body, first_nonce

      get path
      assert_not_equal first_nonce, response.headers["Content-Security-Policy"][/'nonce-([^']+)'/, 1]
      assert_equal first_etag, response.headers["ETag"], path
    end
  end

  test "an embed 304 has no CSP header, so the cached page keeps its own nonce, and stays frameable" do
    embed_paths.each do |path|
      etag = etag_for(path)
      assert response.headers["Content-Security-Policy"].present?

      get_if_none_match(path, etag)
      assert_response :not_modified
      assert_nil response.headers["Content-Security-Policy"], path
      assert_nil response.headers["Content-Security-Policy-Report-Only"], path
      assert_nil response.headers["X-Frame-Options"], path
    end
  end

  test "the embed ETag differs with and without the map" do
    assert_not_equal etag_for(embed_icon_path(@icon)), etag_for(embed_icon_path(@icon, map: 1))
  end

  test "none of these responses sets a cookie, signed in or not" do
    all_paths.each do |path|
      get path
      assert_nil response.headers["Set-Cookie"], path
      get_if_none_match(path, response.headers["ETag"])
      assert_nil response.headers["Set-Cookie"], path
    end

    sign_in_as(users(:guardian))
    all_paths.each do |path|
      get path
      assert_nil response.headers["Set-Cookie"], path
    end
  end

  test "ETags change the moment a visit's details become public" do
    before = all_paths.index_with { |path| etag_for(path) }
    all_paths.each { |path| SECRETS.each { |secret| assert_no_match secret, (get(path) && response.body), path } }

    travel 2.hours do
      all_paths.each do |path|
        get_if_none_match(path, before.fetch(path))
        assert_response :success, "#{path} must not be 304 once the details are public"
        assert_not_equal before.fetch(path), response.headers["ETag"], path
        assert_match "Holy Trinity Cathedral", response.body, path
      end
    end
  end

  test "hidden details never come back from a revalidation before they are public" do
    travel 59.minutes do
      all_paths.each do |path|
        etag = etag_for(path)
        [ nil, etag, 'W/"stale"' ].each do |if_none_match|
          get path, headers: { "If-None-Match" => if_none_match }.compact
          SECRETS.each { |secret| assert_no_match secret, response.body, path }
        end
      end
    end
  end

  test "ETags change when a visit is added" do
    before = all_paths.index_with { |path| etag_for(path) }

    @icon.visits.create!(parish: parishes(:st_nicholas), starts_on: 20.days.from_now.to_date,
      ends_on: 20.days.from_now.to_date, status: "confirmed")

    all_paths.each do |path|
      get_if_none_match(path, before.fetch(path))
      assert_response :success, path
      assert_not_equal before.fetch(path), response.headers["ETag"], path
    end
  end

  test "ETags change when a visit is cancelled" do
    before = all_paths.index_with { |path| etag_for(path) }

    visits(:upcoming).update!(status: "cancelled")

    all_paths.each do |path|
      get_if_none_match(path, before.fetch(path))
      assert_response :success, path
      assert_not_equal before.fetch(path), response.headers["ETag"], path
      assert_no_match(/\b#{visits(:upcoming).id}\b/, response.body, path)
    end
  end

  test "the full icon page is not changed by this caching" do
    get icon_path(@icon)
    assert_no_match(/public/, response.headers["Cache-Control"])
  end
end
