require "test_helper"

# TIME_ZONE decides how people's form times are read (a priest in Florida
# typing 09:00 means 09:00 Eastern) and which day "today" is.
class TimeZoneTest < ActionDispatch::IntegrationTest
  # The app reads TIME_ZONE once, at boot; this swaps the zone it booted
  # with for the duration of the block.
  # Time.zone is the thread's own zone, falling back to Time.zone_default.
  # Clear the thread's zone for the block and put both back afterwards;
  # Time.use_zone here would capture the swapped default as the zone to
  # restore and leak it into later tests on this worker.
  def with_app_time_zone(name)
    previous_default = Time.zone_default
    previous_zone = ActiveSupport::IsolatedExecutionState[:time_zone]
    Time.zone_default = ActiveSupport::TimeZone[name]
    ActiveSupport::IsolatedExecutionState[:time_zone] = nil
    yield
  ensure
    Time.zone_default = previous_default
    ActiveSupport::IsolatedExecutionState[:time_zone] = previous_zone
  end

  def with_time_zone_env(value, &block)
    with_env("TIME_ZONE" => value) { with_app_time_zone(IconTracker.time_zone_from_env, &block) }
  end

  test "the default zone is UTC" do
    assert_equal "UTC", IconTracker.time_zone_from_env(nil)
    assert_equal "UTC", IconTracker.time_zone_from_env("  ")
    with_env("TIME_ZONE" => nil) { assert_equal "UTC", IconTracker.time_zone_from_env }
    assert_equal IconTracker.time_zone_from_env, Rails.application.config.time_zone
  end

  test "Rails and IANA zone names are accepted" do
    with_env("TIME_ZONE" => "Eastern Time (US & Canada)") do
      assert_equal "Eastern Time (US & Canada)", IconTracker.time_zone_from_env
    end
    with_env("TIME_ZONE" => " America/Chicago ") do
      assert_equal "America/Chicago", IconTracker.time_zone_from_env
    end
  end

  test "an unknown zone stops the app with a clear error" do
    with_env("TIME_ZONE" => "Eastern") do
      error = assert_raises(ArgumentError) { IconTracker.time_zone_from_env }
      assert_match(/TIME_ZONE="Eastern" is not a known time zone/, error.message)
    end
    assert_raises(ArgumentError) { IconTracker.time_zone_from_env("Mars/Olympus") }
  end

  test "a submitted publish time is read in the site's zone" do
    visit = visits(:upcoming)
    sign_in_as users(:priest)

    with_time_zone_env("America/New_York") do
      patch manage_visit_path(visit), params: { visit: { details_public_at: "2027-01-05T09:00" } }
      assert_equal Time.utc(2027, 1, 5, 14, 0), visit.reload.details_public_at

      patch manage_visit_path(visit), params: { visit: { details_public_at: "2027-07-05T09:00" } }
      assert_equal Time.utc(2027, 7, 5, 13, 0), visit.reload.details_public_at
    end
  end

  test "the form names the zone and the visit list shows it" do
    visit = visits(:upcoming)
    visit.update_columns(details_public_at: Time.utc(2099, 1, 5, 14, 0))
    sign_in_as users(:priest)

    with_time_zone_env("America/New_York") do
      get edit_manage_visit_path(visit)
      assert_select "#visit_details_public_at_hint", /Times are in Eastern Time \(US & Canada\)\./
      assert_select "input[name='visit[details_public_at]'][value=?]", "2099-01-05T09:00:00"

      get manage_visits_path
      assert_select "time", text: "2099-01-05 09:00 EST"
    end
  end

  test "the form names the zone in Russian" do
    sign_in_as users(:priest)

    with_time_zone_env("America/New_York") do
      get edit_manage_visit_path(visits(:upcoming), locale: "ru")
      assert_select "#visit_details_public_at_hint", /Часовой пояс: восточное время \(США и Канада\)\./
    end
    with_time_zone_env("Moscow") do
      get edit_manage_visit_path(visits(:upcoming), locale: "ru")
      assert_select "#visit_details_public_at_hint", /Часовой пояс: московское время\./
    end
  end

  test "the UTC default is named plainly" do
    sign_in_as users(:priest)
    get edit_manage_visit_path(visits(:upcoming))
    assert_select "#visit_details_public_at_hint", /Times are in UTC\./
  end

  test "today and details_public follow the site's zone" do
    visit = visits(:upcoming)
    visit.update_columns(starts_on: Date.new(2027, 1, 3), ends_on: Date.new(2027, 1, 5),
      details_public_at: Time.utc(2027, 1, 6, 2, 0))

    # 03:00 UTC on January 6 is still 22:00 on January 5 in New York.
    travel_to Time.utc(2027, 1, 6, 3, 0) do
      with_app_time_zone("America/New_York") do
        assert_includes Visit.upcoming, visit
        assert_equal "current", VisitSerializer.new(visit).map_json[:timing]
        assert VisitSerializer.new(visit).map_json[:details_public]
      end
      with_app_time_zone("UTC") do
        assert_not_includes Visit.upcoming, visit
        assert_equal "past", VisitSerializer.new(visit).map_json[:timing]
      end
    end
  end

  test "JSON keeps publishing times in UTC whatever the zone" do
    hidden = visits(:details_hidden)
    with_app_time_zone("America/New_York") do
      get icon_path(icons(:pokrov), format: :json)
      json = response.parsed_body["upcoming_visits"].find { |v| v["id"] == hidden.id }
      assert_equal hidden.details_public_at.utc.iso8601, json["details_public_at"]
      assert json["details_public_at"].end_with?("Z")
    end
  end
end
