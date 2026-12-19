require_relative "boot"

require "rails"
# Pick the frameworks you want:
require "active_model/railtie"
require "active_job/railtie"
require "active_record/railtie"
require "active_storage/engine"
require "action_controller/railtie"
require "action_mailer/railtie"
# require "action_mailbox/engine"
# require "action_text/engine"
require "action_view/railtie"
require "action_cable/engine"
require "rails/test_unit/railtie"

# Require the gems listed in Gemfile, including any gems
# you've limited to :test, :development, or :production.
Bundler.require(*Rails.groups)

module IconTracker
  # The zone for TIME_ZONE: a Rails name such as "Eastern Time (US & Canada)"
  # or an IANA name such as "America/New_York"; "UTC" when unset. An unknown
  # name stops the app from booting rather than silently falling back to
  # UTC, which would publish visit details at the wrong time.
  def self.time_zone_from_env(value = ENV["TIME_ZONE"])
    name = value.to_s.strip
    return "UTC" if name.empty?
    return name if ActiveSupport::TimeZone[name]

    raise ArgumentError, "TIME_ZONE=#{value.inspect} is not a known time zone. Use a Rails zone name such as " \
      "\"Eastern Time (US & Canada)\" or an IANA name such as \"America/New_York\"."
  end

  class Application < Rails::Application
    # Initialize configuration defaults for originally generated Rails version.
    config.load_defaults 8.1

    # The interface languages. See app/controllers/concerns/localization.rb
    # and docs/translation.md.
    config.i18n.available_locales = %i[en ru]
    config.i18n.default_locale = :en
    config.i18n.load_path += Dir[Rails.root.join("config/locales/**/*.yml")]

    # Please, add to the `ignore` list any other `lib` subdirectories that do
    # not contain `.rb` files, or that should not be reloaded or eager loaded.
    # Common ones are `templates`, `generators`, or `middleware`, for example.
    config.autoload_lib(ignore: %w[assets middleware tasks])

    # Configuration for the application, engines, and railties goes here.
    #
    # These settings can be overridden in specific environments using the files
    # in config/environments, which are processed later.
    #
    # The zone people schedule in: form times (such as when a visit's
    # details become public) are read in it, and "today" for upcoming and
    # past visits follows it. Stored times are UTC either way.
    config.time_zone = IconTracker.time_zone_from_env
    # config.eager_load_paths << Rails.root.join("extras")

    # The name this site shows to people (page titles, header, emails, the
    # passkey and authenticator app labels). The software is still Icon
    # Tracker; the footer says so when the two differ.
    config.x.site_name = ENV["SITE_NAME"].to_s.strip.presence || "Icon Tracker"
    # Optional: the name shown when the interface is in Russian. Falls back
    # to SITE_NAME. Passkey and authenticator app labels always use SITE_NAME.
    config.x.site_name_ru = ENV["SITE_NAME_RU"].to_s.strip.presence

    # Active Record Encryption (used for TOTP secrets). Production reads the
    # keys from the environment (Kamal secrets); development and test use
    # fixed, non-secret keys so contributors need no credentials.
    if Rails.env.local?
      config.active_record.encryption.primary_key = "dev-test-only-primary-key-not-secret"
      config.active_record.encryption.deterministic_key = "dev-test-only-deterministic-key-not-secret"
      config.active_record.encryption.key_derivation_salt = "dev-test-only-key-derivation-salt"
    else
      config.active_record.encryption.primary_key = ENV["ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY"]
      config.active_record.encryption.deterministic_key = ENV["ACTIVE_RECORD_ENCRYPTION_DETERMINISTIC_KEY"]
      config.active_record.encryption.key_derivation_salt = ENV["ACTIVE_RECORD_ENCRYPTION_KEY_DERIVATION_SALT"]
    end
  end
end
