# Map locations for a parish: two points, kept apart on purpose.
#
# - latitude/longitude: the parish building. Public only once a visit's
#   details are public (see VisitSerializer).
# - city_latitude/city_longitude: the city's own point, geocoded from city,
#   region and country alone. It says nothing the public location label
#   doesn't already say, so the map may show it before details are public.
#   It is never derived from the parish coordinates.
#
# Each point is filled in by GeocodeParishJob after the parish is created or
# its address changes, unless an editor placed it by hand
# (location_manual / city_location_manual). Typing coordinates in the form
# marks them manual; clearing them hands the point back to the geocoder.
module Parish::Geocoding
  extend ActiveSupport::Concern

  STATUSES = %w[pending found partial not_found failed].freeze
  ADDRESS_FIELDS = %w[address city region country].freeze

  # What a lookup found, stored in geocoding_message as space-separated
  # codes ("parish_found:census city_not_found") so that #geocoding_message
  # can say it in the reader's language (manage.geocoding.outcome).
  OUTCOME_CODE = /\A(?:(?:parish|city)_found:(?:openstreetmap|census)|no_address|address_not_found|city_not_found)\z/

  # Why a lookup failed, stored in geocoding_message as "failed:timeout".
  # The technical detail goes to the log only.
  FAILURE_CODE = /\Afailed:(\w+)\z/

  included do
    validates :geocoding_status, inclusion: { in: STATUSES }, allow_nil: true
    validates :latitude, :city_latitude, numericality: { in: -90..90 }, allow_nil: true
    validates :longitude, :city_longitude, numericality: { in: -180..180 }, allow_nil: true
    validate :coordinates_come_in_pairs

    before_save :mark_hand_placed_points, unless: :writing_geocode?
    before_save :queue_geocoding, unless: :writing_geocode?
    after_commit :enqueue_geocoding, on: %i[create update], if: -> { @geocoding_queued }
  end

  # Form checkbox: look the address up again on save, even if it hasn't
  # changed (for example after a failed lookup).
  attr_reader :geocode_again

  def geocode_again=(value)
    @geocode_again = ActiveModel::Type::Boolean.new.cast(value)
  end

  # The address the geocoder sees; compared with geocoded_query to skip
  # lookups of an unchanged address.
  def geocoding_query
    [ address, city, region, country ].map { |part| part.to_s.squish }.join(" | ")
  end

  # The outcome of the last lookup as sentences in the current language:
  # "Found the parish (OpenStreetMap). Not set: the city was not found."
  # A failed lookup stores "failed:<reason>" (a Geocoder::Error reason) and
  # reads "The address lookup service did not answer in time. Try again
  # later." Older failed rows hold the service's technical English message,
  # which is shown as the general failure; older successful rows hold a
  # finished English sentence, returned as it is.
  def geocoding_message
    stored = super
    return stored if stored.blank?
    return failure_message(stored) if geocoding_status == "failed" || stored.match?(FAILURE_CODE)

    codes = stored.to_s.split
    return stored unless codes.all?(OUTCOME_CODE)

    found, missing = codes.partition { |code| code.include?(":") }
    scope = "manage.geocoding.outcome"
    found = found.map do |code|
      point, source = code.split(":")
      I18n.t("#{scope}.#{point}", source: I18n.t("#{scope}.sources.#{source}"))
    end
    missing = missing.map { |code| I18n.t("#{scope}.#{code}") }
    [
      (I18n.t("#{scope}.found", items: found.to_sentence) if found.any?),
      (I18n.t("#{scope}.missing", items: missing.to_sentence) if missing.any?)
    ].compact.join(" ")
  end

  def coordinates? = latitude.present? && longitude.present?
  def city_coordinates? = city_latitude.present? && city_longitude.present?

  # Looks the parish up and stores the result. Called by GeocodeParishJob;
  # raises Geocoder::Error when a service cannot be reached, leaving the
  # stored points untouched. Returns false when there was nothing to do.
  def geocode!(geocoder: Geocoder.new, force: false)
    return false if location_manual? && city_location_manual?

    query = geocoding_query
    return false if !force && geocoded_query == query && geocoding_status.in?(%w[found partial not_found])

    wants_address = !location_manual? && address.present?
    address_result = geocoder.locate_address(address:, city:, region:, country:) if wants_address
    city_result = geocoder.locate_city(city:, region:, country:) unless city_location_manual?

    with_lock do
      # An editor changed the address while we were looking it up: a newer
      # job will handle it.
      next false if geocoding_query != query

      apply_geocode(query, address_result:, city_result:)
      true
    end
  end

  # Called by GeocodeParishJob once its retries are exhausted. Stores the
  # reason as a code (see FAILURE_CODE) and logs the technical message.
  def record_geocoding_failure!(error)
    reason = error.try(:reason).presence_in(Geocoder::Error::REASONS) || :unknown
    Rails.logger.warn("Geocoding parish #{id} failed (#{reason}): #{error.message}")
    writing_geocode do
      update!(geocoding_status: "failed", geocoding_message: "failed:#{reason}", geocoded_at: Time.current)
    end
  end

  private

  def failure_message(stored)
    reason = stored[FAILURE_CODE, 1]
    reason = "unknown" unless reason&.to_sym.in?(Geocoder::Error::REASONS)
    scope = "manage.geocoding.failure"
    I18n.t("#{scope}.message", reason: I18n.t("#{scope}.reasons.#{reason}"))
  end

  def writing_geocode?
    @writing_geocode.present?
  end

  def writing_geocode
    @writing_geocode = true
    yield
  ensure
    @writing_geocode = false
  end

  def apply_geocode(query, address_result:, city_result:)
    attributes = { geocoded_query: query, geocoded_at: Time.current }
    found = []
    missing = []

    unless location_manual?
      attributes.merge!(latitude: address_result&.latitude, longitude: address_result&.longitude)
      if address.blank?
        missing << "no_address"
      elsif address_result
        found << "parish_found:#{source_code(address_result)}"
      else
        missing << "address_not_found"
      end
    end

    unless city_location_manual?
      attributes.merge!(city_latitude: city_result&.latitude, city_longitude: city_result&.longitude)
      if city_result
        found << "city_found:#{source_code(city_result)}"
      else
        missing << "city_not_found"
      end
    end

    attributes[:geocoding_status] = if missing.empty? then "found"
    elsif found.empty? then "not_found"
    else "partial"
    end
    attributes[:geocoding_message] = (found + missing).join(" ")

    writing_geocode { update!(attributes) }
  end

  def source_code(result)
    result.source == "census" ? "census" : "openstreetmap"
  end

  # An editor who types coordinates placed the point by hand; one who
  # clears them hands it back to the geocoder.
  def mark_hand_placed_points
    if will_save_change_to_latitude? || will_save_change_to_longitude?
      self.location_manual = coordinates?
    end
    if will_save_change_to_city_latitude? || will_save_change_to_city_longitude?
      self.city_location_manual = city_coordinates?
    end
  end

  def queue_geocoding
    @geocoding_queued = false
    return unless Geocoder.enabled?
    return if location_manual? && city_location_manual?

    @geocoding_forced = geocode_again ||
      (will_save_change_to_location_manual? && !location_manual?) ||
      (will_save_change_to_city_location_manual? && !city_location_manual?)
    return unless new_record? || @geocoding_forced || ADDRESS_FIELDS.any? { |field| will_save_change_to_attribute?(field) }

    self.geocoding_status = "pending"
    self.geocoding_message = nil
    @geocoding_queued = true
  end

  def enqueue_geocoding
    @geocoding_queued = false
    GeocodeParishJob.perform_later(self, force: @geocoding_forced.present?)
  end

  def coordinates_come_in_pairs
    if latitude.present? != longitude.present?
      errors.add(:base, :parish_coordinates_unpaired)
    end
    if city_latitude.present? != city_longitude.present?
      errors.add(:base, :city_coordinates_unpaired)
    end
  end
end
