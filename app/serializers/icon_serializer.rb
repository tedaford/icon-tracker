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
      testimonies: icon.testimonies.publicly_visible.map { |t| testimony_json(t) }
    )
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
