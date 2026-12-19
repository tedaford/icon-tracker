# Development sample data. Idempotent: safe to run repeatedly with
# `bin/rails db:seed`. Does nothing outside development.
#
# All text here is placeholder content for local testing. It makes no
# historical claims; guardians replace it with real, accurate text.

unless Rails.env.development?
  puts "db/seeds.rb only runs in development; skipping."
  return
end

DEV_PASSWORD = "correct horse battery staple"
# Well-known TOTP secret shared by the seed users, so the password + TOTP
# sign-in works locally. Development only; never reuse it anywhere.
DEV_TOTP_SECRET = "JBSWY3DPEHPK3PXPJBSWY3DPEHPK3PXP"

def seed_user(email, **attributes)
  User.find_or_create_by!(email_address: email) do |user|
    user.assign_attributes(attributes)
    user.password = DEV_PASSWORD
    user.otp_secret = DEV_TOTP_SECRET
    user.otp_enabled_at = Time.current
  end
end

admin = seed_user "dev@example.org", name: "Dev Admin", role: "admin",
  auth_exception: true, auth_exception_reason: "Development seed account (no passkey on dev machines)"

guardian = seed_user "guardian@example.org", name: "Example Guardian", title: "Reader", role: "guardian",
  invited_by: admin, auth_exception: true, auth_exception_reason: "Development seed account (no passkey on dev machines)"
priest = seed_user "priest@example.org", name: "Example Priest", title: "Fr.", role: "priest", invited_by: admin

PLACEHOLDER_SUMMARY = "Placeholder text. The guardian of this icon will replace this summary " \
  "with an accurate description of the icon and its veneration."

PLACEHOLDER_HISTORY = "Placeholder text. The history of this icon has not been written yet."

def seed_icon(slug, name_ru:, **attributes)
  Icon.find_or_create_by!(slug:) do |icon|
    icon.assign_attributes(summary: PLACEHOLDER_SUMMARY, history: PLACEHOLDER_HISTORY, name_ru:, **attributes)
  end.tap do |icon|
    # Databases seeded before icons had Russian names get them now.
    icon.update!(name_ru:) if icon.name_ru.blank?
  end
end

pokrov = seed_icon "pokrov", name: "Pokrov Icon of the Theotokos", name_ru: "Покровская икона Божией Матери",
  published: true,
  feast_days: "Placeholder: the guardian will list the feast days.",
  public_contact: "Placeholder: guardian contact (e.g. icon@example.org)"
seed_icon "iveron", name: "Iveron Icon of the Theotokos", name_ru: "Иверская икона Божией Матери", published: false
seed_icon "kursk-root", name: "Kursk Root Icon of the Theotokos",
  name_ru: "Курская Коренная икона Божией Матери «Знамение»", published: false

IconStewardship.find_or_create_by!(user: guardian, icon: pokrov)

# Map points are typed in here, so seeding never calls a geocoder: both
# points count as placed by hand. The city points are the real
# OpenStreetMap points of those towns; the parish pins are made-up spots
# near them (the street addresses are fictional too).
def seed_parish(name, location:, city_location:, **attributes)
  map = {
    latitude: location[0], longitude: location[1], location_manual: true,
    city_latitude: city_location[0], city_longitude: city_location[1], city_location_manual: true
  }
  parish = Parish.find_or_create_by!(name:) { |record| record.assign_attributes(attributes.merge(map)) }
  # Databases seeded before parishes had map points get them now.
  parish.update!(map) unless parish.coordinates? || parish.city_coordinates?
  parish
end

st_nicholas = seed_parish "St. Nicholas Orthodox Church (example)",
  jurisdiction: "Example Diocese", address: "100 Example Street", city: "Springfield", region: "IL", country: "US",
  website: "https://example.org/", location: [ 39.801520, -89.649380 ], city_location: [ 39.799018, -89.643958 ]
holy_trinity = seed_parish "Holy Trinity Orthodox Church (example)",
  jurisdiction: "Example Diocese", address: "200 Sample Avenue", city: "Riverton", region: "WY", country: "US",
  location: [ 43.028410, -108.385230 ], city_location: [ 43.024725, -108.380727 ]
st_seraphim = seed_parish "St. Seraphim Orthodox Mission (example)",
  address: "300 Placeholder Road", city: "Lakeside", region: "ON", country: "CA",
  location: [ 43.203110, -81.022870 ], city_location: [ 43.201905, -81.025164 ]

ParishMembership.find_or_create_by!(user: priest, parish: st_nicholas)

# Visits are keyed by icon and parish; dates are set relative to the day
# the seeds first ran.
def seed_visit(icon:, parish:, starts_in:, days:, **attributes)
  Visit.find_or_create_by!(icon:, parish:) do |visit|
    visit.starts_on = starts_in.from_now.to_date
    visit.ends_on = visit.starts_on + days
    visit.assign_attributes(attributes)
  end.tap do |visit|
    # Databases seeded when a blank publish time still meant "public".
    if visit.details_public_at.nil? && attributes[:details_public_at]
      visit.update!(details_public_at: attributes[:details_public_at])
    end
  end
end

past = seed_visit icon: pokrov, parish: st_seraphim, starts_in: -45.days, days: 1, status: "confirmed",
  details_public_at: 60.days.ago,
  schedule: "Saturday: Vigil at 6 pm\nSunday: Divine Liturgy at 9 am, Akathist after"
seed_visit icon: pokrov, parish: st_nicholas, starts_in: 12.days, days: 2, status: "confirmed",
  details_public_at: 1.day.ago,
  schedule: "Friday: Akathist at 7 pm\nSaturday: Vigil at 6 pm\nSunday: Divine Liturgy at 9:30 am",
  notes: "Parking is available behind the church."
# Details stay hidden until a week before the visit: the public sees only
# the dates and "Riverton, WY, US".
seed_visit icon: pokrov, parish: holy_trinity, starts_in: 40.days, days: 1, status: "tentative",
  schedule: "To be confirmed", details_public_at: 33.days.from_now

Testimony.find_or_create_by!(icon: pokrov, body: "Placeholder approved testimony for development.") do |testimony|
  testimony.assign_attributes(visit: past, display_name: "A visitor", consent_to_publish: true,
    status: "approved", reviewed_by: guardian, reviewed_at: Time.current)
end
Testimony.find_or_create_by!(icon: pokrov, body: "Placeholder pending testimony awaiting moderation.") do |testimony|
  testimony.assign_attributes(visit: past, contact: "visitor@example.org", consent_to_publish: true)
end

puts "Seeded #{User.count} users, #{Icon.count} icons, #{Parish.count} parishes, #{Visit.count} visits."
puts "Dev sign-in: dev@example.org / guardian@example.org / priest@example.org, password: #{DEV_PASSWORD}"
puts "TOTP code: bin/rails runner 'puts ROTP::TOTP.new(\"#{DEV_TOTP_SECRET}\").now' " \
  "(or add the secret to an authenticator app)"
