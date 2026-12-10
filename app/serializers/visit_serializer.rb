# Public JSON for a visit. Until the visit's details are public it exposes
# only the dates, status and city/region/country: never the parish name,
# address, coordinates, schedule or notes.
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
      details_public: details_public?
    }

    if details_public?
      base.merge(parish: parish_json, schedule: visit.schedule.presence, notes: visit.notes.presence)
    else
      base.merge(details_public_at: visit.details_public_at&.iso8601)
    end
  end

  private

  attr_reader :visit, :now

  def details_public? = visit.details_public?(now)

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
