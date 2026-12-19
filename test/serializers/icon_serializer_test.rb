# Unit tests for IconSerializer#journey and the visit privacy rule in
# #summary / #detail (invariant 1).
require "test_helper"

class IconSerializerTest < ActiveSupport::TestCase
  # URL helpers with their own host, so the app-wide default_url_options
  # (shared by every later test on this worker) are never touched. Setting
  # [:host] back to nil afterwards left a nil host that broke *_url helpers
  # in other tests.
  class Urls
    include Rails.application.routes.url_helpers

    def default_url_options = { host: "example.org" }
  end

  def serializer(icon) = IconSerializer.new(icon, urls: Urls.new)

  def new_icon(slug) = Icon.create!(name: "#{slug.humanize} icon", slug:)

  def new_visit(icon, parish:, starts_on:, ends_on:, status: "confirmed", **attrs)
    Visit.create!(icon:, parish:, starts_on:, ends_on:, status:, **attrs)
  end

  test "journey is ordered oldest first with consecutive order numbers" do
    icon = new_icon("journey-order")
    visits = [
      new_visit(icon, parish: parishes(:st_nicholas), starts_on: 5.days.ago.to_date, ends_on: 4.days.ago.to_date),
      new_visit(icon, parish: parishes(:holy_trinity), starts_on: 2.days.ago.to_date, ends_on: 1.day.ago.to_date),
      new_visit(icon, parish: parishes(:st_nicholas), starts_on: 3.days.from_now.to_date, ends_on: 4.days.from_now.to_date)
    ]

    stops = serializer(icon).journey

    assert_equal visits.map(&:id), stops.map { _1[:id] }
    assert_equal (1..visits.size).to_a, stops.map { _1[:order] }
  end

  test "cancelled visits never appear in journey or detail" do
    icon = new_icon("journey-cancelled")
    cancelled = new_visit(icon, parish: parishes(:st_nicholas),
      starts_on: 10.days.from_now.to_date, ends_on: 11.days.from_now.to_date, status: "cancelled")
    confirmed = new_visit(icon, parish: parishes(:st_nicholas),
      starts_on: 20.days.from_now.to_date, ends_on: 21.days.from_now.to_date)

    stops = serializer(icon).journey
    assert_equal [ confirmed.id ], stops.map { _1[:id] }

    detail = serializer(icon).detail
    ids = %i[past_visits upcoming_visits].flat_map { |key| detail[key].map { _1[:id] } } +
      detail[:journey].map { _1[:id] }
    assert_not_includes ids, cancelled.id
  end

  test "journey includes at most PAST_VISIT_LIMIT past visits, the most recent ones" do
    icon = new_icon("journey-limit")
    limit = IconSerializer::PAST_VISIT_LIMIT
    # Oldest first: visit i ends i + 1 days ago.
    visits = (1..(limit + 2)).map do |i|
      new_visit(icon, parish: parishes(:st_nicholas),
        starts_on: (i + 2).days.ago.to_date, ends_on: (i + 1).days.ago.to_date)
    end

    stops = serializer(icon).journey

    assert_equal limit, stops.size
    assert_equal visits.first(limit).reverse.map(&:id), stops.map { _1[:id] }
    visits.last(2).each { |oldest| assert_not_includes stops.map { _1[:id] }, oldest.id }
  end

  test "journey with upcoming_only has no past visits and respects the limit" do
    icon = new_icon("journey-upcoming")
    new_visit(icon, parish: parishes(:st_nicholas), starts_on: 3.days.ago.to_date, ends_on: 1.day.ago.to_date)
    soon = new_visit(icon, parish: parishes(:st_nicholas),
      starts_on: 2.days.from_now.to_date, ends_on: 3.days.from_now.to_date)
    later = new_visit(icon, parish: parishes(:holy_trinity),
      starts_on: 10.days.from_now.to_date, ends_on: 11.days.from_now.to_date)
    latest = new_visit(icon, parish: parishes(:holy_trinity),
      starts_on: 30.days.from_now.to_date, ends_on: 31.days.from_now.to_date)

    stops = serializer(icon).journey(upcoming_only: true)
    assert_equal [ soon.id, later.id, latest.id ], stops.map { _1[:id] }
    assert_equal (1..3).to_a, stops.map { _1[:order] }

    limited = serializer(icon).journey(upcoming_only: true, limit: 2)
    assert_equal [ soon.id, later.id ], limited.map { _1[:id] }
    assert_equal [ 1, 2 ], limited.map { _1[:order] }
  end

  test "journey marks stops as past, current or upcoming" do
    today = Date.current
    icon = new_icon("journey-timing")
    travel_to Time.zone.local(today.year, today.month, today.day, 12, 0, 0) do
      ended = new_visit(icon, parish: parishes(:st_nicholas), starts_on: (today - 3).to_s, ends_on: (today - 1).to_s)
      running = new_visit(icon, parish: parishes(:st_nicholas), starts_on: (today - 1).to_s, ends_on: (today + 1).to_s)
      starting = new_visit(icon, parish: parishes(:st_nicholas), starts_on: (today + 1).to_s, ends_on: (today + 3).to_s)

      stops = serializer(icon).journey.index_by { _1[:id] }
      assert_equal "past", stops[ended.id][:timing]
      assert_equal "current", stops[running.id][:timing]
      assert_equal "upcoming", stops[starting.id][:timing]
    end
  end

  test "before details_public_at a stop hides the parish and shows only the city point" do
    visit = visits(:details_hidden)
    stop = serializer(visit.icon).journey.find { _1[:id] == visit.id }

    assert_not stop[:details_public]
    assert_not_includes stop[:label], visit.parish.name
    assert_equal visit.parish.location_label, stop[:label]

    point = stop[:point]
    assert_not_nil point
    assert_equal "city", point[:precision]
    assert_equal visit.parish.city_latitude.to_f, point[:latitude]
    assert_equal visit.parish.city_longitude.to_f, point[:longitude]
    assert_not_equal visit.parish.latitude.to_f, point[:latitude]
    assert_not_equal visit.parish.longitude.to_f, point[:longitude]
  end

  test "after details_public_at a stop reveals the parish point" do
    visit = visits(:details_hidden)
    travel_to visit.details_public_at + 1.day do
      stop = serializer(visit.icon).journey.find { _1[:id] == visit.id }

      assert stop[:details_public]
      assert_equal "parish", stop[:point][:precision]
      assert_equal visit.parish.latitude.to_f, stop[:point][:latitude]
      assert_equal visit.parish.longitude.to_f, stop[:point][:longitude]
      assert_not_equal visit.parish.city_latitude.to_f, stop[:point][:latitude]
      assert_includes stop[:label], visit.parish.name
    end
  end

  test "a visit whose parish has no coordinates gets no point and does not raise" do
    parish = Parish.create!(name: "Nowhere Parish", city: "Nowhere", region: "TX", country: "US")
    icon = new_icon("journey-no-coordinates")
    visit = new_visit(icon, parish:, starts_on: 1.day.from_now.to_date, ends_on: 2.days.from_now.to_date)

    stop = serializer(icon).journey.find { _1[:id] == visit.id }

    assert_not_nil stop
    assert_nil stop[:point]
  end

  test "detail never exposes a testimony contact, even for approved testimonies" do
    icon = icons(:pokrov)
    Testimony.create!(icon:, visit: visits(:past),
      body: "An approved testimony with a contact on file.",
      display_name: "A careful parishioner",
      contact: "secret-contact@example.test",
      consent_to_publish: true, status: "approved")

    detail = serializer(icon).detail
    assert_includes detail[:testimonies].map { _1[:display_name] }, "A careful parishioner"
    assert_not_includes detail.to_json, "secret-contact@example.test"
  end

  test "detail and journey never expose the name or address of a visit whose details are not public" do
    parish = Parish.create!(name: "Hidden Hills Orthodox Parish", address: "9 Secret Lane",
      city: "Ocalala", region: "FL", country: "US")
    icon = icons(:pokrov)
    new_visit(icon, parish:, starts_on: 30.days.from_now.to_date, ends_on: 31.days.from_now.to_date,
      details_public_at: 60.days.from_now)

    json = serializer(icon).detail.to_json
    assert_not_includes json, parish.name
    assert_not_includes json, parish.address
    assert_not_includes serializer(icon).journey.to_json, parish.name
    assert_not_includes serializer(icon).journey.to_json, parish.address
  end
end
