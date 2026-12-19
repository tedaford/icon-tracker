# Public JSON for a published icon. `urls` is anything that responds to the
# route helpers (a controller or view context), so links are absolute.
class IconSerializer
  PAST_VISIT_LIMIT = 50

  def initialize(icon, urls:)
    @icon = icon
    @urls = urls
  end

  # Used by /icons.json.
  def summary
    {
      slug: icon.slug,
      name: icon.name,
      summary: icon.summary.presence,
      feast_days: icon.feast_days.presence,
      # The guardian's text in other languages, e.g. { "ru": { "name": ... } }.
      translations: icon.translations,
      url: urls.icon_url(icon),
      json_url: urls.icon_url(icon, format: :json),
      embed_url: urls.embed_icon_url(icon),
      image_url: image_url,
      upcoming_visits: visits(public_visits.upcoming)
    }
  end

  # Used by /icons/:slug.json.
  def detail
    summary.merge(
      history: icon.history.presence,
      public_contact: icon.public_contact.presence,
      past_visits: visits(public_visits.past.limit(PAST_VISIT_LIMIT)),
      journey: journey,
      testimonies: icon.testimonies.publicly_visible.map { |t| testimony_json(t) }
    )
  end

  # The icon's journey for the public map: the most recent past visits and
  # all upcoming ones, oldest first, numbered from 1 in `order`. Each stop's
  # `point` obeys the visit privacy rule (see VisitSerializer#point). Views
  # can call this directly; the embed passes upcoming_only: true and its
  # own limit.
  def journey(upcoming_only: false, limit: nil)
    stops = public_visits.upcoming
    stops = stops.limit(limit) if limit
    stops = public_visits.past.limit(PAST_VISIT_LIMIT).reverse + stops.to_a unless upcoming_only

    now = Time.current
    stops.each_with_index.map do |visit, index|
      { order: index + 1, **VisitSerializer.new(visit, now:).map_json }
    end
  end

  private

  attr_reader :icon, :urls

  def public_visits = icon.visits.publicly_listed.includes(:parish)

  def visits(scope)
    now = Time.current
    scope.map { |visit| VisitSerializer.new(visit, now:).as_json }
  end

  # Only the published fields; the private contact is never included.
  def testimony_json(testimony)
    {
      id: testimony.id,
      display_name: testimony.public_attribution,
      body: testimony.body,
      submitted_on: testimony.created_at.to_date.iso8601
    }
  end

  def image_url
    urls.rails_blob_url(icon.image) if icon.image.attached?
  end
end
