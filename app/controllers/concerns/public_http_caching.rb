# Conditional GET for the anonymous public endpoints (the JSON and the
# embed), so that a client re-polling an unchanged schedule gets a 304.
#
# Each ETag is a digest of exactly what the response would contain, never
# of updated_at timestamps: the output also depends on the clock (a visit's
# details become public when details_public_at passes; visits move from
# upcoming to current to past), and a body-based ETag changes the moment
# the output does, whatever the reason. It also changes on deploys that
# alter the markup or asset URLs.
module PublicHttpCaching
  extend ActiveSupport::Concern

  # Shared caches (Thruster, a CDN) may keep public JSON this long, so a
  # change can take up to a minute to reach every reader.
  PUBLIC_JSON_MAX_AGE = 1.minute

  private

  # JSON has no per-request content and sets no cookies, so any cache may
  # store it briefly. Only for URLs ending in .json, though: /icons/:id also
  # answers JSON to an Accept header, and a shared cache that ignored Vary
  # could then hand that JSON to someone opening the HTML page.
  #
  # The block builds the data. It runs in the default locale, so the JSON is
  # the same whatever language the reader's browser prefers.
  def render_public_json(&build)
    json = locale_independent { build.call.to_json }
    shareable = request.path.end_with?(".json")
    expires_in PUBLIC_JSON_MAX_AGE, public: shareable
    render json: json if stale?(etag: json, public: shareable)
  end

  # The embed HTML carries this request's CSP nonce, which must never be
  # handed to another viewer: the response stays private (browser cache
  # only) and must be revalidated every time. The nonce is left out of the
  # ETag, so an unchanged page still gets a 304; Rails sends no CSP header
  # with a 304 (ActionDispatch::ContentSecurityPolicy::Middleware), so the
  # browser keeps the header and body it cached together, whose nonces
  # match.
  def render_private_html_revalidated
    html = render_to_string
    nonce = request.content_security_policy_nonce
    fingerprint = nonce.present? ? html.gsub(nonce, "") : html
    expires_in 0, public: false, must_revalidate: true
    render html: html if stale?(etag: fingerprint, public: false)
  end
end
