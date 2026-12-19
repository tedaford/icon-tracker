require "test_helper"

class Manage::VisitsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @upcoming = visits(:upcoming)          # pokrov at st_nicholas (priest)
    @past = visits(:past)                  # pokrov at holy_trinity (other_priest)
    @hidden = visits(:details_hidden)      # pokrov at holy_trinity (other_priest)
    @pokrov = icons(:pokrov)
    @iveron = icons(:iveron)
    @st_nicholas = parishes(:st_nicholas)
    @holy_trinity = parishes(:holy_trinity)
  end

  def new_visit_params(icon: @pokrov, parish: @st_nicholas)
    { visit: { icon_id: icon.id, parish_id: parish.id,
               starts_on: 90.days.from_now.to_date, ends_on: 92.days.from_now.to_date,
               status: "tentative", schedule: "Vigil at 6pm" } }
  end

  test "requires sign-in" do
    get manage_visits_path
    assert_redirected_to new_session_path

    patch manage_visit_path(@upcoming), params: { visit: { schedule: "x" } }
    assert_redirected_to new_session_path
  end

  # --- index ---

  test "priest's index lists only visits at their parish" do
    sign_in_as users(:priest)
    get manage_visits_path

    assert_response :success
    assert_select "a[href=?]", edit_manage_visit_path(@upcoming)
    assert_select "a[href=?]", edit_manage_visit_path(@past), count: 0
    assert_select "a[href=?]", edit_manage_visit_path(@hidden), count: 0
    assert_select "a", text: "New visit", count: 0
  end

  test "other priest's index lists upcoming and past visits at their parish" do
    sign_in_as users(:other_priest)
    get manage_visits_path

    assert_response :success
    assert_select "#upcoming-visits ~ .table-wrap a[href=?]", edit_manage_visit_path(@hidden)
    assert_select "#past-visits ~ .table-wrap a[href=?]", edit_manage_visit_path(@past)
    assert_select "a[href=?]", edit_manage_visit_path(@upcoming), count: 0
    assert_select ".badge--tentative"
  end

  test "guardian's index lists every visit of stewarded icons" do
    sign_in_as users(:guardian)
    get manage_visits_path

    assert_response :success
    [ @upcoming, @past, @hidden ].each do |visit|
      assert_select "a[href=?]", edit_manage_visit_path(visit)
    end
    assert_select "a", text: "New visit"
  end

  # --- priests: edit at own parish only ---

  test "priest edits a visit at their parish" do
    sign_in_as users(:priest)

    get edit_manage_visit_path(@upcoming)
    assert_response :success
    assert_select "select[name='visit[icon_id]']", count: 0
    assert_select "select[name='visit[parish_id]']", count: 0
    assert_select "dd", text: @pokrov.name
    assert_select "input[type=datetime-local][name='visit[details_public_at]']"
    assert_select ".hint", text: /Until this time the public sees only the dates and city\/region\. Leave it blank to keep the details hidden\./
    assert_select "button", text: "Delete visit", count: 0

    patch manage_visit_path(@upcoming), params: { visit: { schedule: "Sunday 10am Liturgy", status: "tentative" } }
    assert_redirected_to edit_manage_visit_path(@upcoming)
    @upcoming.reload
    assert_equal "Sunday 10am Liturgy", @upcoming.schedule
    assert_equal "tentative", @upcoming.status
  end

  test "priest cannot change a visit's icon or parish" do
    sign_in_as users(:priest)

    patch manage_visit_path(@upcoming), params: { visit: { icon_id: @iveron.id, parish_id: @holy_trinity.id, notes: "Moved?" } }
    assert_redirected_to edit_manage_visit_path(@upcoming)
    @upcoming.reload
    assert_equal @pokrov, @upcoming.icon
    assert_equal @st_nicholas, @upcoming.parish
    assert_equal "Moved?", @upcoming.notes
  end

  test "priest gets 404 on visits at another parish" do
    sign_in_as users(:priest)

    get edit_manage_visit_path(@past)
    assert_response :not_found
    patch manage_visit_path(@past), params: { visit: { schedule: "Hijacked" } }
    assert_response :not_found
    assert_nil @past.reload.schedule
  end

  test "other priest has the reverse access" do
    sign_in_as users(:other_priest)

    get edit_manage_visit_path(@past)
    assert_response :success
    get edit_manage_visit_path(@upcoming)
    assert_response :not_found
    patch manage_visit_path(@upcoming), params: { visit: { schedule: "Hijacked" } }
    assert_response :not_found
    assert_not_equal "Hijacked", @upcoming.reload.schedule
  end

  test "priest cannot create or delete visits" do
    sign_in_as users(:priest)

    get new_manage_visit_path
    assert_response :not_found
    assert_no_difference -> { Visit.count } do
      post manage_visits_path, params: new_visit_params
    end
    assert_response :not_found

    assert_no_difference -> { Visit.count } do
      delete manage_visit_path(@upcoming)
    end
    assert_response :not_found
  end

  # --- guardians ---

  test "guardian creates a visit for a stewarded icon" do
    sign_in_as users(:guardian)

    get new_manage_visit_path(icon_id: @pokrov.id)
    assert_response :success
    assert_select "select[name='visit[icon_id]'] option[selected][value=?]", @pokrov.id.to_s
    assert_select "select[name='visit[icon_id]'] option", text: @iveron.name, count: 0

    assert_difference -> { Visit.count } do
      post manage_visits_path, params: new_visit_params
    end
    assert_redirected_to manage_visits_path
    assert_equal "Vigil at 6pm", Visit.order(:id).last.schedule
  end

  test "guardian cannot create a visit for an icon they do not steward" do
    sign_in_as users(:guardian)

    assert_no_difference -> { Visit.count } do
      post manage_visits_path, params: new_visit_params(icon: @iveron)
    end
    assert_response :not_found
  end

  test "guardian cannot move a visit to an icon they do not steward" do
    sign_in_as users(:guardian)

    patch manage_visit_path(@upcoming), params: { visit: { icon_id: @iveron.id } }
    assert_response :not_found
    assert_equal @pokrov, @upcoming.reload.icon
  end

  test "guardian may move a visit to another parish and delete visits" do
    sign_in_as users(:guardian)

    get edit_manage_visit_path(@upcoming)
    assert_select "select[name='visit[parish_id]']"
    assert_select "button", text: "Delete visit"

    patch manage_visit_path(@upcoming), params: { visit: { parish_id: @holy_trinity.id } }
    assert_redirected_to edit_manage_visit_path(@upcoming)
    assert_equal @holy_trinity, @upcoming.reload.parish

    assert_difference -> { Visit.count }, -1 do
      delete manage_visit_path(@hidden)
    end
    assert_redirected_to manage_visits_path
  end

  test "invalid visit re-renders the form with errors" do
    sign_in_as users(:guardian)

    params = new_visit_params
    params[:visit][:ends_on] = 80.days.from_now.to_date
    post manage_visits_path, params: params
    assert_response :unprocessable_entity
    assert_select ".errors li", text: /Ends on must be on or after the start date/

    params[:visit][:icon_id] = ""
    post manage_visits_path, params: params
    assert_response :unprocessable_entity
    assert_select ".errors li", text: /Icon must exist/

    patch manage_visit_path(@upcoming), params: { visit: { starts_on: "" } }
    assert_response :unprocessable_entity
    assert_select ".errors li", text: /Starts on can't be blank/
  end

  # --- admin ---

  test "admin creates visits for any icon and edits and deletes any visit" do
    sign_in_as users(:admin)

    assert_difference -> { Visit.count } do
      post manage_visits_path, params: new_visit_params(icon: @iveron, parish: @holy_trinity)
    end
    visit = Visit.order(:id).last
    assert_equal @iveron, visit.icon

    patch manage_visit_path(@past), params: { visit: { icon_id: @iveron.id, status: "cancelled" } }
    assert_redirected_to edit_manage_visit_path(@past)
    assert_equal @iveron, @past.reload.icon
    assert @past.cancelled?

    assert_difference -> { Visit.count }, -1 do
      delete manage_visit_path(visit)
    end
  end

  # --- version history ---

  test "edit page shows version history with dates and times after an update" do
    sign_in_as users(:priest)

    publish_at = Time.zone.parse("2027-01-05 18:30")
    patch manage_visit_path(@upcoming), params: { visit: { schedule: "New schedule", details_public_at: publish_at.strftime("%Y-%m-%dT%H:%M") } }
    assert_equal publish_at, @upcoming.reload.details_public_at

    sign_out
    sign_in_as users(:guardian)
    old_ends_on = @upcoming.ends_on
    patch manage_visit_path(@upcoming), params: { visit: { ends_on: old_ends_on + 1 } }

    get edit_manage_visit_path(@upcoming)
    assert_response :success
    assert_select ".versions tbody tr", 2
    assert_select ".versions td", text: "Fr. John"
    assert_select ".versions td", text: "Reader Nectarios"
    assert_select ".versions li", text: /Service schedule.*New schedule/m
    assert_select ".versions li", text: /Publish details at.*2027-01-05 18:30/m
    assert_select ".versions li", text: /Ends on.*#{old_ends_on.iso8601}.*#{(old_ends_on + 1).iso8601}/m
    assert_select ".versions li", text: /Updated at/, count: 0
    assert_select ".versions li span[title=updated_at]", count: 0
  end

  test "a new visit keeps its details hidden unless a time is set" do
    sign_in_as users(:guardian)
    post manage_visits_path, params: new_visit_params
    visit = Visit.order(:created_at).last
    assert_nil visit.details_public_at
    assert_not visit.details_public?

    get manage_visits_path
    assert_select "td", text: /Hidden\s+\(no publish time set\)/
  end

  test "publish the details now from the form" do
    sign_in_as users(:other_priest)
    get edit_manage_visit_path(@hidden)
    assert_select "input[type=checkbox][name='visit[publish_details_now]']"

    freeze_time do
      patch manage_visit_path(@hidden), params: { visit: { publish_details_now: "1" } }
      assert_equal Time.current, @hidden.reload.details_public_at
    end

    get edit_manage_visit_path(@hidden)
    assert_select "input[type=checkbox][name='visit[publish_details_now]']", count: 0
  end
end
