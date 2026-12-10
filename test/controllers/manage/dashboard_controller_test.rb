require "test_helper"

class Manage::DashboardControllerTest < ActionDispatch::IntegrationTest
  test "requires sign-in" do
    get manage_root_path
    assert_redirected_to new_session_path
  end

  test "priest sees their parish, their parish's visits and pending count" do
    sign_in_as users(:priest)
    get manage_root_path

    assert_response :success
    assert_select "nav.manage-nav a[aria-current=page]", text: "Dashboard"
    assert_select "nav.manage-nav a", text: "Parishes", count: 0
    assert_select "nav.manage-nav a", text: "Icons", count: 0
    assert_select "#dashboard-parishes ~ ul li", text: /St\. Nicholas/
    assert_select "td", text: visits(:upcoming).date_range_label
    assert_select "td", text: visits(:details_hidden).date_range_label, count: 0
    assert_select ".badge--confirmed"
    assert_select "a[href=?]", manage_testimonies_path(status: "pending")
    assert_select ".stat strong", text: "1"
  end

  test "other priest does not see visits of other parishes" do
    sign_in_as users(:other_priest)
    get manage_root_path

    assert_response :success
    assert_select "td", text: visits(:upcoming).date_range_label, count: 0
    assert_select "td", text: visits(:details_hidden).date_range_label
  end

  test "guardian sees stewarded icons and parish links" do
    sign_in_as users(:guardian)
    get manage_root_path

    assert_response :success
    assert_select "nav.manage-nav a", text: "Parishes"
    assert_select "#dashboard-icons ~ ul a", text: icons(:pokrov).name
    assert_select "#dashboard-icons ~ ul a", text: icons(:iveron).name, count: 0
    assert_select "a[href=?]", manage_parishes_path
  end

  test "admin sees all icons" do
    sign_in_as users(:admin)
    get manage_root_path

    assert_response :success
    assert_select "#dashboard-icons ~ ul a", text: icons(:iveron).name
    assert_select ".badge--draft"
  end
end
