module ApplicationHelper
  SOFTWARE_NAME = "Icon Tracker".freeze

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
