require "test_helper"
require "middleware/alias_host_redirect"

class AliasHostRedirectTest < ActiveSupport::TestCase
  CANONICAL = "icons.example.org".freeze
  INNER_APP = ->(_env) { [ 200, { "content-type" => "text/plain" }, [ "app" ] ] }

  # The production arrangement: the redirect runs first, then host
  # authorization with only the canonical host allowed and /up excluded
  # (config/environments/production.rb).
  def stack(aliases: [ "www.icons.example.org" ])
    authorized = ActionDispatch::HostAuthorization.new(INNER_APP, [ CANONICAL ], exclude: ->(request) { request.path == "/up" })
    AliasHostRedirect.new(authorized, canonical_host: CANONICAL, aliases:)
  end

  # Like a real server, sends the URL's authority as the Host header.
  def get(app, url, method: "GET")
    Rack::MockRequest.new(app).request(method, url, "HTTP_HOST" => URI(url).authority)
  end

  test "an alias host is redirected to the canonical host, keeping path and query" do
    response = get(stack, "http://www.icons.example.org/icons/pokrov?month=5&x=%20y")

    assert_equal 301, response.status
    assert_equal "https://icons.example.org/icons/pokrov?month=5&x=%20y", response.location
  end

  test "an alias root and an https alias redirect too" do
    assert_equal "https://icons.example.org/", get(stack, "https://www.icons.example.org/").location
    assert_equal "https://icons.example.org/embed/icons/pokrov?map=1",
      get(stack, "https://WWW.Icons.Example.org:443/embed/icons/pokrov?map=1").location
  end

  test "non-GET requests to an alias keep their method with a 308" do
    response = get(stack, "https://www.icons.example.org/session", method: "POST")

    assert_equal 308, response.status
    assert_equal "https://icons.example.org/session", response.location
  end

  test "the redirect can never point at another host" do
    env = Rack::MockRequest.env_for("https://www.icons.example.org/", "HTTP_HOST" => "www.icons.example.org")
    env["PATH_INFO"] = "@evil.example/x"
    status, headers, _ = stack.call(env)

    assert_equal 301, status
    assert_equal "https://icons.example.org/@evil.example/x", headers["location"]
  end

  test "the canonical host is served, not redirected" do
    response = get(stack, "https://icons.example.org/icons?x=1")

    assert_equal 200, response.status
    assert_equal "app", response.body
  end

  test "unrelated hosts are still blocked by host authorization" do
    response = get(stack, "https://evil.example/icons")

    assert_equal 403, response.status
    assert_nil response.location
    assert_not_equal "app", response.body
  end

  test "a host that merely ends with an alias is not an alias" do
    assert_equal 403, get(stack, "https://evilwww.icons.example.org/").status
    assert_equal 403, get(stack, "https://www.icons.example.org.evil.example/").status
  end

  test "the health check answers on any host, aliases included" do
    assert_equal 200, get(stack, "http://10.0.0.5/up").status
    assert_equal 200, get(stack, "http://www.icons.example.org/up").status
  end

  test "parse_hosts drops blanks and normalizes case, whitespace, ports and trailing dots" do
    assert_equal [ "www.example.org", "example.net", "old.example.org" ],
      AliasHostRedirect.parse_hosts(" WWW.Example.org, ,example.net:443,, old.example.org. ,www.example.org")
    assert_equal [], AliasHostRedirect.parse_hosts(nil)
    assert_equal [], AliasHostRedirect.parse_hosts(" , ")
  end

  test "options_from_env is nil unless there are aliases besides APP_HOST" do
    assert_nil AliasHostRedirect.options_from_env({})
    assert_nil AliasHostRedirect.options_from_env("APP_HOST" => CANONICAL)
    assert_nil AliasHostRedirect.options_from_env("APP_HOST" => CANONICAL, "APP_HOST_ALIASES" => " ")
    assert_nil AliasHostRedirect.options_from_env("APP_HOST" => CANONICAL, "APP_HOST_ALIASES" => "Icons.Example.org")
    assert_nil AliasHostRedirect.options_from_env("APP_HOST_ALIASES" => "www.icons.example.org")

    assert_equal({ canonical_host: CANONICAL, aliases: [ "www.icons.example.org" ] },
      AliasHostRedirect.options_from_env("APP_HOST" => CANONICAL, "APP_HOST_ALIASES" => "www.icons.example.org, icons.example.org"))
  end

  test "with no aliases every request passes through" do
    app = stack(aliases: [])

    assert_equal 200, get(app, "https://icons.example.org/").status
    assert_equal 403, get(app, "https://www.icons.example.org/").status
  end
end
