class Icon < ApplicationRecord
  IMAGE_CONTENT_TYPES = %w[image/jpeg image/png image/webp].freeze
  IMAGE_MAX_SIZE = 5.megabytes

  has_many :visits, dependent: :restrict_with_error
  has_many :testimonies, dependent: :restrict_with_error
  has_many :icon_stewardships, dependent: :destroy
  has_many :stewards, through: :icon_stewardships, source: :user
  has_one_attached :image do |attachable|
    attachable.variant :card, resize_to_limit: [ 480, 600 ]
    attachable.variant :display, resize_to_limit: [ 800, 1000 ]
  end

  has_paper_trail

  validates :name, presence: true
  validates :slug, presence: true, uniqueness: true,
    format: { with: /\A[a-z0-9]+(?:-[a-z0-9]+)*\z/ }
  validate :image_is_acceptable

  scope :published, -> { where(published: true) }

  # Icons the user may edit: every icon for admins, stewarded icons for
  # guardians, none for anyone else.
  def self.manageable_by(user)
    return all if user.admin?
    where(id: user.effective_icon_stewardships.select(:icon_id))
  end

  def to_param = slug

  private

  def image_is_acceptable
    return unless image.attached?

    unless image.blob.content_type.in?(IMAGE_CONTENT_TYPES)
      errors.add(:image, "must be a JPEG, PNG or WebP file")
    end
    if image.blob.byte_size >= IMAGE_MAX_SIZE
      errors.add(:image, "must be smaller than 5 MB")
    end
  end
end
