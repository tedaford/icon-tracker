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

  def can_manage_icon?(icon) = admin? || stewarded_icons.include?(icon)

  def can_manage_visit?(visit)
    can_manage_icon?(visit.icon) || parishes.include?(visit.parish)
  end
end
