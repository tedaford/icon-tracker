require "test_helper"
require "socket"

class GeocoderTest < ActiveSupport::TestCase
  ADDRESS = { address: "1 Church Street", city: "Springfield", region: "FL", country: "US" }.freeze
  CITY = { city: "Springfield", region: "FL", country: "US" }.freeze

  # ---- Configuration ----

  test "the User-Agent comes from GEOCODER_USER_AGENT, else from APP_HOST" do
    with_env("GEOCODER_USER_AGENT" => "Custom/2.0 (+https://example.org)", "APP_HOST" => "icons.example.org") do
      assert_equal "Custom/2.0 (+https://example.org)", Geocoder.user_agent
    end
    with_env("GEOCODER_USER_AGENT" => nil, "APP_HOST" => "icons.example.org") do
      assert_equal "IconTracker/1.0 (+https://icons.example.org)", Geocoder.user_agent
      assert Geocoder.enabled?
    end
  end

  test "geocoding is off without an identifying User-Agent" do
    with_env("GEOCODER_USER_AGENT" => nil, "APP_HOST" => nil) do
      assert_not Geocoder.enabled?
      assert_raises(ArgumentError) { Geocoder.new }
    end
  end

  # ---- Success ----

  test "an address is looked up with a structured Nominatim query" do
    with_fake_geocoder(address: nominatim_match("30.1876543", "-85.6876543", 30)) do |http|
      result = Geocoder.new.locate_address(**ADDRESS)

      assert_equal BigDecimal("30.187654"), result.latitude
      assert_equal BigDecimal("-85.687654"), result.longitude
      assert_equal "nominatim", result.source

      request = http.requests.sole
      assert_equal "nominatim.openstreetmap.org", request[:uri].host
      assert_equal "https", request[:uri].scheme
      assert_equal({ "street" => "1 Church Street", "city" => "Springfield", "state" => "FL",
                     "countrycodes" => "us", "format" => "jsonv2", "limit" => "1" }, request[:params])
      assert_equal GeocoderTestHelper::TEST_USER_AGENT, request[:headers]["User-Agent"]
    end
  end

  test "a city is looked up from city, region and country only" do
    with_fake_geocoder(city: nominatim_match("30.15", "-85.6", 16)) do |http|
      result = Geocoder.new.locate_city(**CITY)

      assert_equal BigDecimal("30.15"), result.latitude
      params = http.requests.sole[:params]
      assert_equal "settlement", params["featureType"]
      assert_not params.key?("street")
      assert_not params.key?("q")
    end
  end

  test "a country that is not a two-letter code is sent as a fuzzy country" do
    with_fake_geocoder(city: nominatim_match("45.42", "-75.69", 16)) do |http|
      Geocoder.new.locate_city(city: "Ottawa", region: "Ontario", country: "Canada")
      assert_equal "Canada", http.requests.sole[:params]["country"]
      assert_not http.requests.sole[:params].key?("countrycodes")
    end
  end

  test "a US address Nominatim cannot match falls back to the Census Geocoder" do
    with_fake_geocoder(address: nominatim_none, census: census_match(30.18, -85.68)) do |http|
      result = Geocoder.new.locate_address(**ADDRESS)

      assert_equal "census", result.source
      assert_equal BigDecimal("30.18"), result.latitude
      assert_equal BigDecimal("-85.68"), result.longitude
      census = http.requests.last
      assert_equal "geocoding.geo.census.gov", census[:uri].host
      assert_equal "1 Church Street, Springfield, FL", census[:params]["address"]
      assert_equal "Public_AR_Current", census[:params]["benchmark"]
      assert_equal GeocoderTestHelper::TEST_USER_AGENT, census[:headers]["User-Agent"]
    end
  end

  test "a US address still resolves through the Census Geocoder when Nominatim is down" do
    with_fake_geocoder(address: Geocoder::Error.new("Timed out contacting nominatim.openstreetmap.org"),
                       census: census_match(30.18, -85.68)) do
      assert_equal "census", Geocoder.new.locate_address(**ADDRESS).source
    end
  end

  # ---- No result ----

  test "no match returns nil" do
    with_fake_geocoder do |http|
      assert_nil Geocoder.new.locate_address(**ADDRESS)
      assert_nil Geocoder.new.locate_city(**CITY)
      assert_equal %w[nominatim.openstreetmap.org geocoding.geo.census.gov nominatim.openstreetmap.org], http.hosts
    end
  end

  test "addresses outside the US are not sent to the Census Geocoder" do
    with_fake_geocoder do |http|
      assert_nil Geocoder.new.locate_address(address: "1 Rue Exemple", city: "Montréal", region: "QC", country: "CA")
      assert_equal %w[nominatim.openstreetmap.org], http.hosts
    end
  end

  test "a city lookup never returns anything finer than a settlement" do
    with_fake_geocoder(city: nominatim_match("30.15", "-85.6", 26)) do
      assert_nil Geocoder.new.locate_city(**CITY)
    end
  end

  test "an address match coarser than a street does not count" do
    with_fake_geocoder(address: nominatim_match("30.15", "-85.6", 16), census: census_none) do
      assert_nil Geocoder.new.locate_address(**ADDRESS)
    end
  end

  test "blank addresses and cities are not looked up" do
    with_fake_geocoder do |http|
      assert_nil Geocoder.new.locate_address(**ADDRESS, address: " ")
      assert_nil Geocoder.new.locate_city(**CITY, city: "")
      assert_empty http.requests
    end
  end

  # ---- Errors ----

  test "a failure with no fallback raises Geocoder::Error" do
    error = Geocoder::Error.new("nominatim.openstreetmap.org answered HTTP 503", reason: :http_error)
    with_fake_geocoder(address: error, city: error, census: census_none) do
      assert_equal :http_error, assert_raises(Geocoder::Error) { Geocoder.new.locate_address(**ADDRESS) }.reason
      assert_raises(Geocoder::Error) { Geocoder.new.locate_city(**CITY) }
    end
  end

  test "an error carries a reason code for the interface" do
    assert_equal :unknown, Geocoder::Error.new("down").reason
    assert_equal :timeout, Geocoder::Error.new("Timed out", reason: :timeout).reason
    assert_raises(ArgumentError) { Geocoder::Error.new("x", reason: :gremlins) }
  end

  test "an unreadable response raises Geocoder::Error" do
    with_fake_geocoder(city: "<html>Bad gateway</html>") do
      error = assert_raises(Geocoder::Error) { Geocoder.new.locate_city(**CITY) }
      assert_match "Unreadable", error.message
      assert_equal :unreadable, error.reason
    end
  end

  test "unreadable coordinates raise Geocoder::Error" do
    with_fake_geocoder(city: nominatim_match("north", "-85.6", 16)) do
      assert_equal :unreadable, assert_raises(Geocoder::Error) { Geocoder.new.locate_city(**CITY) }.reason
    end
  end

  test "the HTTP client sends the User-Agent and turns HTTP errors into Geocoder::Error" do
    with_local_server("HTTP/1.1 503 Service Unavailable\r\nContent-Length: 0\r\nConnection: close\r\n\r\n") do |uri, received|
      error = assert_raises(Geocoder::Error) do
        Geocoder::HttpClient.new.get(uri, "User-Agent" => "IconTracker-test/1.0")
      end
      assert_match "HTTP 503", error.message
      assert_equal :http_error, error.reason
      assert_match "User-Agent: IconTracker-test/1.0", received.pop
    end
  end

  test "the HTTP client returns the body of a successful response" do
    body = "[]"
    with_local_server("HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: #{body.bytesize}\r\nConnection: close\r\n\r\n#{body}") do |uri|
      assert_equal "[]", Geocoder::HttpClient.new.get(uri, {})
    end
  end

  # ---- Timeout ----

  test "a service that never answers times out as Geocoder::Error" do
    with_local_server(nil) do |uri|
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      error = assert_raises(Geocoder::Error) do
        Geocoder::HttpClient.new(open_timeout: 1, read_timeout: 0.3).get(uri, {})
      end
      assert_match "Timed out", error.message
      assert_equal :timeout, error.reason
      assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, :<, 5
    end
  end

  test "a service that cannot be reached raises Geocoder::Error" do
    server = TCPServer.new("127.0.0.1", 0)
    port = server.addr[1]
    server.close
    error = assert_raises(Geocoder::Error) do
      Geocoder::HttpClient.new(open_timeout: 1, read_timeout: 1).get(URI("http://127.0.0.1:#{port}/search"), {})
    end
    assert_match "Could not reach", error.message
    assert_equal :unreachable, error.reason
  end

  # ---- Throttle and cache ----

  test "the throttle spaces requests at least the interval apart" do
    now = 100.0
    slept = []
    throttle = Geocoder::Throttle.new(interval: 1.0, clock: -> { now }, sleeper: ->(seconds) { slept << seconds })

    throttle.wait
    throttle.wait
    assert_equal [ 1.0 ], slept

    now = 105.0
    throttle.wait
    assert_equal [ 1.0 ], slept, "no wait after a quiet spell"
  end

  test "the throttle is applied to every request" do
    waits = 0
    counting = Object.new
    counting.define_singleton_method(:wait) { waits += 1 }
    with_fake_geocoder(address: nominatim_none, census: census_none) do
      Geocoder.new(throttle: counting).locate_address(**ADDRESS)
    end
    assert_equal 2, waits
  end

  test "results, including no match, are cached" do
    cache = ActiveSupport::Cache::MemoryStore.new
    with_fake_geocoder(city: nominatim_match("30.15", "-85.6", 16), address: nominatim_none, census: census_none) do |http|
      2.times do
        assert_equal BigDecimal("30.15"), Geocoder.new(cache:).locate_city(**CITY).latitude
        assert_nil Geocoder.new(cache:).locate_address(**ADDRESS)
      end
      assert_equal 3, http.requests.size
    end
  end

  test "errors are not cached" do
    cache = ActiveSupport::Cache::MemoryStore.new
    with_fake_geocoder(city: Geocoder::Error.new("down")) do |http|
      2.times { assert_raises(Geocoder::Error) { Geocoder.new(cache:).locate_city(**CITY) } }
      assert_equal 2, http.requests.size
    end
  end

  private

  # A one-connection HTTP server on localhost (not the network). It sends
  # `response`, or never answers when it is nil. Yields the URL and a queue
  # that receives the raw request.
  def with_local_server(response)
    server = TCPServer.new("127.0.0.1", 0)
    received = Queue.new
    thread = Thread.new do
      client = server.accept
      request = +""
      while (line = client.gets) && line != "\r\n"
        request << line
      end
      received << request
      if response
        client.write(response)
      else
        sleep 3
      end
      client.close
    rescue IOError, SystemCallError
      nil
    end
    yield URI("http://127.0.0.1:#{server.addr[1]}/search"), received
  ensure
    thread&.kill
    server&.close
  end
end
