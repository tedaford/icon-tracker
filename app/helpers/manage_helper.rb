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

  GEOCODING_BADGES = {
    "pending" => [ "Looking up", "pending" ],
    "found" => [ "Found", "confirmed" ],
    "partial" => [ "Partly found", "tentative" ],
    "not_found" => [ "Not found", "rejected" ],
    "failed" => [ "Lookup failed", "rejected" ]
  }.freeze

  # Where a parish's map points came from, for /manage/parishes.
  def geocoding_badge(parish)
    label, style =
      if parish.location_manual? && parish.city_location_manual? then [ "Set by hand", "confirmed" ]
      elsif (badge = GEOCODING_BADGES[parish.geocoding_status]) then badge
      elsif parish.coordinates? || parish.city_coordinates? then [ "Set", "confirmed" ]
      else [ "Not set", "draft" ]
      end
    tag.span(label, class: "badge badge--#{style}")
  end

  # Display names of the users who made the given versions, keyed by the
  # whodunnit string, looked up in one query.
  def version_authors(versions)
    ids = versions.filter_map(&:whodunnit).uniq
    User.where(id: ids).index_by { |user| user.id.to_s }.transform_values(&:display_name)
  end

  def version_author(version, authors)
    authors[version.whodunnit.to_s] || "System"
  end

  # [[attribute, old, new], ...] for a version, skipping bookkeeping columns.
  def version_changes(version)
    (version.changeset || {}).except(*VERSION_IGNORED_ATTRIBUTES).map do |attribute, (old_value, new_value)|
      [ attribute, old_value, new_value ]
    end
  end

  def version_value(value)
    case value
    when nil, "" then "(blank)"
    when true then "yes"
    when false then "no"
    when ActiveSupport::TimeWithZone, Time, DateTime then value.in_time_zone.strftime("%Y-%m-%d %H:%M %Z")
    when Date then value.iso8601
    when BigDecimal then value.to_s("F")
    else truncate(value.to_s.squish, length: 60)
    end
  end
end
