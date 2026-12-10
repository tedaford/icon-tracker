# SPIKE STUB of IconSerializer#journey and VisitSerializer#map_json from the
# geocoding branch, which is not merged yet. It returns the same stops in
# the same shape, so the map can be built against that contract now:
#
#   { order:, id:, starts_on:, ends_on:, dates:, status:, timing:,
#     details_public:, label:, point: { latitude:, longitude:, precision: } | nil }
#
# The only difference is where city points come from: CityCoordinates (a
# fixed table) instead of the parish's geocoded city_latitude/longitude.
#
# After merging the geocoding branch, replace `JourneyStub.new(icon).journey`
# with `IconSerializer.new(icon, urls: self).journey` (same arguments) in
# IconsController and EmbedsController, then delete this file,
# CityCoordinates and their tests.
class JourneyStub
  PAST_VISIT_LIMIT = IconSerializer::PAST_VISIT_LIMIT

  def initialize(icon, now: Time.current)
    @icon = icon
    @now = now
  end

  def journey(upcoming_only: false, limit: nil)
    stops = public_visits.upcoming
    stops = stops.limit(limit) if limit
    stops = public_visits.past.limit(PAST_VISIT_LIMIT).reverse + stops.to_a unless upcoming_only

    stops.each_with_index.map { |visit, index| { order: index + 1, **map_json(visit) } }
  end

  private

  attr_reader :icon, :now

  def public_visits = icon.visits.publicly_listed.includes(:parish)

  def map_json(visit)
    details_public = visit.details_public?(now)
    {
      id: visit.id,
      starts_on: visit.starts_on.iso8601,
      ends_on: visit.ends_on.iso8601,
      dates: visit.date_range_label,
      status: visit.status,
      timing: timing(visit),
      details_public:,
      label: details_public ? "#{visit.parish.name}, #{visit.parish.location_label}" : visit.parish.location_label,
      point: point(visit, details_public)
    }
  end

  # The parish point only once details are public; otherwise the city's.
  # Never the parish point as a fallback.
  def point(visit, details_public)
    parish = visit.parish
    if details_public && parish.latitude.present? && parish.longitude.present?
      { latitude: parish.latitude.to_f, longitude: parish.longitude.to_f, precision: "parish" }
    elsif (city = CityCoordinates.call(parish))
      { latitude: city[0].to_f, longitude: city[1].to_f, precision: "city" }
    end
  end

  def timing(visit)
    today = now.to_date
    if visit.ends_on < today then "past"
    elsif visit.starts_on > today then "upcoming"
    else "current"
    end
  end
end
