# Registering, renaming and removing the signed-in user's passkeys.
class Account::PasskeysController < ApplicationController
  include PasskeyCeremony

  allow_incomplete_account_setup only: %i[options create]
  rate_limit to: 20, within: 3.minutes, only: %i[options create], with: -> { head :too_many_requests }
  before_action :set_passkey, only: %i[update destroy]

  # Creation options for navigator.credentials.create(). Requires a
  # discoverable (resident) credential so usernameless sign-in works.
  def options
    user = Current.user
    options = WebAuthn::Credential.options_for_create(
      user: { id: user.webauthn_id, name: user.email_address, display_name: user.display_name },
      exclude: user.passkey_credentials.pluck(:external_id),
      authenticator_selection: { resident_key: "required", require_resident_key: true, user_verification: "required" }
    )
    session[:webauthn_registration_challenge] = options.challenge
    render json: options
  end

  def create
    challenge = session.delete(:webauthn_registration_challenge)
    return render_failure if challenge.blank?

    credential = WebAuthn::Credential.from_create(credential_params)
    credential.verify(challenge, user_verification: true)
    PasskeyCredential.register!(user: Current.user, webauthn_credential: credential, nickname: params[:nickname])

    flash[:notice] = "Passkey added."
    render json: { redirect_to: account_security_url }
  rescue *PASSKEY_INPUT_ERRORS, ActiveRecord::RecordInvalid
    render_failure
  end

  def update
    if @passkey.update(nickname: params.expect(passkey_credential: [ :nickname ])[:nickname])
      redirect_to account_security_path, notice: "Passkey renamed."
    else
      redirect_to account_security_path, alert: "A passkey needs a name of up to 60 characters."
    end
  end

  def destroy
    if Current.user.can_remove_passkey?
      @passkey.destroy
      redirect_to account_security_path, notice: "Passkey removed."
    else
      redirect_to account_security_path, alert: "Your account requires a passkey, so you can't remove the last one."
    end
  end

  private
    def set_passkey
      @passkey = Current.user.passkey_credentials.find(params[:id])
    end

    def render_failure
      render json: { error: "That passkey couldn't be registered. Please try again." }, status: :unprocessable_content
    end
end
