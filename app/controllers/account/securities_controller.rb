# Account security overview: passkeys and the password + TOTP fallback.
class Account::SecuritiesController < ApplicationController
  def show
    @user = Current.user
    @passkeys = @user.passkey_credentials.order(:created_at)
  end
end
