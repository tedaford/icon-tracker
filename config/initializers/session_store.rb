# The Rails session cookie holds short-lived authentication state (WebAuthn
# challenges, the pending user between the password and TOTP steps). Keep it
# out of reach of scripts and cross-site requests.
Rails.application.config.session_store :cookie_store,
  key: "_icon_tracker_session",
  httponly: true,
  same_site: :lax,
  secure: Rails.env.production?
