# Tests never reach a geocoding service. Geocoding is off unless a test
# turns it on with with_fake_geocoder, and even then every request goes to
# a fake that answers from the test's own handler.
module GeocoderTestHelper
  # Fails loudly if anything tries a real request.
  class NoNetwork
    def get(uri, _headers)
      raise "Geocoder tried to reach #{uri.host} in a test; use with_fake_geocoder"
    end
  end

  # Records requests and answers them with handler.call(uri, headers): a
  # String body, or an exception to raise.
  class FakeHttp
    attr_reader :requests

    def initialize(handler)
      @handler = handler
      @requests = []
    end

    def get(uri, headers)
      @requests << { uri:, headers:, params: URI.decode_www_form(uri.query.to_s).to_h }
      answer = @handler.call(uri, headers)
      raise answer if answer.is_a?(Exception)
      answer
    end

    def hosts = requests.map { |request| request[:uri].host }
  end

  TEST_USER_AGENT = "IconTracker-test/1.0 (+https://example.org)".freeze

  # Turns geocoding on for the block and routes requests to the fake:
  # Nominatim street lookups get `address`, city lookups get `city`, the
  # Census Geocoder gets `census`. Yields the FakeHttp.
  def with_fake_geocoder(address: nominatim_none, city: nominatim_none, census: census_none, &block)
    handler = lambda do |uri, _headers|
      if uri.host == "geocoding.geo.census.gov" then census
      elsif URI.decode_www_form(uri.query.to_s).to_h.key?("street") then address
      else city
      end
    end
    with_fake_geocoder_handler(handler, &block)
  end

  def with_fake_geocoder_handler(handler)
    previous = [ Geocoder.http_client, Geocoder.throttle ]
    fake = FakeHttp.new(handler)
    Geocoder.http_client = fake
    Geocoder.throttle = Geocoder::Throttle.new(interval: 0)
    with_env("GEOCODER_USER_AGENT" => TEST_USER_AGENT) { yield fake }
  ensure
    Geocoder.http_client, Geocoder.throttle = previous
  end

  def nominatim_match(latitude, longitude, place_rank)
    [ { "lat" => latitude.to_s, "lon" => longitude.to_s, "place_rank" => place_rank, "display_name" => "Somewhere" } ].to_json
  end

  def nominatim_none = "[]"

  def census_match(latitude, longitude)
    { "result" => { "addressMatches" => [ { "matchedAddress" => "SOMEWHERE", "coordinates" => { "x" => longitude, "y" => latitude } } ] } }.to_json
  end

  def census_none = { "result" => { "addressMatches" => [] } }.to_json
end

Geocoder.http_client = GeocoderTestHelper::NoNetwork.new

ActiveSupport.on_load(:active_support_test_case) { include GeocoderTestHelper }
