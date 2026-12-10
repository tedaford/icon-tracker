require "test_helper"
require_relative "../test_helpers/env_test_helper"

class SecurityHeadersTest < ActionDispatch::IntegrationTest
  def csp = response.headers["Content-Security-Policy"]

  def directive(name)
    csp.split(";").map(&:strip).find { |d| d.start_with?("#{name} ") }
  end

  test "ordinary pages refuse to be framed" do
    [ root_path, icon_path(icons(:pokrov)), icons_path(format: :json), new_session_path ].each do |path|
      get path
      assert_response :success
      assert_equal "frame-ancestors 'none'", directive("frame-ancestors"), path
      assert_equal "DENY", response.headers["X-Frame-Options"], path
    end
  end

  test "management pages refuse to be framed" do
    sign_in_as users(:admin)
    [ manage_root_path, manage_visits_path, edit_manage_icon_path(icons(:pokrov)) ].each do |path|
      get path
      assert_response :success
      assert_equal "frame-ancestors 'none'", directive("frame-ancestors"), path
      assert_equal "DENY", response.headers["X-Frame-Options"], path
      assert_nil response.headers["Access-Control-Allow-Origin"], path
    end
  end

  test "embed pages may be framed by any site" do
    get embed_icon_path(icons(:pokrov))
    assert_response :success
    assert_equal "frame-ancestors *", directive("frame-ancestors")
    assert_nil response.headers["X-Frame-Options"]
    assert_equal "default-src 'self'", directive("default-src"), "the rest of the policy still applies"
  end

  test "the policy is strict" do
    get root_path
    assert_equal "default-src 'self'", directive("default-src")
    assert_equal "base-uri 'self'", directive("base-uri")
    assert_equal "form-action 'self'", directive("form-action")
    assert_equal "img-src 'self' data:", directive("img-src")
    assert_equal "object-src 'none'", directive("object-src")
    assert_match(/\Ascript-src 'self' 'nonce-[A-Za-z0-9+\/=]+'\z/, directive("script-src"))
    assert_no_match(/unsafe-inline|unsafe-eval/, csp)
    assert_no_match(/challenges\.cloudflare\.com/, csp)
  end

  test "each response gets its own nonce, and inline scripts carry it" do
    get embed_icon_path(icons(:pokrov))
    nonce = directive("script-src")[/'nonce-([^']+)'/, 1]
    assert_select "script[nonce=?]", nonce
    assert_select "script:not([nonce])", count: 0

    get embed_icon_path(icons(:pokrov))
    assert_not_equal nonce, directive("script-src")[/'nonce-([^']+)'/, 1]
  end

  test "Turnstile is allowed only when a site key is configured" do
    with_env("TURNSTILE_SITE_KEY" => "site-key") do
      get root_path
      assert_equal "script-src 'self' https://challenges.cloudflare.com", directive("script-src").sub(/ 'nonce-[^']+'/, "")
      assert_equal "frame-src 'self' https://challenges.cloudflare.com", directive("frame-src")
    end
  end

  test "the embed helper script can be loaded cross-origin for SRI" do
    get "/embed/v1.js"
    assert_response :success
    assert_equal "*", response.headers["Access-Control-Allow-Origin"]
  end

  test "CORS is allowed only on the JSON endpoints" do
    get icons_path(format: :json)
    assert_equal "*", response.headers["Access-Control-Allow-Origin"]

    get icon_path(icons(:pokrov), format: :json)
    assert_equal "*", response.headers["Access-Control-Allow-Origin"]

    [ root_path, icon_path(icons(:pokrov)), embed_icon_path(icons(:pokrov)), new_session_path ].each do |path|
      get path
      assert_nil response.headers["Access-Control-Allow-Origin"], path
    end

    post icon_testimonies_path(icons(:pokrov)), params: { testimony: { body: "x" } }, as: :json
    assert_nil response.headers["Access-Control-Allow-Origin"]
  end
end
