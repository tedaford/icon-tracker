# Sends requests for an alias host name (for example "www.example.org")
# to the canonical APP_HOST with a permanent redirect, before any other
# middleware sees them: no session, CSRF token or passkey ceremony ever
# starts on an alias, and the WebAuthn relying party stays APP_HOST.
#
# Only the listed aliases are redirected. Every other host passes through
# untouched, so ActionDispatch::HostAuthorization (which runs next) still
# rejects unknown hosts. The target is always the configured canonical
# host, never anything taken from the request, so this cannot become an
# open redirect. The health check path is left alone.
#
# Lives outside the autoloaded part of lib/ because it is needed while the
# app is still being configured (config/environments/production.rb).
class AliasHostRedirect
  HEALTH_CHECK_PATH = "/up".freeze

  # Parses a comma-separated host list such as "www.example.org, Example.net".
  # Blank entries are dropped; names are lowercased and lose any port or
  # trailing dot.
  def self.parse_hosts(value)
    value.to_s.split(",").filter_map { |entry| normalize_host(entry) }.uniq
  end

  def self.normalize_host(value)
    host = value.to_s.strip.downcase
    host = host.sub(/:\d+\z/, "") unless host.start_with?("[")
    host = host.delete_suffix(".")
    host.presence
  end

  # Middleware arguments for the given environment, or nil when there is
  # nothing to redirect (no canonical host, or no aliases besides it).
  def self.options_from_env(env = ENV)
    canonical_host = normalize_host(env["APP_HOST"])
    return unless canonical_host

    aliases = parse_hosts(env["APP_HOST_ALIASES"]) - [ canonical_host ]
    { canonical_host:, aliases: } if aliases.any?
  end

  def initialize(app, canonical_host:, aliases:)
    @app = app
    @canonical_host = canonical_host
    @aliases = aliases.map { |host| self.class.normalize_host(host) }.compact.to_set.freeze
  end

  def call(env)
    return @app.call(env) unless redirect?(env)

    request = Rack::Request.new(env)
    status = request.get? || request.head? ? 301 : 308
    location = "https://#{@canonical_host}#{path_and_query(request)}"
    [ status, { "location" => location, "content-type" => "text/plain", "cache-control" => "public, max-age=86400" }, [] ]
  end

  private

  def redirect?(env)
    return false if env["PATH_INFO"] == HEALTH_CHECK_PATH

    host = self.class.normalize_host(env["HTTP_HOST"] || env["SERVER_NAME"])
    host && @aliases.include?(host)
  end

  # The path always starts with "/", so the result can never point at a
  # different host (e.g. "https://canonical@evil.example").
  def path_and_query(request)
    path = "#{request.script_name}#{request.path_info}"
    path = "/#{path}" unless path.start_with?("/")
    request.query_string.empty? ? path : "#{path}?#{request.query_string}"
  end
end
