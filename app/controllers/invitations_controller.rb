# Admins invite anyone; guardians invite priests for a parish. Accounts are
# never created any other way, and a fresh invitation is also how a user who
# lost their passkey or authenticator gets back in.
class InvitationsController < ApplicationController
  before_action :require_inviter

  def index
    @invitations = Invitation.visible_to(Current.user).pending
      .includes(:icon, :parish, :invited_by).order(created_at: :desc)
  end

  def new
    @invitation = Invitation.new(role: "priest", locale: I18n.locale)
    load_form_choices
  end

  def create
    @invitation = Invitation.new(invitation_params.merge(invited_by: Current.user))

    if @invitation.save
      InvitationMailer.with(invitation: @invitation, token: @invitation.token).invite.deliver_later
      redirect_to invitations_path, notice: t(".notice", email: @invitation.email_address)
    else
      load_form_choices
      render :new, status: :unprocessable_content
    end
  end

  def destroy
    invitation = Invitation.visible_to(Current.user).pending.find(params[:id])
    invitation.destroy
    redirect_to invitations_path, notice: t(".notice", email: invitation.email_address), status: :see_other
  end

  private
    def require_inviter
      head :forbidden unless Current.user.privileged?
    end

    def invitation_params
      permitted = params.expect(invitation: %i[name email_address role icon_id parish_id locale])
      # Guardians may only invite priests; the model enforces this too.
      Current.user.admin? ? permitted : permitted.merge(role: "priest", icon_id: nil)
    end

    def load_form_choices
      @roles = Invitation.assignable_roles_for(Current.user)
      @icons = Current.user.admin? ? Icon.order(:name) : Icon.none
      @parishes = Parish.order(:name)
    end
end
