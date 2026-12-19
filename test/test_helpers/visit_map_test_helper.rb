# Helpers for tests of pages with a visit map. Not loaded by default:
# `require_relative "../test_helpers/visit_map_test_helper"` and include it.
module VisitMapTestHelper
  # Gives every parish this geocoded city point (nil: none) for the block.
  # Tests run in a transaction, so fixtures are restored afterwards anyway.
  def with_city_coordinates(point = [ 41.2, -74.3 ])
    latitude, longitude = point
    Parish.update_all(city_latitude: latitude, city_longitude: longitude)
    yield
  end

  # The stops rendered into the map's data attribute.
  def map_stops
    element = css_select("[data-controller=map]").first
    assert element, "expected a map on the page"
    JSON.parse(element["data-map-stops-value"])
  end
end
