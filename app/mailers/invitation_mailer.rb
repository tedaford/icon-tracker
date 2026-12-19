class InvitationMailer < ApplicationMailer
  # The raw token is never stored; it only travels in this email's link.
  #
  # Written in the language the inviter chose for the invitation, whatever
  # language the inviter (or the job running this) uses. The link carries
  # that language too, so the invitee lands on the site in it.
  def invite
    @invitation = params[:invitation]
    @inviter = @invitation.invited_by

    I18n.with_locale(@invitation.locale) do
      @accept_url = invitation_acceptance_url(token: params[:token], locale: @invitation.locale)
      mail to: @invitation.email_address, subject: t(".subject", site: ApplicationHelper.site_name(@invitation.locale))
    end
  end
end
