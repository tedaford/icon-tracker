require "test_helper"

class AdminSettingsTest < ActionDispatch::IntegrationTest
  test "only admins can see or change settings" do
    get admin_settings_path
    assert_redirected_to new_session_path

    %i[guardian priest].each do |name|
      sign_in_as(users(name))
      get admin_settings_path
      assert_response :forbidden
      patch admin_settings_path, params: { site_setting: { geocoding_enabled: "0", geocoding_disabled_reason: "x" } }
      assert_response :forbidden
      sign_out
    end
    assert SiteSetting.current.geocoding_enabled?
  end

  test "an admin can turn geocoding off with a reason and back on" do
    sign_in_as(users(:admin))
    with_fake_geocoder do
      get admin_settings_path
      assert_response :success
      assert_select "#geocoding_state", "On"

      patch admin_settings_path, params: { site_setting: { geocoding_enabled: "false", geocoding_disabled_reason: "" } }
      assert_response :unprocessable_entity
      assert SiteSetting.current.geocoding_enabled?, "a reason is required"

      patch admin_settings_path, params: { site_setting: { geocoding_enabled: "false", geocoding_disabled_reason: "Bad results" } }
      assert_redirected_to admin_settings_path
      assert_not Geocoder.enabled?
      assert_equal users(:admin).id.to_s, SiteSetting.current.versions.last.whodunnit

      patch admin_settings_path, params: { site_setting: { geocoding_enabled: "true" } }
      assert Geocoder.enabled?
      assert_nil SiteSetting.current.geocoding_disabled_reason
    end
  end

  test "the page says when the server forces geocoding off" do
    sign_in_as(users(:admin))
    with_env("GEOCODING_DISABLED" => "1", "APP_HOST" => "icons.example.org") do
      get admin_settings_path
      assert_select "#geocoding_state", "Off"
      assert_match "GEOCODING_DISABLED", response.body
    end
  end
end
