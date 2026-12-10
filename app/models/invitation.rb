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

  scope :pending, -> { where(accepted_at: nil).where(expires_at: Time.current..) }

  attr_reader :token

  before_validation :assign_token, on: :create

  def self.find_pending_by_token(token)
    return if token.blank?
    pending.find_by(token_digest: digest(token))
  end

  def self.digest(token) = OpenSSL::Digest::SHA256.hexdigest(token)

  private

  def assign_token
    @token = SecureRandom.urlsafe_base64(32)
    self.token_digest = self.class.digest(@token)
    self.expires_at ||= TTL.from_now
  end
end
