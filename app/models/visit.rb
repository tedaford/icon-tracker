class Visit < ApplicationRecord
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

  # Before details_public_at the public only sees dates and city/region,
  # never the parish address or service schedule.
  def details_public?(now = Time.current)
    details_public_at.nil? || details_public_at <= now
  end

  private

  def ends_after_start
    return if starts_on.blank? || ends_on.blank?
    errors.add(:ends_on, "must be on or after the start date") if ends_on < starts_on
  end
end
