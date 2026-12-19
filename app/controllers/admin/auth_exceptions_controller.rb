# The "if a bishop needs this, he needs this" switch: lets an admin or
# guardian sign in with password + TOTP instead of a mandatory passkey.
class Admin::AuthExceptionsController < Admin::BaseController
  before_action :set_user
  before_action :forbid_self_change

  def create
    if @user.grant_auth_exception!(reason: params.expect(user: [ :auth_exception_reason ])[:auth_exception_reason],
                                   granted_by: Current.user)
      redirect_to admin_user_path(@user), notice: t(".notice", name: @user.display_name)
    else
      redirect_to admin_user_path(@user), alert: t(".alert")
    end
  end

  # Without the exception a privileged user without a passkey is sent to
  # passkey setup on their next request and can no longer use a password.
  def destroy
    @user.revoke_auth_exception!
    redirect_to admin_user_path(@user), notice: t(".notice", name: @user.display_name), status: :see_other
  end
end
