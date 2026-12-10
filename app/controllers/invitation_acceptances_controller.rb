# Accepting an invitation from its emailed link. The token is moved from the
# URL into the (encrypted) session straight away, so it does not linger in
# the address bar, browser history or Referer headers.
class InvitationAcceptancesController < ApplicationController
  allow_unauthenticated_access
  rate_limit to: 10, within: 3.minutes, only: %i[show create], with: -> { redirect_to new_session_path, alert: "Too many attempts. Try again in a few minutes." }
  before_action :stash_token_from_url, only: :show
  before_action :set_invitation

  def show
  end

  def create
    if user = @invitation.accept!
      terminate_session if authenticated?
      start_new_session_for user
      redirect_to account_setup_path, notice: "Welcome, #{user.display_name}. Now set up how you will sign in."
    else
      redirect_to new_session_path, alert: "This invitation can no longer be used. Ask for a new one."
    end
  end

  private
    def stash_token_from_url
      if params[:token].present?
        session[:invitation_token] = params[:token].to_s
        redirect_to invitation_acceptance_path
      end
    end

    def set_invitation
      @invitation = Invitation.find_pending_by_token(session[:invitation_token])
      unless @invitation
        session.delete(:invitation_token)
        redirect_to new_session_path, alert: "This invitation link is invalid or has expired. Ask for a new one."
      end
    end
end
