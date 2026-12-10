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

  scope :publicly_visible, -> { approved.order(created_at: :desc) }

  def review!(status:, reviewer:)
    update!(status:, reviewed_by: reviewer, reviewed_at: Time.current)
  end
end
