# Public JSON for a visit. Until the visit's details are public it exposes
# only the dates, status and city/region/country: never the parish name,
# address, coordinates, schedule or notes.
#
# The map point follows the same rule: the parish's own coordinates only
# once details are public, otherwise the city's point (geocoded from city,
# region and country alone, so it reveals nothing the location label
# doesn't). Never anything in between, and never the parish point as a
# fallback.
class VisitSerializer
  def initialize(visit, now: Time.current)
    @visit = visit
    @now = now
  end

  def as_json(*)
    base = {
      id: visit.id,
      starts_on: visit.starts_on.iso8601,
      ends_on: visit.ends_on.iso8601,
      status: visit.status,
      location: visit.parish.location_label,
      details_public: details_public?,
      point: point
    }

    if details_public?
      base.merge(parish: parish_json, schedule: visit.schedule.presence, notes: visit.notes.presence)
    else
      base.merge(details_public_at: visit.details_public_at&.utc&.iso8601)
    end
  end

  # One stop of the map's journey (see IconSerializer#journey).
  def map_json
    {
      id: visit.id,
      starts_on: visit.starts_on.iso8601,
      ends_on: visit.ends_on.iso8601,
      dates: visit.date_range_label,
      status: visit.status,
      timing: timing,
      details_public: details_public?,
      label: label,
      point: point
    }
  end

  # { latitude:, longitude:, precision: "parish" | "city" }, or nil when
  # the visit has no point the public may see yet.
  def point
    parish = visit.parish
    if details_public? && parish.coordinates?
      { latitude: parish.latitude.to_f, longitude: parish.longitude.to_f, precision: "parish" }
    elsif parish.city_coordinates?
      { latitude: parish.city_latitude.to_f, longitude: parish.city_longitude.to_f, precision: "city" }
    end
  end

  private

  attr_reader :visit, :now

  def details_public? = visit.details_public?(now)

  def label
    location = visit.parish.location_label
    details_public? ? "#{visit.parish.name}, #{location}" : location
  end

  def timing
    today = now.to_date
    if visit.ends_on < today then "past"
    elsif visit.starts_on > today then "upcoming"
    else "current"
    end
  end

  def parish_json
    parish = visit.parish
    {
      name: parish.name,
      jurisdiction: parish.jurisdiction.presence,
      address: parish.address.presence,
      city: parish.city,
      region: parish.region.presence,
      country: parish.country,
      latitude: parish.latitude&.to_f,
      longitude: parish.longitude&.to_f,
      website: parish.website.presence
    }
  end
end
