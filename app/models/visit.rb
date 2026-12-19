class Visit < ApplicationRecord
  # "Publish the details now" on the visit form: stamps details_public_at
  # with the current time instead of making editors type it.
  attribute :publish_details_now, :boolean, default: false
  before_validation { self.details_public_at = Time.current if publish_details_now && !details_public? }

  STATUSES = %w[tentative confirmed cancelled].freeze

  belongs_to :icon
  belongs_to :parish
  has_many :testimonies, dependent: :nullify

  has_paper_trail

  enum :status, STATUSES.index_by(&:itself), validate: true

  validates :starts_on, :ends_on, presence: true
  validate :ends_after_start

  scope :chronological, -> { order(:starts_on) }
  scope :upcoming, -> { where(ends_on: Date.current..).chronological }
  scope :past, -> { where(ends_on: ...Date.current).order(starts_on: :desc) }
  scope :publicly_listed, -> { where.not(status: "cancelled") }
  scope :begun, -> { where(starts_on: ..Date.current) }

  # Visits the user may edit: all for admins; every visit of a stewarded
  # icon for guardians; visits hosted by their own parishes for priests.
  # Mirrors User#can_manage_visit?.
  def self.manageable_by(user)
    return all if user.admin?
    where(icon_id: user.effective_icon_stewardships.select(:icon_id))
      .or(where(parish_id: user.parish_memberships.select(:parish_id)))
  end

  # Before details_public_at the public only sees dates and city/region,
  # never the parish address or service schedule. A visit with no publish
  # time keeps its details hidden: publishing is always a deliberate step.
  def details_public?(now = Time.current)
    details_public_at.present? && details_public_at <= now
  end

  def date_range_label
    return "" if starts_on.blank? || ends_on.blank?
    return I18n.l(starts_on, format: :visit_day) if starts_on == ends_on

    shape = if starts_on.year != ends_on.year then :different_years
    elsif starts_on.month != ends_on.month then :same_year
    else :same_month
    end
    I18n.t("date.visit_range.#{shape}",
      start: I18n.l(starts_on, format: I18n.t("date.visit_range.#{shape}_start")),
      end: I18n.l(ends_on, format: I18n.t("date.visit_range.#{shape}_end")))
  end

  # A label that is safe to show publicly whatever the privacy state:
  # dates and city/region/country only.
  def public_label = "#{date_range_label} · #{parish.location_label}"

  private

  def ends_after_start
    return if starts_on.blank? || ends_on.blank?
    errors.add(:ends_on, "must be on or after the start date") if ends_on < starts_on
  end
end
