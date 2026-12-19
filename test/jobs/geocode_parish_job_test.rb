require "test_helper"

class GeocodeParishJobTest < ActiveJob::TestCase
  PARISH = { name: "St. Herman Chapel", address: "5 Mission Road", city: "Kodiak", region: "AK", country: "US" }.freeze

  # ---- Queueing ----

  test "creating a parish queues a lookup without doing it in the request" do
    with_fake_geocoder do |http|
      assert_enqueued_with(job: GeocodeParishJob) { Parish.create!(PARISH) }
      assert_equal "pending", Parish.find_by!(name: PARISH[:name]).geocoding_status
      assert_empty http.requests
    end
  end

  test "nothing is queued while geocoding is not configured" do
    with_env("GEOCODER_USER_AGENT" => nil, "APP_HOST" => nil) do
      assert_no_enqueued_jobs { Parish.create!(PARISH) }
      assert_nil Parish.find_by!(name: PARISH[:name]).geocoding_status
    end
  end

  test "nothing is queued or looked up while an admin has turned geocoding off" do
    SiteSetting.current.update!(geocoding_enabled: false, geocoding_disabled_reason: "Provider asked us to pause")
    with_fake_geocoder do |http|
      assert_no_enqueued_jobs { Parish.create!(PARISH) }
      GeocodeParishJob.perform_now(parishes(:st_nicholas), force: true)
      assert_empty http.requests
    end
  end

  test "GEOCODING_DISABLED forces geocoding off regardless of the admin switch" do
    with_fake_geocoder do |http|
      with_env("GEOCODING_DISABLED" => "true") do
        assert_not Geocoder.enabled?
        assert_no_enqueued_jobs { Parish.create!(PARISH) }
        GeocodeParishJob.perform_now(parishes(:st_nicholas), force: true)
        assert_empty http.requests
      end
      with_env("GEOCODING_DISABLED" => "false") { assert Geocoder.enabled? }
    end
  end

  test "only address changes queue a lookup" do
    parish = Parish.create!(PARISH)
    with_fake_geocoder do
      assert_no_enqueued_jobs { parish.update!(name: "Renamed", website: "https://example.org") }
      assert_enqueued_jobs(1, only: GeocodeParishJob) { parish.update!(address: "6 Mission Road") }
      assert_enqueued_jobs(1, only: GeocodeParishJob) { parish.update!(city: "Kodiak Island") }
    end
  end

  test "asking to look the address up again queues a forced lookup" do
    parish = Parish.create!(PARISH)
    with_fake_geocoder do
      assert_enqueued_with(job: GeocodeParishJob, args: [ parish, { force: true } ]) do
        parish.update!(geocode_again: "1")
      end
    end
  end

  # ---- Results ----

  test "stores both points and the outcome" do
    with_fake_geocoder(address: nominatim_match("57.791234", "-152.401234", 30),
                       city: nominatim_match("57.79", "-152.4", 16)) do |http|
      parish = perform_enqueued_jobs { Parish.create!(PARISH) }.reload

      assert_equal BigDecimal("57.791234"), parish.latitude
      assert_equal BigDecimal("-152.401234"), parish.longitude
      assert_equal BigDecimal("57.79"), parish.city_latitude
      assert_equal BigDecimal("-152.4"), parish.city_longitude
      assert_equal "found", parish.geocoding_status
      assert_match "Found the parish (OpenStreetMap) and the city (OpenStreetMap)", parish.geocoding_message
      assert_equal parish.geocoding_query, parish.geocoded_query
      assert_not_nil parish.geocoded_at
      assert_not parish.location_manual?
      assert_not parish.city_location_manual?
      assert_equal 2, http.requests.size
    end
  end

  test "the lookup is in the audit trail" do
    parish = Parish.create!(PARISH)
    with_fake_geocoder(address: nominatim_match("57.791234", "-152.401234", 30), city: nominatim_match("57.79", "-152.4", 16)) do
      assert_difference -> { parish.versions.count } do
        GeocodeParishJob.perform_now(parish)
      end
    end
    changes = parish.versions.last.changeset
    assert_equal [ nil, BigDecimal("57.791234") ], changes["latitude"]
    assert_equal [ nil, BigDecimal("57.79") ], changes["city_latitude"]
    assert_nil parish.versions.last.whodunnit
  end

  test "an address that is not found leaves only the city point" do
    parish = Parish.create!(PARISH)
    parish.update_columns(latitude: 1, longitude: 2)
    with_fake_geocoder(address: nominatim_none, census: census_none, city: nominatim_match("57.79", "-152.4", 16)) do
      GeocodeParishJob.perform_now(parish)
    end
    parish.reload
    assert_nil parish.latitude, "a stale pin for the old address is cleared"
    assert_equal BigDecimal("57.79"), parish.city_latitude
    assert_equal "partial", parish.geocoding_status
    assert_match "the street address was not found", parish.geocoding_message
  end

  test "nothing found" do
    parish = Parish.create!(PARISH)
    with_fake_geocoder { GeocodeParishJob.perform_now(parish) }
    parish.reload
    assert_equal "not_found", parish.geocoding_status
    assert_not parish.coordinates?
    assert_not parish.city_coordinates?
  end

  test "an unchanged address is not looked up again" do
    parish = Parish.create!(PARISH)
    with_fake_geocoder(city: nominatim_match("57.79", "-152.4", 16)) do |http|
      GeocodeParishJob.perform_now(parish)
      assert_equal 3, http.requests.size

      GeocodeParishJob.perform_now(parish.reload)
      assert_equal 3, http.requests.size

      GeocodeParishJob.perform_now(parish, force: true)
      assert_equal 6, http.requests.size
    end
  end

  test "a result for an address that changed meanwhile is thrown away" do
    parish = Parish.create!(PARISH)
    handler = lambda do |_uri, _headers|
      Parish.where(id: parish.id).update_all(address: "7 Other Road")
      nominatim_match("57.791234", "-152.401234", 30)
    end
    with_fake_geocoder_handler(handler) do
      assert_not parish.geocode!
    end
    assert_nil parish.reload.latitude
  end

  # ---- Errors and timeouts ----

  test "a service error is retried, then recorded" do
    error = Geocoder::Error.new("nominatim.openstreetmap.org answered HTTP 503", reason: :http_error)
    with_fake_geocoder(address: error, city: error, census: census_none) do |http|
      parish = perform_enqueued_jobs { Parish.create!(PARISH) }.reload

      assert_equal "failed", parish.geocoding_status
      assert_equal "failed:http_error", parish[:geocoding_message], "a code, not the technical message"
      assert_equal "The address lookup service answered with an error. Please try again later.", parish.geocoding_message
      assert_equal 3, http.requests.count { |request| request[:params].key?("street") }, "three attempts"
    end
  end

  test "a timeout keeps the old points and is recorded" do
    parish = Parish.create!(PARISH)
    parish.update_columns(latitude: 57.7, longitude: -152.4, city_latitude: 57.79, city_longitude: -152.4)
    timeout = Geocoder::Error.new("Timed out contacting nominatim.openstreetmap.org", reason: :timeout)
    with_fake_geocoder(address: timeout, city: timeout, census: timeout) do
      perform_enqueued_jobs { GeocodeParishJob.perform_later(parish) }
    end
    parish.reload
    assert_equal "failed", parish.geocoding_status
    assert_equal "failed:timeout", parish[:geocoding_message]
    assert_match "did not answer in time", parish.geocoding_message
    assert_equal BigDecimal("57.7"), parish.latitude
    assert_equal BigDecimal("57.79"), parish.city_latitude
  end

  test "a deleted parish is skipped" do
    parish = Parish.create!(PARISH)
    with_fake_geocoder do |http|
      job = GeocodeParishJob.perform_later(parish)
      parish.destroy!
      assert_nothing_raised { perform_enqueued_jobs }
      assert_empty http.requests
      assert job
    end
  end

  # ---- Manual override ----

  test "a pin placed by hand is never moved by the geocoder" do
    parish = Parish.create!(PARISH.merge(latitude: "57.700001", longitude: "-152.500001"))
    assert parish.location_manual?, "typing coordinates marks the pin as placed by hand"

    with_fake_geocoder(address: nominatim_match("57.791234", "-152.401234", 30), city: nominatim_match("57.79", "-152.4", 16)) do |http|
      parish.update!(address: "6 Mission Road")
      perform_enqueued_jobs

      parish.reload
      assert_equal BigDecimal("57.700001"), parish.latitude
      assert_equal BigDecimal("-152.500001"), parish.longitude
      assert_equal BigDecimal("57.79"), parish.city_latitude, "the city point is still looked up"
      assert_not http.requests.any? { |request| request[:params].key?("street") }, "the street address is not even sent"
    end
  end

  test "points placed by hand on both sides mean no lookups at all" do
    with_fake_geocoder do |http|
      parish = Parish.create!(PARISH.merge(latitude: "57.7", longitude: "-152.5", city_latitude: "57.79", city_longitude: "-152.4"))
      assert parish.location_manual?
      assert parish.city_location_manual?
      assert_no_enqueued_jobs { parish.update!(address: "6 Mission Road") }
      assert_not parish.geocode!(force: true)
      assert_empty http.requests
    end
  end

  test "a pin placed by hand while a lookup is running is kept" do
    parish = Parish.create!(PARISH)
    handler = lambda do |_uri, _headers|
      Parish.where(id: parish.id).update_all(latitude: 57.7, longitude: -152.5, location_manual: true)
      nominatim_match("57.791234", "-152.401234", 30)
    end
    with_fake_geocoder_handler(handler) { parish.geocode! }
    assert_equal BigDecimal("57.7"), parish.reload.latitude
  end

  test "clearing a hand-placed pin hands it back to the geocoder" do
    parish = Parish.create!(PARISH.merge(latitude: "57.7", longitude: "-152.5"))
    with_fake_geocoder(address: nominatim_match("57.791234", "-152.401234", 30)) do
      assert_enqueued_with(job: GeocodeParishJob, args: [ parish, { force: true } ]) do
        parish.update!(latitude: nil, longitude: nil)
      end
      assert_not parish.location_manual?
      perform_enqueued_jobs
    end
    assert_equal BigDecimal("57.791234"), parish.reload.latitude
  end

  test "unticking the manual box hands the pin back to the geocoder" do
    parish = Parish.create!(PARISH.merge(latitude: "57.7", longitude: "-152.5"))
    with_fake_geocoder(address: nominatim_match("57.791234", "-152.401234", 30)) do
      parish.update!(location_manual: false)
      perform_enqueued_jobs
    end
    assert_equal BigDecimal("57.791234"), parish.reload.latitude
  end

  test "coordinates must be in range and come in pairs" do
    parish = Parish.new(PARISH.merge(latitude: 91, longitude: 0))
    assert_not parish.valid?
    parish = Parish.new(PARISH.merge(city_latitude: 10))
    assert_not parish.valid?
    assert_includes parish.errors[:base], "Enter both latitude and longitude for the city, or neither"
  end
end
