module ApplicationHelper
  SOFTWARE_NAME = "Icon Tracker".freeze

  # The site's time zone (TIME_ZONE) as people know it, in the interface
  # language: "Eastern Time (US & Canada)" / «восточное время (США и
  # Канада)» whether it was configured as that or as "America/New_York".
  # The names live under time_zones in config/locales/{en,ru}.yml, keyed by
  # tz database name; other zones show the Rails name ("Berlin").
  def time_zone_label(zone = Time.zone)
    key = "time_zones.#{zone.tzinfo.canonical_identifier}"
    return t(key) if I18n.exists?(key)

    mapping = ActiveSupport::TimeZone::MAPPING
    return zone.name if mapping.key?(zone.name)
    mapping.key(zone.tzinfo.name) || zone.name
  end

  # The display name of this site in the interface language: SITE_NAME
  # (default "Icon Tracker"), or SITE_NAME_RU in Russian when it is set.
  def site_name(locale = I18n.locale) = ApplicationHelper.site_name(locale)

  def self.site_name(locale = I18n.locale)
    config = Rails.configuration.x
    (locale.to_sym == :ru && config.site_name_ru) || config.site_name
  end

  # "Icon Tracker is free software…", or "<site> runs Icon Tracker, free
  # software…" when the site has its own name.
  def software_notice
    if site_name == SOFTWARE_NAME
      t("layouts.software_notice.own", software: SOFTWARE_NAME)
    else
      t("layouts.software_notice.named", site: site_name, software: SOFTWARE_NAME)
    end
  end

  # A Stimulus Object value holding a controller's interface text, for
  # example data-map-messages-value="<%= js_messages("map") %>". Keys live
  # under js.<scope> in the locale files.
  def js_messages(scope) = t("js.#{scope}").to_json
end
