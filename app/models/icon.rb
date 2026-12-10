class Icon < ApplicationRecord
  has_many :visits, dependent: :restrict_with_error
  has_many :testimonies, dependent: :restrict_with_error
  has_many :icon_stewardships, dependent: :destroy
  has_many :stewards, through: :icon_stewardships, source: :user
  has_one_attached :image

  has_paper_trail

  validates :name, presence: true
  validates :slug, presence: true, uniqueness: true,
    format: { with: /\A[a-z0-9]+(?:-[a-z0-9]+)*\z/ }

  scope :published, -> { where(published: true) }

  def to_param = slug
end
