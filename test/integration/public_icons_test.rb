require "test_helper"

# The visit privacy rule is security-critical: before a visit's details are
# public, the HTML page, the embed and the JSON may show only the dates,
# status and city/region/country of the host parish.
class PublicIconsTest < ActionDispatch::IntegrationTest
  SECRETS = [ "Holy Trinity Cathedral", "2 Cathedral Avenue", "SECRET-SCHEDULE", "SECRET-NOTES" ].freeze

  setup do
    @icon = icons(:pokrov)
    @hidden = visits(:details_hidden)
    @hidden.update_columns(schedule: "SECRET-SCHEDULE", notes: "SECRET-NOTES")
    # The past visit is also at Holy Trinity; move it so page-wide checks
    # are meaningful.
    visits(:past).update_columns(parish_id: parishes(:st_nicholas).id)
  end

  # ---- HTML ----

  test "the home page lists published icons only" do
    get root_path
    assert_response :success
    assert_select "h2 a", text: "Pokrov Icon of the Theotokos"
    assert_no_match "Iveron", response.body
  end

  test "an icon page shows its summary, visits and approved testimonies" do
    get icon_path(@icon)
    assert_response :success
    assert_select "h1", @icon.name
    assert_match "Placeholder summary for tests.", response.body
    assert_select "#visit_#{visits(:upcoming).id}", text: /St\. Nicholas Orthodox Church/
    assert_select "#visit_#{visits(:upcoming).id}", text: /Divine Liturgy/
    assert_select "#visit_#{visits(:past).id}"
    assert_match testimonies(:approved).body, response.body
    assert_no_match testimonies(:pending).body, response.body
  end

  test "unpublished icons are not found by the public" do
    get icon_path(icons(:iveron))
    assert_response :not_found
  end

  test "unpublished icons are not shown to users who cannot manage them" do
    sign_in_as users(:priest)
    get icon_path(icons(:iveron))
    assert_response :not_found
  end

  test "admins may preview an unpublished icon" do
    sign_in_as users(:admin)
    get icon_path(icons(:iveron))
    assert_response :success
    assert_match "Draft preview", response.body
  end

  test "hidden visit details are not on the HTML page" do
    get icon_path(@icon)
    assert_response :success
    assert_select "#visit_#{@hidden.id}", text: /Riverton, NY, US/
    assert_select "#visit_#{@hidden.id}", text: /will be announced/
    SECRETS.each { |secret| assert_no_match secret, response.body }
  end

  test "details appear once details_public_at has passed" do
    travel_to @hidden.details_public_at + 1.minute do
      get icon_path(@icon)
      assert_select "#visit_#{@hidden.id}", text: /Holy Trinity Cathedral/
      assert_select "#visit_#{@hidden.id}", text: /SECRET-SCHEDULE/
    end
  end

  test "cancelled visits are hidden from the public" do
    visits(:upcoming).update!(status: "cancelled")
    get icon_path(@icon)
    assert_select "#visit_#{visits(:upcoming).id}", count: 0
    assert_no_match "Divine Liturgy", response.body
  end

  test "testimony contact details are never shown" do
    testimonies(:approved).update_columns(contact: "approved-secret@example.org")
    get icon_path(@icon)
    assert_no_match "approved-secret@example.org", response.body
    assert_no_match "private@example.org", response.body
  end

  test "testimony text is escaped" do
    testimonies(:approved).update_columns(body: "<script>alert(1)</script>\n\nSecond paragraph")
    get icon_path(@icon)
    assert_no_match "<script>alert(1)</script>", response.body
    assert_match "&lt;script&gt;alert(1)&lt;/script&gt;", response.body
  end

  test "the icon page offers embed snippets" do
    get icon_path(@icon)
    assert_select "textarea", text: /sandbox="allow-scripts allow-popups/
    assert_select "textarea", text: %r{/embed/icons/pokrov}
    assert_select "textarea", text: /integrity="sha384-[A-Za-z0-9+\/=]+"/
  end

  # ---- JSON ----

  test "icons.json lists published icons" do
    get icons_path(format: :json)
    assert_response :success
    slugs = response.parsed_body["icons"].map { |icon| icon["slug"] }
    assert_equal [ "pokrov" ], slugs
  end

  test "icon JSON applies the privacy rule" do
    get icon_path(@icon, format: :json)
    assert_response :success
    json = response.parsed_body

    hidden = json["upcoming_visits"].find { |v| v["id"] == @hidden.id }
    assert_equal({ "id" => @hidden.id, "starts_on" => @hidden.starts_on.iso8601, "ends_on" => @hidden.ends_on.iso8601,
                   "status" => "tentative", "location" => "Riverton, NY, US", "details_public" => false,
                   "details_public_at" => @hidden.details_public_at.iso8601 }, hidden)
    SECRETS.each { |secret| assert_no_match secret, response.body }

    shown = json["upcoming_visits"].find { |v| v["id"] == visits(:upcoming).id }
    assert_equal "St. Nicholas Orthodox Church", shown.dig("parish", "name")
    assert_match "Divine Liturgy", shown["schedule"]
  end

  test "icons.json applies the privacy rule too" do
    get icons_path(format: :json)
    SECRETS.each { |secret| assert_no_match secret, response.body }
    assert_match "Riverton, NY, US", response.body
  end

  test "icon JSON hides cancelled visits and private testimony data" do
    visits(:upcoming).update!(status: "cancelled")
    testimonies(:approved).update_columns(contact: "approved-secret@example.org")
    get icon_path(@icon, format: :json)
    json = response.parsed_body

    assert_not_includes json["upcoming_visits"].map { |v| v["id"] }, visits(:upcoming).id
    assert_equal [ testimonies(:approved).body ], json["testimonies"].map { |t| t["body"] }
    assert_no_match "approved-secret@example.org", response.body
    assert_no_match "private@example.org", response.body
    assert_no_match testimonies(:pending).body, response.body
  end

  test "unpublished icon JSON is not found, even for managers" do
    get icon_path(icons(:iveron), format: :json)
    assert_response :not_found

    sign_in_as users(:admin)
    get icon_path(icons(:iveron), format: :json)
    assert_response :not_found
  end
end
