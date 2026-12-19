class User < ApplicationRecord
  ROLES = %w[admin guardian priest].freeze

  has_secure_password validations: false
  encrypts :otp_secret

  has_many :sessions, dependent: :destroy
  has_many :passkey_credentials, dependent: :destroy
  has_many :icon_stewardships, dependent: :destroy
  has_many :stewarded_icons, through: :icon_stewardships, source: :icon
  has_many :parish_memberships, dependent: :destroy
  has_many :parishes, through: :parish_memberships
  belongs_to :invited_by, class_name: "User", optional: true
  belongs_to :auth_exception_granted_by, class_name: "User", optional: true

  has_paper_trail skip: %i[password_digest otp_secret otp_last_used_at]

  enum :role, ROLES.index_by(&:itself), validate: true

  normalizes :email_address, with: ->(e) { e.strip.downcase }

  validates :email_address, presence: true, uniqueness: true,
    format: { with: URI::MailTo::EMAIL_REGEXP }
  validates :name, presence: true
  validates :password, length: { minimum: 12 }, allow_nil: true
  validates :auth_exception_reason, presence: true, if: :auth_exception?

  before_validation { self.webauthn_id ||= WebAuthn.generate_user_id }

  scope :active, -> { where(disabled_at: nil) }

  def display_name = [ title, name ].compact_blank.join(" ")

  def disabled? = disabled_at.present?

  def privileged? = admin? || guardian?

  # Privileged users must sign in with a passkey unless an admin has
  # granted them an explicit exception (recorded with a reason).
  def passkey_required? = privileged? && !auth_exception?

  def fallback_login_allowed? = !passkey_required?

  def otp_enabled? = otp_enabled_at.present? && otp_secret.present?

  OTP_DRIFT = 15.seconds

  # Password lookup for the fallback login. Costs one bcrypt hash whether or
  # not the account exists or has a password, so response timing does not
  # reveal which email addresses are registered.
  def self.authenticate_with_password(email_address:, password:)
    return if email_address.blank? || password.blank?

    user = find_by(email_address: normalize_value_for(:email_address, email_address.to_s))
    if user&.password_digest.present?
      user.authenticate_password(password) || nil
    else
      new(password: password)
      nil
    end
  end

  # Password + TOTP is usable only for users allowed the fallback, with both
  # factors enrolled, on an enabled account.
  def password_login_allowed?
    !disabled? && fallback_login_allowed? && password_digest.present? && otp_enabled?
  end

  # True until the user holds a credential they are allowed to sign in with:
  # a passkey, or (if the fallback is allowed) password + TOTP.
  def account_setup_required?
    return false if passkey_credentials.exists?
    !(fallback_login_allowed? && password_digest.present? && otp_enabled?)
  end

  def can_remove_passkey?
    !passkey_required? || passkey_credentials.count > 1
  end

  # The label authenticator apps show; changing it never invalidates codes.
  def self.otp_issuer = Rails.configuration.x.site_name

  def self.totp_for(secret) = ROTP::TOTP.new(secret, issuer: otp_issuer)

  # Verifies a TOTP code and records its time step so the same code (or an
  # older one) can never be used again.
  def verify_otp!(code)
    return false unless otp_enabled?
    code = code.to_s.gsub(/\s/, "")
    return false unless code.match?(/\A\d{6}\z/)

    with_lock do
      timestamp = self.class.totp_for(otp_secret)
        .verify(code, drift_behind: OTP_DRIFT, drift_ahead: OTP_DRIFT, after: otp_last_used_at)
      timestamp.present? && update!(otp_last_used_at: Time.zone.at(timestamp))
    end
  end

  # Turns on the password + TOTP fallback once the user has proven they can
  # generate codes for +secret+.
  def enroll_password_and_otp!(password:, password_confirmation:, secret:, code:)
    timestamp = self.class.totp_for(secret)
      .verify(code.to_s.gsub(/\s/, ""), drift_behind: OTP_DRIFT, drift_ahead: OTP_DRIFT)
    unless timestamp
      errors.add(:base, "That authenticator code didn't match. Check your device's clock and try again.")
      return false
    end

    if password.to_s.length < 12
      errors.add(:password, "must be at least 12 characters")
      return false
    end
    if password != password_confirmation
      errors.add(:password_confirmation, "doesn't match the password")
      return false
    end

    update(password:, otp_secret: secret,
      otp_enabled_at: Time.current, otp_last_used_at: Time.zone.at(timestamp))
  end

  def remove_password_and_otp!
    update!(password_digest: nil, otp_secret: nil, otp_enabled_at: nil, otp_last_used_at: nil)
  end

  # Used when a fresh invitation is accepted for an existing account
  # (re-invite or account recovery): every old credential and session goes.
  def reset_credentials!
    transaction do
      passkey_credentials.destroy_all
      sessions.destroy_all
      remove_password_and_otp!
    end
  end

  def disable!
    transaction do
      update!(disabled_at: Time.current)
      sessions.destroy_all
    end
  end

  def enable! = update!(disabled_at: nil)

  def grant_auth_exception!(reason:, granted_by:)
    update(auth_exception: true, auth_exception_reason: reason, auth_exception_granted_by: granted_by)
  end

  def revoke_auth_exception!
    update!(auth_exception: false, auth_exception_reason: nil, auth_exception_granted_by: nil)
  end

  # Icon stewardships only confer authority while the user is a guardian, so
  # demoting a guardian immediately removes their icon-level rights even if
  # the stewardship rows remain.
  def effective_icon_stewardships
    guardian? ? icon_stewardships : icon_stewardships.none
  end

  def can_manage_icon?(icon)
    admin? || (guardian? && stewarded_icons.include?(icon))
  end

  def can_manage_visit?(visit)
    can_manage_icon?(visit.icon) || parishes.include?(visit.parish)
  end
end
