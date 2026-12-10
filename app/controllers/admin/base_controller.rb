class Admin::BaseController < ApplicationController
  before_action :require_admin

  private
    def require_admin
      head :forbidden unless Current.user.admin?
    end

    def set_user
      @user = User.find(params[:user_id] || params[:id])
    end

    # Admins can't lock themselves out by demoting or disabling their own
    # account; another admin has to do it.
    def forbid_self_change
      if @user == Current.user
        redirect_to admin_user_path(@user), alert: "Ask another administrator to change your own account."
      end
    end
end
