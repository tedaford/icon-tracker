module IconsHelper
  EMBED_SCRIPT_PATH = "/embed/v1.js".freeze

# Public site key, only when Turnstile is fully configured.
# Links out of the embed name its language only when the parish chose one
# in the snippet (?locale=); otherwise the full site works it out itself
# from the visitor's browser, and no language cookie gets set for them.
def embed_link_locale = locale_explicit? ? { locale: I18n.locale } : {}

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
    image_tag(image, alt: options.delete(:alt) || icon.translated(:name), **options)
  end

  # The language of an icon's text as icon.translated shows it, for a lang
  # attribute: nil when it is in the interface language, "en" when the
  # Russian interface falls back to the English (the guardian wrote no
  # Russian), so screen readers pronounce it as English.
  def icon_text_lang(icon, attribute)
    return if I18n.locale == I18n.default_locale || icon[:"#{attribute}_#{I18n.locale}"].present?
    I18n.default_locale.to_s
  end

  # "December 2026" / «декабрь 2026»: the month on its own, which in
  # Russian takes another form than inside a date.
  def month_and_year(date)
    "#{t("date.standalone_month_names")[date.month]} #{date.year}"
  end

  # The primary embed: a sandboxed iframe, no script needed on the host.
  # allow-popups-to-escape-sandbox lets "full page" links open normally.
  #
  # `locale` (:en, :ru) fixes the embed's language with ?locale=; without
  # it the embed follows each visitor's browser. The embed cannot see the
  # host page's language, so the parish chooses it here.
  def embed_iframe_snippet(icon, locale: nil)
    <<~HTML.strip
      <iframe src="#{embed_icon_url(icon, locale:)}"
        title="#{embed_frame_title(icon, locale)}"
        width="100%" height="480" loading="lazy"
        style="border:0;max-width:100%"
        referrerpolicy="strict-origin-when-cross-origin"
        sandbox="allow-scripts allow-popups allow-popups-to-escape-sandbox"></iframe>
    HTML
  end

  # Optional: the auto-height helper. The iframe needs allow-same-origin so
  # the helper can verify the message origin (safe because the frame is on
  # another site than the host page).
  def embed_auto_height_snippet(icon, locale: nil)
    <<~HTML.strip
      <iframe data-icon-tracker src="#{embed_icon_url(icon, locale:)}"
        title="#{embed_frame_title(icon, locale)}"
        width="100%" height="480" loading="lazy"
        style="border:0;max-width:100%"
        referrerpolicy="strict-origin-when-cross-origin"
        sandbox="allow-scripts allow-same-origin allow-popups allow-popups-to-escape-sandbox"></iframe>
      <script src="#{request.base_url}#{EMBED_SCRIPT_PATH}"
        integrity="#{embed_script_integrity}" crossorigin="anonymous" defer></script>
    HTML
  end

  # The frame's title for screen readers on the host page: in the embed's
  # language, or in this page's when the embed follows the browser.
  def embed_frame_title(icon, locale)
    locale ||= I18n.locale
    ERB::Util.html_escape(t("icons.embed_snippets.frame_title", icon: icon.translated(:name, locale:), locale:))
  end

  def embed_script_integrity
    IconsHelper.embed_script_integrity
  end

  def self.embed_script_integrity
    @embed_script_integrity ||=
      "sha384-#{Digest::SHA384.base64digest(Rails.public_path.join("embed/v1.js").binread)}"
  end
end
