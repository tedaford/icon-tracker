# Helpers for tests of pages with a visit map. Not loaded by default:
# `require_relative "../test_helpers/visit_map_test_helper"` and include it.
module VisitMapTestHelper
  # SPIKE: gives every parish this city point (nil: none) through the
  # CityCoordinates stub, and restores the real lookup afterwards. Once
  # parishes store their geocoded city point, set city_latitude and
  # city_longitude on the fixture instead.
  def with_city_coordinates(point = [ 41.2, -74.3 ])
    previous = CityCoordinates.lookup
    CityCoordinates.lookup = ->(_parish) { point }
    yield
  ensure
    CityCoordinates.lookup = previous
  end

  # The stops rendered into the map's data attribute.
  def map_stops
    element = css_select("[data-controller=map]").first
    assert element, "expected a map on the page"
    JSON.parse(element["data-map-stops-value"])
  end
end
