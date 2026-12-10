require "test_helper"

class Manage::TestimoniesControllerTest < ActionDispatch::IntegrationTest
  setup do
    @pending = testimonies(:pending)    # visit upcoming at st_nicholas (priest)
    @approved = testimonies(:approved)  # visit past at holy_trinity (other_priest)
  end

  test "requires sign-in" do
    get manage_testimonies_path
    assert_redirected_to new_session_path

    patch approve_manage_testimony_path(@pending)
    assert_redirected_to new_session_path
    assert @pending.reload.pending?
  end

  test "queue lists moderatable testimonies with private contact, pending first" do
    sign_in_as users(:guardian)
    get manage_testimonies_path

    assert_response :success
    assert_select "nav.manage-nav a[aria-current=page]", text: "Testimonies"
    assert_select ".moderation-list > li", 2
    assert_select ".moderation-list > li:first-child .badge--pending"
    assert_select ".moderation-list > li:last-child .badge--approved"
    assert_select "dd", text: "private@example.org"
    assert_select "p", text: "A placeholder pending testimony."
    assert_select "button", text: "Approve"
    assert_select "button", text: "Reject"
  end

  test "queue can be filtered by status" do
    sign_in_as users(:guardian)
    get manage_testimonies_path(status: "pending")

    assert_response :success
    assert_select ".moderation-list > li", 1
    assert_select ".badge--approved", count: 0
    assert_select ".manage-filter a[aria-current=page]", text: /Pending/

    get manage_testimonies_path(status: "bogus")
    assert_response :success
    assert_select ".moderation-list > li", 2
  end

  test "testimony body is rendered as plain text" do
    @pending.update_columns(body: "<script>alert(1)</script>\n\nSecond <b>paragraph</b>")
    sign_in_as users(:priest)
    get manage_testimonies_path

    assert_response :success
    assert_no_match "<script>alert(1)</script>", response.body
    assert_no_match "<b>paragraph</b>", response.body
    assert_select ".moderation-item__body p", 2
  end

  test "priest sees only testimonies from their parish's visits" do
    sign_in_as users(:priest)
    get manage_testimonies_path

    assert_response :success
    assert_select ".moderation-list > li", 1
    assert_select "dd", text: "private@example.org"
    assert_select ".badge--approved", count: 0
  end

  test "priest approves a testimony from their parish" do
    sign_in_as users(:priest)

    patch approve_manage_testimony_path(@pending)
    assert_redirected_to manage_testimonies_path
    assert_equal "Testimony approved.", flash[:notice]

    @pending.reload
    assert @pending.approved?
    assert_equal users(:priest), @pending.reviewed_by
    assert_in_delta Time.current, @pending.reviewed_at, 5.seconds
  end

  test "reject sets status and reviewer and redirects back" do
    sign_in_as users(:guardian)

    patch reject_manage_testimony_path(@pending), headers: { "Referer" => manage_testimonies_url(status: "pending") }
    assert_redirected_to manage_testimonies_url(status: "pending")

    @pending.reload
    assert @pending.rejected?
    assert_equal users(:guardian), @pending.reviewed_by
    assert_not_nil @pending.reviewed_at
  end

  test "priest gets 404 moderating a testimony from another parish" do
    sign_in_as users(:priest)

    patch reject_manage_testimony_path(@approved)
    assert_response :not_found
    patch approve_manage_testimony_path(@approved)
    assert_response :not_found
    assert @approved.reload.approved?
    assert_equal users(:other_priest), @approved.reviewed_by
  end

  test "other priest has the reverse access" do
    sign_in_as users(:other_priest)

    get manage_testimonies_path
    assert_select "dd", text: "private@example.org", count: 0

    patch approve_manage_testimony_path(@pending)
    assert_response :not_found
    assert @pending.reload.pending?

    patch reject_manage_testimony_path(@approved)
    assert_redirected_to manage_testimonies_path
    assert @approved.reload.rejected?
    assert_equal users(:other_priest), @approved.reviewed_by
  end

  test "guardian gets 404 for testimonies about icons they do not steward" do
    other = Testimony.create!(icon: icons(:iveron), body: "About Iveron", contact: "secret@example.org",
                              consent_to_publish: true)
    sign_in_as users(:guardian)

    get manage_testimonies_path
    assert_select "dd", text: "secret@example.org", count: 0

    patch approve_manage_testimony_path(other)
    assert_response :not_found
    assert other.reload.pending?
  end

  test "admin moderates any testimony" do
    other = Testimony.create!(icon: icons(:iveron), body: "About Iveron", consent_to_publish: true)
    sign_in_as users(:admin)

    get manage_testimonies_path
    assert_select ".moderation-list > li", 3

    patch approve_manage_testimony_path(other)
    assert_redirected_to manage_testimonies_path
    assert other.reload.approved?
    assert_equal users(:admin), other.reviewed_by
  end
end
