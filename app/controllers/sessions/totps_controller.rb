# Second step of the password + TOTP fallback login.
class Sessions::TotpsController < ApplicationController
  allow_unauthenticated_access
  before_action :set_pending_user

  rate_limit to: 10, within: 3.minutes, only: :create, name: "ip",
    with: -> { redirect_to new_session_path, alert: Authentication.too_many_attempts }
  rate_limit to: 5, within: 5.minutes, only: :create, name: "user", by: -> { session[:pending_totp_user_id].to_s },
    with: -> { clear_pending_user && redirect_to(new_session_path, alert: Authentication.too_many_attempts) }

  def new
  end

  def create
    if @user.password_login_allowed? && @user.verify_otp!(params[:code])
      clear_pending_user
      start_new_session_for @user
      redirect_to after_authentication_url
    else
      redirect_to new_session_totp_path, alert: Authentication.generic_failure
    end
  end

  private
    def set_pending_user
      expires_at = session[:pending_totp_expires_at].to_i
      @user = User.active.find_by(id: session[:pending_totp_user_id]) if expires_at > Time.current.to_i

      unless @user
        clear_pending_user
        redirect_to new_session_path, alert: t("sessions.totps.expired")
      end
    end

    def clear_pending_user
      session.delete(:pending_totp_user_id)
      session.delete(:pending_totp_expires_at)
      true
    end
end
