# Be sure to restart your server when you modify this file.
#
# Strict application-wide Content Security Policy.
# See https://guides.rubyonrails.org/security.html#content-security-policy-header
#
# - Everything defaults to this origin; no inline scripts except those
#   carrying the per-request nonce (importmap, the embed height script).
# - No page may be framed (frame-ancestors 'none' plus X-Frame-Options DENY),
#   except the embed pages, which EmbedsController opens to every site.
# - Cloudflare Turnstile's origin is allowed for scripts and frames only
#   when TURNSTILE_SITE_KEY is set.

require_relative "../../lib/middleware/asset_cross_origin_reads"

turnstile_sources = lambda do |*sources|
  -> { TurnstileVerification.site_key.present? ? [ *sources, TurnstileVerification::ORIGIN ] : sources }
end

Rails.application.configure do
  config.content_security_policy do |policy|
    policy.default_src :self
    policy.base_uri :self
    policy.form_action :self
    policy.frame_ancestors :none
    policy.object_src :none
    policy.font_src :self
    policy.img_src :self, :data
    policy.style_src :self
    policy.connect_src :self
    policy.script_src turnstile_sources.call(:self)
    policy.frame_src turnstile_sources.call(:self)
  end

  # A fresh random nonce per request (not the session id, so public pages
  # never need a session).
  config.content_security_policy_nonce_generator = ->(_request) { SecureRandom.base64(16) }
  config.content_security_policy_nonce_directives = %w[script-src style-src]
  config.content_security_policy_nonce_auto = true

  # Refuse framing in browsers that ignore frame-ancestors. EmbedsController
  # removes this header for the embed pages only.
  config.action_dispatch.default_headers["X-Frame-Options"] = "DENY"

  # Static files in public/ are public anyway. Allowing cross-origin reads
  # lets host pages load /embed/v1.js with crossorigin="anonymous", which
  # Subresource Integrity checks require.
  config.public_file_server.headers = (config.public_file_server.headers || {})
    .merge("access-control-allow-origin" => "*")

  # The same for compiled assets where Propshaft serves them (development
  # and test; in production they are public files covered by the line
  # above). A sandboxed embed's map loads its modules in CORS mode.
  if config.assets.server
    config.middleware.insert_before ActionDispatch::Static, AssetCrossOriginReads, prefix: config.assets.prefix
  end
end
