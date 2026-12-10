require "test_helper"

class AdminUsersTest < ActionDispatch::IntegrationTest
  setup do
    @admin = users(:admin)
    @priest = users(:priest)
  end

  test "only admins can reach /admin/users" do
    get admin_users_path
    assert_redirected_to new_session_path

    %i[guardian priest].each do |name|
      sign_in_as(users(name))
      get admin_users_path
      assert_response :forbidden, "#{name} must not see the user list"
      get admin_user_path(@priest)
      assert_response :forbidden
      patch admin_user_path(@priest), params: { user: { role: "admin" } }
      assert_response :forbidden
      post admin_user_auth_exception_path(users(:guardian)), params: { user: { auth_exception_reason: "x" } }
      assert_response :forbidden
      post admin_user_disablement_path(@priest)
      assert_response :forbidden
      sign_out
    end
    assert @priest.reload.priest?
    assert_not @priest.disabled?
  end

  test "admins see the user list and a user's history" do
    sign_in_as(@admin)
    @priest.update!(title: "Archpriest")

    get admin_users_path
    assert_response :success
    assert_select "td", @priest.email_address

    get admin_user_path(@priest)
    assert_response :success
    assert_select "h2", "Changes to this account"
    assert_select "li", /Title: "Fr." → "Archpriest"/
  end

  test "granting an exception lets a privileged user use password + TOTP" do
    sign_in_as(@admin)
    guardian = users(:guardian)
    guardian.revoke_auth_exception!
    secret = enroll_totp(guardian)

    sign_out
    sign_in_with_password(guardian, code: current_totp(secret))
    assert_equal 0, guardian.sessions.count, "blocked without the exception"

    sign_in_as(@admin)
    post admin_user_auth_exception_path(guardian), params: { user: { auth_exception_reason: "Bishop travels without a phone" } }
    assert_redirected_to admin_user_path(guardian)
    guardian.reload
    assert guardian.auth_exception?
    assert_equal @admin, guardian.auth_exception_granted_by
    assert_equal "Bishop travels without a phone", guardian.auth_exception_reason
    sign_out

    sign_in_with_password(guardian, code: current_totp(secret))
    assert_redirected_to root_url
    assert_equal 1, guardian.sessions.count
  end

  test "an exception needs a reason" do
    sign_in_as(@admin)
    guardian = users(:guardian)
    guardian.revoke_auth_exception!

    post admin_user_auth_exception_path(guardian), params: { user: { auth_exception_reason: "" } }
    assert_redirected_to admin_user_path(guardian)
    assert_not guardian.reload.auth_exception?
  end

  test "revoking an exception blocks the password path" do
    guardian = users(:guardian)
    secret = enroll_totp(guardian)
    sign_in_as(@admin)

    delete admin_user_auth_exception_path(guardian)
    assert_redirected_to admin_user_path(guardian)
    assert_not guardian.reload.auth_exception?
    sign_out

    sign_in_with_password(guardian, code: current_totp(secret))
    assert_equal 0, guardian.sessions.count
  end

  test "the exception change is in the audit trail with the admin as author" do
    guardian = users(:guardian)
    sign_in_as(@admin)

    assert_difference -> { guardian.versions.count } do
      delete admin_user_auth_exception_path(guardian)
    end
    assert_equal @admin.id.to_s, guardian.versions.last.whodunnit
  end

  test "disabling a user ends their sessions and blocks sign-in; enabling restores it" do
    secret = enroll_totp(@priest)
    @priest.sessions.create!
    sign_in_as(@admin)

    post admin_user_disablement_path(@priest)
    assert_redirected_to admin_user_path(@priest)
    assert @priest.reload.disabled?
    assert_equal 0, @priest.sessions.count
    sign_out

    sign_in_with_password(@priest, code: current_totp(secret))
    assert_equal 0, @priest.sessions.count

    sign_in_as(@admin)
    delete admin_user_disablement_path(@priest)
    assert_not @priest.reload.disabled?
    sign_out

    sign_in_with_password(@priest, code: current_totp(secret))
    assert_equal 1, @priest.sessions.count
  end

  test "admins can change roles" do
    sign_in_as(@admin)

    patch admin_user_path(@priest), params: { user: { role: "guardian" } }
    assert_redirected_to admin_user_path(@priest)
    assert @priest.reload.guardian?

    patch admin_user_path(@priest), params: { user: { role: "pope" } }
    assert @priest.reload.guardian?
  end

  test "a promoted user without a passkey must set one up" do
    enroll_totp(@priest)
    @priest.update!(role: "guardian")
    sign_in_as(@priest, setup_complete: false)

    get account_security_path
    assert_redirected_to account_setup_path
  end

  test "admins cannot demote or disable themselves" do
    sign_in_as(@admin)

    patch admin_user_path(@admin), params: { user: { role: "priest" } }
    assert @admin.reload.admin?
    post admin_user_disablement_path(@admin)
    assert_not @admin.reload.disabled?
    post admin_user_auth_exception_path(@admin), params: { user: { auth_exception_reason: "I would like a password" } }
    assert_not @admin.reload.auth_exception?
  end
end
