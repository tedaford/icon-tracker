class InvitationMailer < ApplicationMailer
  # The raw token is never stored; it only travels in this email's link.
  def invite
    @invitation = params[:invitation]
    @accept_url = invitation_acceptance_url(token: params[:token])
    @inviter = @invitation.invited_by

    mail to: @invitation.email_address, subject: "You're invited to #{Rails.configuration.x.site_name}"
  end
end
