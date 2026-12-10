class Invitation < ApplicationRecord
  TTL = 7.days

  belongs_to :invited_by, class_name: "User"
  belongs_to :icon, optional: true
  belongs_to :parish, optional: true

  has_paper_trail skip: %i[token_digest]

  enum :role, User::ROLES.index_by(&:itself), validate: true

  normalizes :email_address, with: ->(e) { e.strip.downcase }
  validates :email_address, presence: true, format: { with: URI::MailTo::EMAIL_REGEXP }
  validates :name, presence: true
  validate :inviter_has_authority, :invitee_can_be_invited, on: :create
  validate :icon_scope_only_for_guardians

  scope :pending, -> { where(accepted_at: nil).where(expires_at: Time.current..) }

  attr_reader :token

  before_validation :assign_token, on: :create

  def self.find_pending_by_token(token)
    return if token.blank?
    pending.find_by(token_digest: digest(token))
  end

  def self.digest(token) = OpenSSL::Digest::SHA256.hexdigest(token)

  # Roles +inviter+ may hand out. Admins may invite anyone; guardians only
  # priests (and only with a parish scope, see #inviter_has_authority).
  def self.assignable_roles_for(inviter)
    if inviter&.admin? then User::ROLES
    elsif inviter&.guardian? then %w[priest]
    else []
    end
  end

  def self.visible_to(user)
    user.admin? ? all : where(invited_by: user)
  end

  def pending? = accepted_at.nil? && expires_at.future?

  def scope_label
    [ icon&.name, parish&.name ].compact.join(", ").presence || "No icon or parish scope"
  end

  # Creates the account (or reuses the existing one with this email, wiping
  # its old credentials and sessions), grants the invited scope and marks the
  # invitation used. Returns the user, or nil if the invitation can no longer
  # be accepted.
  def accept!
    transaction do
      lock!
      user = User.find_by(email_address:)
      next unless pending? && inviter_still_authorized_for?(user)

      if user
        user.reset_credentials!
        user.update!(role:)
      else
        user = User.create!(email_address:, name:, role:, invited_by:)
      end

      user.icon_stewardships.find_or_create_by!(icon:) if icon
      user.parish_memberships.find_or_create_by!(parish:) if parish
      update!(accepted_at: Time.current)
      user
    end
  end

  private

  # Re-checked on acceptance: the inviter may have lost their role, or the
  # invitee may have been disabled or promoted, since the invitation was sent.
  def inviter_still_authorized_for?(user)
    return false if invited_by.disabled? || !invited_by.privileged?
    return false if user&.disabled?
    return false if user&.privileged? && !invited_by.admin?
    true
  end

  def inviter_has_authority
    return if invited_by.nil?

    if invited_by.disabled? || !invited_by.privileged?
      errors.add(:base, "You are not allowed to send invitations")
    elsif invited_by.guardian?
      errors.add(:role, "must be priest when invited by a guardian") unless priest?
      errors.add(:parish, "must be chosen when invited by a guardian") if parish.nil?
      errors.add(:icon, "can only be granted by an administrator") if icon.present?
    end
  end

  # Icon stewardship only means something for guardians (see
  # User#effective_icon_stewardships), so don't hand it to other roles.
  def icon_scope_only_for_guardians
    errors.add(:icon, "can only be granted to guardians") if icon.present? && !guardian?
  end

  def invitee_can_be_invited
    existing = User.find_by(email_address:)
    return if existing.nil?

    if existing.disabled?
      errors.add(:email_address, "belongs to a disabled account; an administrator must re-enable it first")
    elsif !invited_by&.admin? && existing.privileged?
      errors.add(:email_address, "belongs to an account only an administrator can re-invite")
    end
  end

  def assign_token
    @token = SecureRandom.urlsafe_base64(32)
    self.token_digest = self.class.digest(@token)
    self.expires_at ||= TTL.from_now
  end
end
