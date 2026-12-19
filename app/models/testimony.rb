class Testimony < ApplicationRecord
  STATUSES = %w[pending approved rejected].freeze

  belongs_to :icon
  belongs_to :visit, optional: true
  belongs_to :reviewed_by, class_name: "User", optional: true

  has_paper_trail

  enum :status, STATUSES.index_by(&:itself), validate: true

  validates :body, presence: true, length: { maximum: 5_000 }
  validates :display_name, length: { maximum: 100 }
  validates :contact, length: { maximum: 200 }
  validates :consent_to_publish, acceptance: { accept: true }, on: :create
  validate :visit_belongs_to_icon

  scope :publicly_visible, -> { approved.order(created_at: :desc) }

  # Testimonies the user may moderate: all for admins; those about a
  # stewarded icon for guardians; those tied to a visit hosted by one of
  # their parishes for priests.
  def self.moderatable_by(user)
    return all if user.admin?
    parish_visits = Visit.where(parish_id: user.parish_memberships.select(:parish_id)).select(:id)
    where(icon_id: user.effective_icon_stewardships.select(:icon_id)).or(where(visit_id: parish_visits))
  end

  def review!(status:, reviewer:)
    update!(status:, reviewed_by: reviewer, reviewed_at: Time.current)
  end

  # The name shown with the testimony ("Anonymous" in the public JSON, which
  # is always in English).
  def public_attribution = display_name.presence || I18n.t("testimonies.anonymous")

  private

  def visit_belongs_to_icon
    return if visit.nil? || icon_id.nil?
    errors.add(:visit, :wrong_icon) if visit.icon_id != icon_id
  end
end
