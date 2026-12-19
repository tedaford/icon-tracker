# Accepting an invitation from its emailed link. The token is moved from the
# URL into the (encrypted) session straight away, so it does not linger in
# the address bar, browser history or Referer headers.
class InvitationAcceptancesController < ApplicationController
  allow_unauthenticated_access
  rate_limit to: 10, within: 3.minutes, only: %i[show create], with: -> { redirect_to new_session_path, alert: Authentication.too_many_attempts }
  before_action :stash_token_from_url, only: :show
  before_action :set_invitation

  def show
  end

  def create
    if user = @invitation.accept!
      terminate_session if authenticated?
      start_new_session_for user
      redirect_to account_setup_path, notice: t(".notice", name: user.display_name)
    else
      redirect_to new_session_path, alert: t(".alert")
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
        redirect_to new_session_path, alert: t("invitation_acceptances.invalid")
      end
    end
end
