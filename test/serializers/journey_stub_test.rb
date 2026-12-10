require "test_helper"
require_relative "../test_helpers/visit_map_test_helper"

# SPIKE: JourneyStub stands in for IconSerializer#journey until the
# geocoding work is merged; delete this test with it. It checks the stub
# keeps the same shape and the same privacy rule.
class JourneyStubTest < ActiveSupport::TestCase
  include VisitMapTestHelper

  KEYS = %i[order id starts_on ends_on dates status timing details_public label point].freeze

  setup do
    @icon = icons(:pokrov)
    @hidden = visits(:details_hidden)
    parishes(:holy_trinity).update_columns(latitude: 41.234567, longitude: -74.345678)
  end

  def journey(**options) = JourneyStub.new(@icon).journey(**options)
  def stop_for(visit, stops) = stops.find { |stop| stop[:id] == visit.id }

  test "stops have the journey contract's shape, oldest first, numbered from 1" do
    stops = with_city_coordinates { journey }
    stops.each { |stop| assert_equal KEYS.sort, stop.keys.sort }
    assert_equal (1..stops.size).to_a, stops.pluck(:order)
    assert_equal stops.pluck(:starts_on).sort, stops.pluck(:starts_on)
  end

  test "a hidden visit gets the city point and label only" do
    stop = with_city_coordinates([ 41.2, -74.3 ]) { stop_for(@hidden, journey) }
    assert_equal({ latitude: 41.2, longitude: -74.3, precision: "city" }, stop[:point])
    assert_equal "Riverton, NY, US", stop[:label]
    assert_no_match(/41\.23|74\.34|Holy Trinity/, stop.to_json)
  end

  test "a hidden visit without a city point has no point, never the parish one" do
    assert_nil with_city_coordinates(nil) { stop_for(@hidden, journey) }[:point]
  end

  test "the parish point is used once details are public" do
    travel_to @hidden.details_public_at + 1.minute do
      stop = stop_for(@hidden, journey)
      assert_equal({ latitude: 41.234567, longitude: -74.345678, precision: "parish" }, stop[:point])
      assert_equal "Holy Trinity Cathedral, Riverton, NY, US", stop[:label]
    end
  end

  test "cancelled visits are left out, and the embed variant has upcoming stops only" do
    visits(:upcoming).update!(status: "cancelled")
    assert_not_includes journey.pluck(:id), visits(:upcoming).id
    assert_equal [ @hidden.id ], journey(upcoming_only: true, limit: 12).pluck(:id)
  end
end
