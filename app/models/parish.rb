class Parish < ApplicationRecord
  include Geocoding

  has_many :visits, dependent: :restrict_with_error
  has_many :parish_memberships, dependent: :destroy
  has_many :clergy, through: :parish_memberships, source: :user

  # Covers the map columns too (both points, the manual flags and the
  # geocoding status), so every moved pin is in the audit trail.
  has_paper_trail

  validates :name, :city, :country, presence: true
  validate :website_is_http_url

  scope :alphabetical, -> { order(:name) }

  # Parish records are shared reference data maintained by admins and
  # guardians. Priests do not manage parish records.
  def self.manageable_by(user)
    user.privileged? ? all : none
  end

  def location_label = [ city, region, country ].compact_blank.join(", ")

  private

  def website_is_http_url
    return if website.blank?
    uri = URI.parse(website)
    errors.add(:website, "must be an http(s) URL") unless uri.is_a?(URI::HTTP) && uri.host.present?
  rescue URI::InvalidURIError
    errors.add(:website, "must be an http(s) URL")
  end
end
