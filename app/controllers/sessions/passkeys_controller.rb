# Passkey (WebAuthn) sign-in. Works usernameless, with discoverable
# credentials, or after the user typed their email address.
class Sessions::PasskeysController < ApplicationController
  include PasskeyCeremony

  allow_unauthenticated_access
  rate_limit to: 20, within: 3.minutes, only: %i[options create], with: -> { head :too_many_requests }

  # Request options for navigator.credentials.get(). When an email is given,
  # the options list that account's passkeys. An unknown email (or one with
  # no passkeys) gets a stable decoy credential id instead, so the response
  # does not reveal whether the account exists.
  def options
    options = WebAuthn::Credential.options_for_get(
      allow: allowed_credential_ids(params[:email_address].to_s.strip.downcase),
      user_verification: "required"
    )
    session[:webauthn_authentication_challenge] = options.challenge
    render json: options
  end

  def create
    challenge = session.delete(:webauthn_authentication_challenge)
    credential = WebAuthn::Credential.from_get(credential_params)
    stored = PasskeyCredential.includes(:user).find_by(external_id: credential.id)

    if challenge.blank? || stored.nil? || stored.user.disabled? || !user_handle_matches?(credential, stored)
      return render_failure
    end

    credential.verify(challenge, public_key: stored.public_key, sign_count: stored.sign_count, user_verification: true)
    stored.record_use!(sign_count: credential.sign_count)

    start_new_session_for stored.user
    render json: { redirect_to: after_authentication_url }
  rescue *PASSKEY_INPUT_ERRORS
    render_failure
  end

  private
    def allowed_credential_ids(email_address)
      return [] if email_address.blank?

      ids = User.active.find_by(email_address:)&.passkey_credentials&.pluck(:external_id)
      ids.presence || [ decoy_credential_id(email_address) ]
    end

    def decoy_credential_id(email_address)
      digest = OpenSSL::HMAC.digest("SHA256", Rails.application.secret_key_base, "passkey-decoy:#{email_address}")
      WebAuthn.configuration.encoder.encode(digest.first(16))
    end

    # A discoverable credential returns the user handle; it must belong to
    # the same account as the credential id.
    def user_handle_matches?(credential, stored)
      credential.user_handle.nil? || ActiveSupport::SecurityUtils.secure_compare(credential.user_handle, stored.user.webauthn_id)
    end

    def render_failure
      render json: { error: Authentication::GENERIC_FAILURE }, status: :unprocessable_content
    end
end
