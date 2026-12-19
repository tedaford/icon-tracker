require "test_helper"

class Manage::ParishesControllerTest < ActionDispatch::IntegrationTest
  setup do
    @parish = parishes(:st_nicholas)
    @valid = { name: "St. Herman", city: "Kodiak", region: "AK", country: "US",
               latitude: "57.79", longitude: "-152.40", website: "https://example.org" }
  end

  test "requires sign-in" do
    get manage_parishes_path
    assert_redirected_to new_session_path
  end

  test "priests get 404 on every parish action, including their own parish" do
    %i[priest other_priest].each do |name|
      sign_in_as users(name)

      get manage_parishes_path
      assert_response :not_found
      get new_manage_parish_path
      assert_response :not_found
      post manage_parishes_path, params: { parish: @valid }
      assert_response :not_found
      get edit_manage_parish_path(@parish)
      assert_response :not_found
      patch manage_parish_path(@parish), params: { parish: { name: "Changed" } }
      assert_response :not_found
      delete manage_parish_path(@parish)
      assert_response :not_found

      sign_out
    end

    assert_equal "St. Nicholas Orthodox Church", @parish.reload.name
    assert_not Parish.exists?(name: "St. Herman")
  end

  %i[guardian admin].each do |role|
    test "#{role} has full parish CRUD" do
      sign_in_as users(role)

      get manage_parishes_path
      assert_response :success
      assert_select "td", text: @parish.name
      assert_select "td", text: parishes(:holy_trinity).name

      get new_manage_parish_path
      assert_response :success

      assert_difference -> { Parish.count } do
        post manage_parishes_path, params: { parish: @valid }
      end
      assert_redirected_to manage_parishes_path
      created = Parish.find_by!(name: "St. Herman")
      assert_equal BigDecimal("57.79"), created.latitude

      get edit_manage_parish_path(@parish)
      assert_response :success
      patch manage_parish_path(@parish), params: { parish: { jurisdiction: "OCA" } }
      assert_redirected_to manage_parishes_path
      assert_equal "OCA", @parish.reload.jurisdiction

      assert_difference -> { Parish.count }, -1 do
        delete manage_parish_path(created)
      end
      assert_redirected_to manage_parishes_path
    end
  end

  test "invalid parish re-renders the form with errors" do
    sign_in_as users(:guardian)

    post manage_parishes_path, params: { parish: @valid.merge(city: "", website: "javascript:alert(1)") }
    assert_response :unprocessable_entity
    assert_select ".errors li", text: /City can't be blank/
    assert_select ".errors li", text: /Website must be an http\(s\) URL/
  end

  # ---- Map location ----

  test "creating a parish queues the lookup and shows it as pending" do
    sign_in_as users(:guardian)
    with_fake_geocoder do |http|
      assert_enqueued_with(job: GeocodeParishJob) do
        post manage_parishes_path, params: { parish: @valid.except(:latitude, :longitude) }
      end
      assert_empty http.requests, "the request does not wait for the geocoder"

      get manage_parishes_path
      created = Parish.find_by!(name: "St. Herman")
      assert_equal "pending", created.geocoding_status
      assert_select "##{ActionView::RecordIdentifier.dom_id(created, :map)} .badge", text: "Looking up"
    end
  end

  test "the list shows lookup failures and the form explains them" do
    @parish.update_columns(location_manual: false, city_location_manual: false, geocoding_status: "failed",
                           geocoding_message: "failed:timeout", geocoded_at: 1.hour.ago)
    sign_in_as users(:admin)

    get manage_parishes_path
    assert_select "##{ActionView::RecordIdentifier.dom_id(@parish, :map)}", text: /Lookup failed.*did not answer in time/m

    with_fake_geocoder do
      get edit_manage_parish_path(@parish)
      assert_select "#parish_geocoding_status", text: /Lookup failed.*The address lookup service did not answer in time\. Please try again later\./m
      assert_select "input[name='parish[geocode_again]'][type=checkbox]"
      assert_select "input[name='parish[city_latitude]']"
      assert_select "input[name='parish[location_manual]'][type=checkbox]"
    end
  end

  test "the form says when automatic lookup is off" do
    sign_in_as users(:admin)
    with_env("GEOCODER_USER_AGENT" => nil, "APP_HOST" => nil) do
      get edit_manage_parish_path(@parish)
      assert_match "Automatic lookup is off", response.body
      assert_select "input[name='parish[geocode_again]']", count: 0
    end
  end

  test "editors can place both points by hand and ask for a new lookup" do
    sign_in_as users(:guardian)
    with_fake_geocoder do
      patch manage_parish_path(@parish), params: { parish: {
        latitude: "30.1", longitude: "-85.7", city_latitude: "30.2", city_longitude: "-85.8"
      } }
      assert_redirected_to manage_parishes_path
      @parish.reload
      assert_equal [ BigDecimal("30.1"), BigDecimal("-85.7") ], [ @parish.latitude, @parish.longitude ]
      assert_equal [ BigDecimal("30.2"), BigDecimal("-85.8") ], [ @parish.city_latitude, @parish.city_longitude ]
      assert @parish.location_manual?
      assert @parish.city_location_manual?

      assert_enqueued_with(job: GeocodeParishJob, args: [ @parish, { force: true } ]) do
        patch manage_parish_path(@parish), params: { parish: { location_manual: "0", geocode_again: "1" } }
      end
    end
  end

  test "geocoding bookkeeping cannot be set from the form" do
    sign_in_as users(:admin)
    patch manage_parish_path(@parish), params: { parish: {
      geocoding_status: "found", geocoding_message: "forged", geocoded_query: "x", geocoded_at: "2020-01-01"
    } }
    @parish.reload
    assert_nil @parish.geocoding_status
    assert_nil @parish.geocoding_message
    assert_nil @parish.geocoded_query
  end

  test "deleting a parish with visits shows the restriction as an alert" do
    sign_in_as users(:admin)

    assert_no_difference -> { Parish.count } do
      delete manage_parish_path(@parish)
    end
    assert_redirected_to manage_parishes_path
    assert_match(/Cannot delete record because dependent visits exist/, flash[:alert])
  end
end
