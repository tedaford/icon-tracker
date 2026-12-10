# Where users land until they have a credential they are allowed to use:
# after accepting an invitation, or when an admin's change (role, revoked
# exception) leaves them without one.
class Account::SetupsController < ApplicationController
  allow_incomplete_account_setup

  def show
    @user = Current.user
    redirect_to account_security_path unless @user.account_setup_required?
  end
end
