module ApplicationHelper
  SOFTWARE_NAME = "Icon Tracker".freeze

  # The site's time zone (TIME_ZONE) as people know it: "Eastern Time (US &
  # Canada)" whether it was configured as that or as "America/New_York".
  def time_zone_label(zone = Time.zone)
    mapping = ActiveSupport::TimeZone::MAPPING
    return zone.name if mapping.key?(zone.name)
    mapping.key(zone.tzinfo.name) || zone.name
  end

  # The display name of this site (SITE_NAME, default "Icon Tracker").
  def site_name = Rails.configuration.x.site_name

  # "Icon Tracker is free software…", or "<site> runs Icon Tracker, free
  # software…" when the site has its own name.
  def software_notice
    license = "free software under the GNU AGPL, version 3 or later."
    if site_name == SOFTWARE_NAME
      "#{SOFTWARE_NAME} is #{license}"
    else
      "#{site_name} runs #{SOFTWARE_NAME}, #{license}"
    end
  end
end
