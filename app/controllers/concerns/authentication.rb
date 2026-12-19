module Authentication
  extend ActiveSupport::Concern

  # Server-side sessions older than this are no longer accepted.
  SESSION_TTL = 30.days

  # Shown for every failed sign-in, so responses never reveal whether an
  # email address has an account. One message per language, whatever the
  # reason for the failure.
  def self.generic_failure = I18n.t("authentication.generic_failure")

  # Shown when a rate limit on a credential endpoint is hit.
  def self.too_many_attempts = I18n.t("authentication.too_many_attempts")

  included do
    before_action :require_authentication
    before_action :require_account_setup
    helper_method :authenticated?
  end

  class_methods do
    def allow_unauthenticated_access(**options)
      skip_before_action :require_authentication, **options
      skip_before_action :require_account_setup, **options
    end

    # For the pages a signed-in user needs while they still have no usable
    # credential (adding a passkey, enrolling password + TOTP, signing out).
    def allow_incomplete_account_setup(**options)
      skip_before_action :require_account_setup, **options
    end
  end

  private
    def authenticated?
      resume_session
    end

    def require_authentication
      resume_session || request_authentication
    end

    def resume_session
      Current.session ||= find_session_by_cookie
    end

    def find_session_by_cookie
      session_id = cookies.signed[:session_id]
      return unless session_id

      record = Session.includes(:user).find_by(id: session_id)
      if record && (record.user.disabled? || record.created_at < SESSION_TTL.ago)
        record.destroy
        record = nil
      end
      cookies.delete(:session_id) unless record
      record
    end

    # Users who must have a passkey but have none, and fallback users without
    # TOTP enrolled, may do nothing but finish setting up their sign-in.
    def require_account_setup
      if Current.user&.account_setup_required?
        respond_to do |format|
          format.html { redirect_to account_setup_path }
          format.any { head :forbidden }
        end
      end
    end

    def request_authentication
      session[:return_to_after_authenticating] = request.url if request.get? || request.head?
      respond_to do |format|
        format.html { redirect_to new_session_path }
        format.any { head :unauthorized }
      end
    end

    def after_authentication_url
      session.delete(:return_to_after_authenticating) || root_url
    end

    # Rotates the Rails session (defeating session fixation) while keeping the
    # page the user was trying to reach.
    def reset_session_keeping_return_to
      return_to = session[:return_to_after_authenticating]
      reset_session
      session[:return_to_after_authenticating] = return_to if return_to
    end

    def start_new_session_for(user)
      reset_session_keeping_return_to
      user.sessions.create!(user_agent: request.user_agent, ip_address: request.remote_ip).tap do |session|
        Current.session = session
        cookies.signed[:session_id] = {
          value: session.id, expires: SESSION_TTL, httponly: true, same_site: :lax, secure: Rails.env.production?
        }
      end
    end

    def terminate_session
      Current.session.destroy
      cookies.delete(:session_id)
      reset_session
    end
end
