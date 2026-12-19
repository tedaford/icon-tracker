# Site-wide switches that admins can change at runtime from /admin/settings,
# for emergencies that should not wait for a redeploy. There is only ever
# one row; use SiteSetting.current.
class SiteSetting < ApplicationRecord
  has_paper_trail

  validates :geocoding_disabled_reason, presence: true, unless: :geocoding_enabled?

  before_save { self.geocoding_disabled_reason = nil if geocoding_enabled? }

  def self.current = first || create!
end
