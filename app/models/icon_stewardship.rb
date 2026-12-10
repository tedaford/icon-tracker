class IconStewardship < ApplicationRecord
  belongs_to :user
  belongs_to :icon
  has_paper_trail
  validates :icon_id, uniqueness: { scope: :user_id }
end
