# Enrolling (or replacing) the password + TOTP fallback, for users allowed to
# use it: priests, and admins/guardians with an admin-granted exception.
class Account::PasswordsController < ApplicationController
  allow_incomplete_account_setup only: %i[new create]
  before_action :require_fallback_allowed, only: %i[new create]
  rate_limit to: 10, within: 3.minutes, only: :create, with: -> { redirect_to new_account_password_path, alert: "Too many attempts. Try again in a few minutes." }

  def new
    @user = Current.user
    session[:pending_otp_secret] ||= ROTP::Base32.random
    @otp_secret = session[:pending_otp_secret]
    @provisioning_uri = User.totp_for(@otp_secret).provisioning_uri(@user.email_address)
  end

  def create
    @user = Current.user
    secret = session[:pending_otp_secret]
    return redirect_to new_account_password_path, alert: "Please scan the code again." if secret.blank?

    if @user.password_login_allowed? && !@user.authenticate_password(params[:current_password].to_s)
      return redirect_to new_account_password_path, alert: "Your current password was not correct."
    end

    if @user.enroll_password_and_otp!(password: params[:password], password_confirmation: params[:password_confirmation],
                                      secret:, code: params[:code])
      session.delete(:pending_otp_secret)
      redirect_to account_security_path, notice: "Password and authenticator app are set up."
    else
      redirect_to new_account_password_path, alert: @user.errors.full_messages.to_sentence
    end
  end

  def destroy
    if Current.user.passkey_credentials.exists?
      Current.user.remove_password_and_otp!
      redirect_to account_security_path, notice: "Password sign-in removed. Use your passkey to sign in."
    else
      redirect_to account_security_path, alert: "Add a passkey before removing your password."
    end
  end

  private
    def require_fallback_allowed
      unless Current.user.fallback_login_allowed?
        redirect_to account_security_path, alert: "Your account must sign in with a passkey."
      end
    end
end
