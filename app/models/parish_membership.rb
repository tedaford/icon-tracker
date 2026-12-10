class ParishMembership < ApplicationRecord
  belongs_to :user
  belongs_to :parish
  has_paper_trail
  validates :parish_id, uniqueness: { scope: :user_id }
end
