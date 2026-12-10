# Sign-in page and the first step of the password + TOTP fallback.
# Passkey sign-in lives in Sessions::PasskeysController and the TOTP step in
# Sessions::TotpsController.
class SessionsController < ApplicationController
  # How long the password step stays valid while the user finds their code.
  PENDING_TOTP_TTL = 5.minutes

  allow_unauthenticated_access only: %i[ new create ]
  allow_incomplete_account_setup only: :destroy
  rate_limit to: 10, within: 3.minutes, only: :create, with: -> { redirect_to new_session_path, alert: "Too many attempts. Try again in a few minutes." }

  def new
    redirect_to root_path if authenticated? && !Current.user.account_setup_required?
  end

  def create
    user = User.authenticate_with_password(email_address: params[:email_address], password: params[:password])

    # Admins and guardians without an exception may never use a password,
    # even if a digest exists. The message stays generic either way.
    if user&.password_login_allowed?
      reset_session_keeping_return_to
      session[:pending_totp_user_id] = user.id
      session[:pending_totp_expires_at] = PENDING_TOTP_TTL.from_now.to_i
      redirect_to new_session_totp_path
    else
      redirect_to new_session_path, alert: Authentication::GENERIC_FAILURE
    end
  end

  def destroy
    terminate_session
    redirect_to new_session_path, status: :see_other, notice: "You have been signed out."
  end
end
