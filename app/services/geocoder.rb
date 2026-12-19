require "net/http"

# Turns a parish address into coordinates using free, keyless services:
#
# 1. OpenStreetMap Nominatim (https://nominatim.openstreetmap.org), worldwide.
#    Usage policy: https://operations.osmfoundation.org/policies/nominatim/
#    (at most 1 request per second, an identifying User-Agent, no bulk
#    geocoding, cache results, credit OpenStreetMap; data is ODbL).
# 2. The US Census Geocoder (https://geocoding.geo.census.gov), as a fallback
#    for US street addresses that Nominatim cannot match. US only.
#
# Two kinds of lookup:
#
# - #locate_address: the parish building, from the street address.
# - #locate_city: the city's own point, from city, region and country only.
#   It never sees the street address, so it can reveal no more than the
#   public location label ("Springfield, IL, US"). This is the point the
#   public map shows while a visit's details are hidden.
#
# Each returns a Geocoder::Result or nil (no match) and raises Geocoder::Error
# when a service cannot be reached (timeout, HTTP error, bad response). The
# error's message is technical English for the logs; its #reason is a code
# that Parish#geocoding_message words for the reader.
# Requests from this process are spaced at least a second apart, and results
# are cached, so repeated lookups of the same place cost nothing.
#
# Geocoding is off unless a User-Agent can be built (see .user_agent): the
# public Nominatim rejects anonymous clients, and development and test never
# call the network by accident.
class Geocoder
  NOMINATIM_URL = "https://nominatim.openstreetmap.org/search".freeze
  CENSUS_URL = "https://geocoding.geo.census.gov/geocoder/locations/onelineaddress".freeze

  OPEN_TIMEOUT = 5 # seconds
  READ_TIMEOUT = 10 # seconds
  MIN_INTERVAL = 1.0 # seconds between requests (Nominatim usage policy)
  FOUND_TTL = 30.days
  NOT_FOUND_TTL = 1.day

  # Nominatim place_rank: 16 city, 18 town, 19 village, 20 hamlet/suburb,
  # 26-27 street, 30 house. A city point must be a settlement, never
  # anything finer; an address match must be at least street level.
  MAX_CITY_PLACE_RANK = 20
  MIN_ADDRESS_PLACE_RANK = 26

  Result = Data.define(:latitude, :longitude, :source)

  # message: technical detail for the logs ("nominatim.example.org answered
  # HTTP 503"). reason: what went wrong, one of REASONS, for the interface.
  class Error < StandardError
    REASONS = %i[http_error timeout unreachable unreadable unknown].freeze

    attr_reader :reason

    def initialize(message = nil, reason: :unknown)
      raise ArgumentError, "unknown Geocoder::Error reason #{reason.inspect}" unless reason.in?(REASONS)

      super(message)
      @reason = reason
    end
  end

  # Ensures at least `interval` seconds between requests made by this
  # process. GeocodeParishJob limits itself to one running job at a time,
  # so this holds across processes too.
  class Throttle
    def initialize(interval:, clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }, sleeper: ->(seconds) { sleep(seconds) })
      @interval = interval
      @clock = clock
      @sleeper = sleeper
      @mutex = Mutex.new
      @next_at = nil
    end

    def wait
      @mutex.synchronize do
        now = @clock.call
        if @next_at && @next_at > now
          @sleeper.call(@next_at - now)
          now = @next_at
        end
        @next_at = now + @interval
      end
    end
  end

  # GET with timeouts, returning the response body. Every failure becomes a
  # Geocoder::Error.
  class HttpClient
    def initialize(open_timeout: OPEN_TIMEOUT, read_timeout: READ_TIMEOUT)
      @open_timeout = open_timeout
      @read_timeout = read_timeout
    end

    def get(uri, headers)
      response = Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https",
        open_timeout: @open_timeout, read_timeout: @read_timeout, write_timeout: @read_timeout) do |http|
        http.request(Net::HTTP::Get.new(uri, headers))
      end
      raise Error.new("#{uri.host} answered HTTP #{response.code}", reason: :http_error) unless response.is_a?(Net::HTTPSuccess)
      response.body
    rescue Net::OpenTimeout, Net::ReadTimeout, Net::WriteTimeout
      raise Error.new("Timed out contacting #{uri.host}", reason: :timeout)
    rescue SocketError, SystemCallError, IOError, OpenSSL::SSL::SSLError, Net::ProtocolError => e
      raise Error.new("Could not reach #{uri.host} (#{e.class.name})", reason: :unreachable)
    end
  end

  # Swappable in tests, like TurnstileVerification.verifier.
  cattr_accessor :http_client, default: HttpClient.new
  cattr_accessor :throttle, default: Throttle.new(interval: MIN_INTERVAL)

  # GEOCODER_USER_AGENT if set, otherwise one built from APP_HOST so the
  # service operators can see which site is calling. Never a personal email.
  def self.user_agent
    ENV["GEOCODER_USER_AGENT"].presence ||
      (ENV["APP_HOST"].present? && "IconTracker/1.0 (+https://#{ENV["APP_HOST"]})") ||
      nil
  end

  # Geocoding runs only when all of these hold:
  # - a User-Agent is available (GEOCODER_USER_AGENT or APP_HOST),
  # - the server-level kill switch GEOCODING_DISABLED is not set,
  # - an admin has not turned it off at /admin/settings.
  def self.enabled?
    user_agent.present? && !disabled_by_environment? && SiteSetting.current.geocoding_enabled?
  end

  def self.disabled_by_environment? = ActiveModel::Type::Boolean.new.cast(ENV["GEOCODING_DISABLED"].presence) == true

  def initialize(user_agent: self.class.user_agent, http_client: self.class.http_client,
                 throttle: self.class.throttle, cache: Rails.cache)
    raise ArgumentError, "Geocoder needs a User-Agent (set GEOCODER_USER_AGENT or APP_HOST)" if user_agent.blank?

    @user_agent = user_agent
    @http_client = http_client
    @throttle = throttle
    @cache = cache
  end

  def locate_address(address:, city:, region:, country:)
    return nil if address.blank? || city.blank?

    params = { street: address, city:, state: region.presence }.compact.merge(country_params(country))
    begin
      found = nominatim(params, min_rank: MIN_ADDRESS_PLACE_RANK)
    rescue Error => nominatim_error
      # Fall through: a US address can still be found by the Census Bureau.
    end

    found || census(address:, city:, region:, country:) || (raise nominatim_error if nominatim_error)
  end

  def locate_city(city:, region:, country:)
    return nil if city.blank?

    params = { city:, state: region.presence, featureType: "settlement" }.compact.merge(country_params(country))
    nominatim(params, max_rank: MAX_CITY_PLACE_RANK)
  end

  private

  attr_reader :user_agent, :http_client, :throttle, :cache

  # A two-letter code is a hard filter; anything else is a fuzzy match.
  def country_params(country)
    code = country.to_s.strip
    code.match?(/\A[A-Za-z]{2}\z/) ? { countrycodes: code.downcase } : { country: code.presence }.compact
  end

  def nominatim(params, min_rank: nil, max_rank: nil)
    uri = URI(NOMINATIM_URL)
    uri.query = URI.encode_www_form(params.merge(format: "jsonv2", limit: 1))

    cached(uri) do
      match = parse_json(fetch(uri)).first
      next nil unless match.is_a?(Hash)

      rank = match["place_rank"]&.to_i
      next nil if rank.nil? || (min_rank && rank < min_rank) || (max_rank && rank > max_rank)

      result(match["lat"], match["lon"], "nominatim")
    end
  end

  def census(address:, city:, region:, country:)
    return nil unless country.to_s.strip.casecmp?("US")

    uri = URI(CENSUS_URL)
    uri.query = URI.encode_www_form(
      address: [ address, city, region ].compact_blank.join(", "),
      benchmark: "Public_AR_Current",
      format: "json"
    )

    cached(uri) do
      match = parse_json(fetch(uri)).dig("result", "addressMatches")&.first
      coordinates = match.is_a?(Hash) ? match["coordinates"] : nil
      next nil unless coordinates.is_a?(Hash)

      result(coordinates["y"], coordinates["x"], "census")
    end
  end

  def fetch(uri)
    throttle.wait
    http_client.get(uri, "User-Agent" => user_agent, "Accept" => "application/json")
  end

  def parse_json(body)
    JSON.parse(body)
  rescue JSON::ParserError, TypeError
    raise Error.new("Unreadable response from the geocoding service", reason: :unreadable)
  end

  def result(latitude, longitude, source)
    latitude = BigDecimal(latitude.to_s).round(6)
    longitude = BigDecimal(longitude.to_s).round(6)
    return nil unless latitude.between?(-90, 90) && longitude.between?(-180, 180)

    Result.new(latitude:, longitude:, source:)
  rescue ArgumentError
    raise Error.new("Unreadable coordinates from the geocoding service", reason: :unreadable)
  end

  # Results (including "no match") are cached by request URL, so the same
  # place is not looked up twice. Errors are not cached.
  def cached(uri)
    key = "geocoder/v1/#{Digest::SHA256.hexdigest(uri.to_s)}"
    if (hit = cache.read(key))
      return hit[:found] ? Result.new(**hit.slice(:latitude, :longitude, :source)) : nil
    end

    found = yield
    entry = found ? { found: true, **found.to_h } : { found: false }
    cache.write(key, entry, expires_in: found ? FOUND_TTL : NOT_FOUND_TTL)
    found
  end
end
