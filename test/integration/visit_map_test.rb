require "test_helper"
require_relative "../test_helpers/visit_map_test_helper"

# The journey map on the icon page and in the embed (?map=1). Its data must
# follow the visit privacy rule: a hidden visit only at city level, never
# the parish point; cancelled visits never.
class VisitMapTest < ActionDispatch::IntegrationTest
  include VisitMapTestHelper

  # Holy Trinity's parish point is 41.234567, -74.345678; these digits must
  # never appear while its visit is hidden.
  SECRETS = [ "Holy Trinity Cathedral", "2 Cathedral Avenue", "SECRET-SCHEDULE", "SECRET-NOTES", "41.23", "74.34" ].freeze

  setup do
    @icon = icons(:pokrov)
    @hidden = visits(:details_hidden)
    @hidden.update_columns(schedule: "SECRET-SCHEDULE", notes: "SECRET-NOTES")
    parishes(:holy_trinity).update_columns(latitude: 41.234567, longitude: -74.345678)
    parishes(:st_nicholas).update_columns(latitude: 30.187654, longitude: -85.687654)
    # The past visit is also at Holy Trinity; move it so page-wide checks
    # are meaningful.
    visits(:past).update_columns(parish_id: parishes(:st_nicholas).id)
  end

  def stop_for(visit) = map_stops.find { |stop| stop["id"] == visit.id }

  # ---- Icon page ----

  test "the icon page maps a hidden visit at its city only" do
    with_city_coordinates([ 41.2, -74.3 ]) { get icon_path(@icon) }
    assert_response :success
    hidden = stop_for(@hidden)
    assert_equal({ "latitude" => 41.2, "longitude" => -74.3, "precision" => "city" }, hidden["point"])
    assert_equal "Riverton, NY, US", hidden["label"]
    assert_equal false, hidden["details_public"]
    SECRETS.each { |secret| assert_no_match secret, response.body }
    assert_select "li", text: /City only: the exact place will be announced later/
  end

  test "the icon page maps a public visit at its parish" do
    get icon_path(@icon)
    shown = stop_for(visits(:upcoming))
    assert_equal({ "latitude" => 30.187654, "longitude" => -85.687654, "precision" => "parish" }, shown["point"])
    assert_equal "St. Nicholas Orthodox Church, Springfield, FL, US", shown["label"]
  end

  test "a hidden visit with no city point is left off the map, never placed at the parish" do
    with_city_coordinates(nil) { get icon_path(@icon) }
    assert_nil stop_for(@hidden)
    SECRETS.each { |secret| assert_no_match secret, response.body }
  end

  test "the icon page map leaves out cancelled visits and keeps date order" do
    visits(:upcoming).update!(status: "cancelled")
    with_city_coordinates { get icon_path(@icon) }
    assert_equal [ visits(:past).id, @hidden.id ], map_stops.pluck("id")
    assert_equal %w[past upcoming], map_stops.pluck("timing")
  end

  test "every mapped stop has a list entry for its popup" do
    with_city_coordinates { get icon_path(@icon) }
    map_stops.each { |stop| assert_select "li#visit_#{stop["id"]}" }
  end

  test "the map library loads only on pages with a map, and never preloads" do
    get icon_path(@icon)
    assert_select "link[rel=stylesheet][href*=maplibre-gl]"
    assert_select "meta[name=turbo-visit-control][content=reload]"
    assert_select "link[rel=modulepreload][href*=maplibre]", count: 0

    get root_path
    assert_select "link[rel=stylesheet][href*=maplibre-gl]", count: 0
    assert_select "[data-controller=map]", count: 0
  end

  test "an icon with no visits on the map has no map" do
    @icon.visits.update_all(status: "cancelled")
    get icon_path(@icon)
    assert_select "[data-controller=map]", count: 0
    assert_select "link[rel=stylesheet][href*=maplibre-gl]", count: 0
    assert_select "meta[name=turbo-visit-control]", count: 0
  end

  # ---- Embed ----

  test "the embed has no map unless it asks for one" do
    get embed_icon_path(@icon)
    assert_select "[data-controller=map]", count: 0
    assert_select "script[type=importmap]", count: 0
  end

  test "the embed map shows the listed upcoming visits under the privacy rule" do
    with_city_coordinates([ 41.2, -74.3 ]) { get embed_icon_path(@icon, map: 1) }
    assert_response :success
    assert_equal [ visits(:upcoming).id, @hidden.id ], map_stops.pluck("id")
    assert_equal "city", stop_for(@hidden).dig("point", "precision")
    SECRETS.each { |secret| assert_no_match secret, response.body }
    map_stops.each { |stop| assert_select "li#visit_#{stop["id"]}" }
  end

  test "the embed map leaves out cancelled visits" do
    visits(:upcoming).update!(status: "cancelled")
    with_city_coordinates { get embed_icon_path(@icon, map: 1) }
    assert_equal [ @hidden.id ], map_stops.pluck("id")
  end

  test "the embed map loads only Stimulus and the map controller, never Turbo" do
    get embed_icon_path(@icon, map: 1)
    assert_select "script[type=importmap]", count: 1
    assert_select "script[type=module]", text: /import "embed"/
    assert_select "link[rel=modulepreload][href*=stimulus]"
    assert_select "link[rel=modulepreload][href*=turbo]", count: 0
    assert_select "link[rel=modulepreload][href*=maplibre]", count: 0
    assert_select "link[rel=stylesheet][href*=maplibre-gl]"
    assert_select "header.site-header", count: 0
    assert_nil response.headers["Set-Cookie"]
  end
end
