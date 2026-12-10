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

  test "deleting a parish with visits shows the restriction as an alert" do
    sign_in_as users(:admin)

    assert_no_difference -> { Parish.count } do
      delete manage_parish_path(@parish)
    end
    assert_redirected_to manage_parishes_path
    assert_match(/Cannot delete record because dependent visits exist/, flash[:alert])
  end
end
