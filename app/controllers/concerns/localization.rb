# Picks the interface language (English or Russian) for each HTML request.
#
# In order of precedence:
#   1. `?locale=ru` (or `en`) in the URL. The language switcher links set
#      it, and a parish can put it in its embed snippet. On the main site
#      the choice is also remembered in the `locale` cookie.
#   2. The `locale` cookie, from an earlier choice (main site only).
#   3. The browser's Accept-Language header, highest q-value first.
#   4. English.
#
# The embed never reads or writes the cookie: inside a parish's page it is
# a third-party frame, and its language should come from the parish's
# snippet or the visitor's browser, not from an earlier visit to this site.
#
# The public JSON is rendered in the default locale whatever the request
# (PublicHttpCaching#render_public_json): shared caches keep it, keyed only
# by URL. Every other response varies by Accept-Language.
module Localization
  extend ActiveSupport::Concern

  COOKIE = :locale
  COOKIE_LIFETIME = 1.year

  included do
    around_action :switch_locale
    helper_method :locale_switch_url, :locale_explicit?
  end

  class_methods do
    # For controllers whose pages must not remember the choice (the embed).
    def skip_locale_cookie = (@skip_locale_cookie = true)
    def skip_locale_cookie? = @skip_locale_cookie || (superclass.respond_to?(:skip_locale_cookie?) && superclass.skip_locale_cookie?)
  end

  # The locale named in an Accept-Language header value, or nil.
  # "ru-RU,ru;q=0.9,en;q=0.8" -> :ru. Entries with q=0 are refused.
  def self.from_accept_language(header, available = I18n.available_locales)
    return if header.blank?

    ranges = header.to_s.split(",").first(20).filter_map.with_index do |part, index|
      tag, *params = part.strip.split(";")
      q = params.filter_map { |param| param.strip[/\Aq=([01](?:\.\d{0,3})?)\z/, 1] }.first
      quality = q ? q.to_f : 1.0
      [ tag.to_s.strip.downcase, quality, index ] if quality.positive?
    end
    ranges.sort_by { |_, quality, index| [ -quality, index ] }.each do |tag, _, _|
      primary = tag.split("-").first
      match = available.find { |locale| locale.to_s == primary }
      return match if match
    end
    nil
  end

  def self.parse(value, available = I18n.available_locales)
    available.find { |locale| locale.to_s == value.to_s.downcase }
  end

  private

  def switch_locale(&action)
    I18n.with_locale(request_locale, &action)
  ensure
    response.headers["Vary"] = [ response.headers["Vary"], "Accept-Language" ].compact_blank.join(", ") unless @locale_independent
  end

  # Renders the block's output in the default locale, the same for everyone.
  def locale_independent(&)
    @locale_independent = true
    I18n.with_locale(I18n.default_locale, &)
  end

  def request_locale
    if (explicit = Localization.parse(params[:locale]))
      @locale_explicit = true
      remember_locale(explicit)
      explicit
    else
      remembered_locale || Localization.from_accept_language(request.headers["Accept-Language"]) || I18n.default_locale
    end
  end

  def remembered_locale
    return if self.class.skip_locale_cookie?
    Localization.parse(cookies[COOKIE])
  end

  def remember_locale(locale)
    # Only page views remember it: the public JSON must set no cookies.
    return if self.class.skip_locale_cookie? || !request.format.html? || cookies[COOKIE] == locale.to_s

    cookies[COOKIE] = { value: locale.to_s, expires: COOKIE_LIFETIME.from_now, same_site: :lax, httponly: true }
  end

  # True when this request named its language in the URL.
  def locale_explicit? = @locale_explicit == true

# This page in another language: the current GET URL with `locale` set
# (or removed, for nil). After a form submission (a POST rendering
# errors) the form page's URL is not known, so it is the home page.
def locale_switch_url(locale)
  return root_path(locale: locale) unless request.get? || request.head?

  query = request.query_parameters.except("locale")
  query = query.merge("locale" => locale.to_s) if locale
  [ request.path, query.to_query.presence ].compact.join("?")
end
end
