# WebAuthn (passkey) relying party settings.
#
# Production serves the app over https at APP_HOST (a bare host name such as
# "icons.example.org"); development and test run on localhost.
WebAuthn.configure do |config|
  if Rails.env.production?
    host = ENV.fetch("APP_HOST", "localhost")
    config.allowed_origins = [ "https://#{host}" ]
    config.rp_id = host.split(":").first
  else
    config.allowed_origins = [ "http://localhost:3000" ]
    config.rp_id = "localhost"
  end

  config.rp_name = Rails.configuration.x.site_name
  config.encoding = :base64url
  config.credential_options_timeout = 120_000
end
