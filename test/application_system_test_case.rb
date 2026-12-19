require "test_helper"
require_relative "test_helpers/capybara_chrome_reset_patch"

# Browser tests: headless Chrome through Selenium. When no Chrome is
# installed, Selenium Manager downloads Chrome for Testing and its driver
# into ~/.cache/selenium on first run.
#
# The browser talks to the app as http://localhost:<port>: passkeys are bound
# to an origin with a host name (WebAuthn rejects IP addresses), and the
# relying party ID outside production is "localhost".
class ApplicationSystemTestCase < ActionDispatch::SystemTestCase
  driven_by :selenium, using: :headless_chrome, screen_size: [ 1280, 900 ] do |options|
    options.add_argument("--no-sandbox")
    options.add_argument("--disable-dev-shm-usage")
    # The tests expect English unless they ask for Russian (?locale=ru);
    # pin the browser's Accept-Language whatever the machine's locale.
    options.add_argument("--lang=en-US")
    # WebGL 2 in software: MapLibre needs it, headless Chrome has none by
    # default, and CI machines have no GPU.
    options.add_argument("--use-angle=swiftshader")
    options.add_argument("--enable-unsafe-swiftshader")
    # Lets tests read the browser console (see browser_console_errors).
    options.add_option("goog:loggingPrefs", { browser: "ALL" })
  end

  Capybara.server_host = "127.0.0.1"
  Capybara.app_host = "http://localhost"
  Capybara.always_include_port = true

  setup do
    @webauthn_origins = WebAuthn.configuration.allowed_origins
    WebAuthn.configuration.allowed_origins = [ "http://localhost:#{Capybara.current_session.server.port}" ]
    # The browser is reused between tests; drop console messages left by
    # the previous one so browser_console_errors only sees this test's.
    browser_console_errors
  end

  teardown do
    @virtual_authenticators&.each(&:remove!)
    WebAuthn.configuration.allowed_origins = @webauthn_origins
  end

  private

  # A platform authenticator (like a phone's or laptop's passkey store) in
  # the browser, via the WebDriver virtual authenticator API. With
  # user_consenting: false every ceremony fails as if the person cancelled.
  def add_virtual_authenticator(user_consenting: true)
    options = Selenium::WebDriver::VirtualAuthenticatorOptions.new(
      protocol: :ctap2, transport: :internal, resident_key: true,
      user_verification: true, user_verified: true, user_consenting:
    )
    authenticator = page.driver.browser.add_virtual_authenticator(options)
    (@virtual_authenticators ||= []) << authenticator
    authenticator
  end

  # Console messages at SEVERE level (uncaught errors, failed loads, CSP
  # violations) since the last call.
  def browser_console_errors
    page.driver.browser.logs.get(:browser).select { |entry| entry.level == "SEVERE" }.map(&:message)
  end
end
