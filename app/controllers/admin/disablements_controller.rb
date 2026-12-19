# Disabling an account blocks every sign-in method and ends its sessions.
class Admin::DisablementsController < Admin::BaseController
  before_action :set_user
  before_action :forbid_self_change

  def create
    @user.disable!
    redirect_to admin_user_path(@user), notice: t(".notice", name: @user.display_name)
  end

  def destroy
    @user.enable!
    redirect_to admin_user_path(@user), notice: t(".notice", name: @user.display_name), status: :see_other
  end
end
