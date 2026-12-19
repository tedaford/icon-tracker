module IconsHelper
  EMBED_SCRIPT_PATH = "/embed/v1.js".freeze

  # Public site key, only when Turnstile is fully configured.
  def turnstile_site_key
    TurnstileVerification.site_key if TurnstileVerification.enabled?
  end

  def status_badge(status)
    tag.span(t("statuses.#{status}"), class: "badge badge--#{status}")
  end

  # Plain text from the database, paragraphs kept, all markup escaped.
  def plain_text(text)
    simple_format(h(text))
  end

  # Returns the URL only when it is a well-formed http(s) URL, so stored
  # values can never become javascript: links.
  def http_url(url)
    uri = URI.parse(url.to_s)
    uri.to_s if uri.is_a?(URI::HTTP) && uri.host.present?
  rescue URI::InvalidURIError
    nil
  end

  def icon_image_tag(icon, variant:, **options)
    return unless icon.image.attached?
    image = icon.image.variable? ? icon.image.variant(variant) : icon.image
    image_tag(image, alt: options.delete(:alt) || icon.name, **options)
  end

  # The primary embed: a sandboxed iframe, no script needed on the host.
  # allow-popups-to-escape-sandbox lets "full page" links open normally.
  def embed_iframe_snippet(icon)
    <<~HTML.strip
      <iframe src="#{embed_icon_url(icon)}"
        title="#{ERB::Util.html_escape("Upcoming visits: #{icon.name}")}"
        width="100%" height="480" loading="lazy"
        style="border:0;max-width:100%"
        referrerpolicy="strict-origin-when-cross-origin"
        sandbox="allow-scripts allow-popups allow-popups-to-escape-sandbox"></iframe>
    HTML
  end

  # Optional: the auto-height helper. The iframe needs allow-same-origin so
  # the helper can verify the message origin (safe because the frame is on
  # another site than the host page).
  def embed_auto_height_snippet(icon)
    <<~HTML.strip
      <iframe data-icon-tracker src="#{embed_icon_url(icon)}"
        title="#{ERB::Util.html_escape("Upcoming visits: #{icon.name}")}"
        width="100%" height="480" loading="lazy"
        style="border:0;max-width:100%"
        referrerpolicy="strict-origin-when-cross-origin"
        sandbox="allow-scripts allow-same-origin allow-popups allow-popups-to-escape-sandbox"></iframe>
      <script src="#{request.base_url}#{EMBED_SCRIPT_PATH}"
        integrity="#{embed_script_integrity}" crossorigin="anonymous" defer></script>
    HTML
  end

  def embed_script_integrity
    IconsHelper.embed_script_integrity
  end

  def self.embed_script_integrity
    @embed_script_integrity ||=
      "sha384-#{Digest::SHA384.base64digest(Rails.public_path.join("embed/v1.js").binread)}"
  end
end
