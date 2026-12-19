module ManageHelper
  # Attributes not worth showing in a version's change list.
  VERSION_IGNORED_ATTRIBUTES = %w[id created_at updated_at].freeze

  def manage_nav_link(label, path, section)
    current = section == controller_name ? "page" : nil
    link_to label, path, aria: { current: current }
  end

  # status_badge comes from IconsHelper (all helpers are available).
  def published_badge(icon)
    icon.published? ? status_badge(:published) : status_badge(:draft)
  end

  # Geocoding status => badge style. The labels are in
  # manage.geocoding.badges.
  GEOCODING_BADGES = {
    "pending" => "pending",
    "found" => "confirmed",
    "partial" => "tentative",
    "not_found" => "rejected",
    "failed" => "rejected"
  }.freeze

  # Where a parish's map points came from, for /manage/parishes.
  def geocoding_badge(parish)
    key, style =
      if parish.location_manual? && parish.city_location_manual? then [ "manual", "confirmed" ]
      elsif (style = GEOCODING_BADGES[parish.geocoding_status]) then [ parish.geocoding_status, style ]
      elsif parish.coordinates? || parish.city_coordinates? then [ "set", "confirmed" ]
      else [ "not_set", "draft" ]
      end
    tag.span(t("manage.geocoding.badges.#{key}"), class: "badge badge--#{style}")
  end

  # Display names of the users who made the given versions, keyed by the
  # whodunnit string, looked up in one query.
  def version_authors(versions)
    ids = versions.filter_map(&:whodunnit).uniq
    User.where(id: ids).index_by { |user| user.id.to_s }.transform_values(&:display_name)
  end

  def version_author(version, authors)
    authors[version.whodunnit.to_s] || t("manage.versions.system")
  end

  # "Created", "Updated" or "Deleted".
  def version_event(version)
    t("manage.versions.events.#{version.event}", default: version.event.to_s.humanize)
  end

  # [[attribute, old, new], ...] for a version, skipping bookkeeping columns.
  def version_changes(version)
    (version.changeset || {}).except(*VERSION_IGNORED_ATTRIBUTES).map do |attribute, (old_value, new_value)|
      [ attribute, old_value, new_value ]
    end
  end

  # The attribute's name in the interface language ("Feast days" for
  # feast_days).
  def version_attribute_name(version, attribute)
    model = case version.item_type
    when "Icon" then Icon
    when "Visit" then Visit
    when "Parish" then Parish
    end
    model ? model.human_attribute_name(attribute) : attribute.to_s.humanize
  end

  def version_value(value)
    case value
    when nil, "" then t("manage.versions.blank")
    when true then t("manage.versions.yes")
    when false then t("manage.versions.no")
    when ActiveSupport::TimeWithZone, Time, DateTime then l(value.in_time_zone, format: :manage)
    when Date then value.iso8601
    when BigDecimal then value.to_s("F")
    else truncate(value.to_s.squish, length: 60)
    end
  end
end
