require "application_system_test_case"
require_relative "browser_devtools"
require_relative "embed_host_server"

# Browser tests of the public pages' JavaScript: the visit map, the embed and
# the testimony form. On top of ApplicationSystemTestCase:
#
# - The browser never reaches the internet (BrowserDevTools). The
#   OpenFreeMap basemap style is answered with BASEMAP_STYLE, a background
#   layer and no sources, so MapLibre needs no tiles, glyphs or sprites but
#   still goes through its real style loading and reaches its "load" event.
#   Any other external request is blocked and fails the test.
# - Console messages accumulate per test (console_entries), starting empty,
#   and include those of cross-origin iframes, which chromedriver's browser
#   log does not show.
class PublicSystemTestCase < ApplicationSystemTestCase
  BASEMAP_STYLE = {
    version: 8, name: "Offline test basemap", sources: {},
    layers: [ { id: "background", type: "background", paint: { "background-color": "#f2efe9" } } ]
  }.to_json.freeze

  setup do
    page.driver.browser.logs.get(:browser) # drop anything left from before this test
    @console_entries = []
    @devtools = BrowserDevTools.new(page.driver.browser)
    @devtools.stub(VisitMap::BASEMAP_STYLE_URL, body: BASEMAP_STYLE, content_type: "application/json")
  end

  # Runs after Capybara has reset the session (the page is blank by now).
  teardown do
    if @devtools
      @devtools.close
      unexpected = @devtools.requests.reject(&:stubbed).map(&:url)
      assert_empty unexpected, "the browser tried to reach the internet"
    end
  end

  private

  # Every console message of this test so far, oldest first.
  def console_entries
    @console_entries.concat(page.driver.browser.logs.get(:browser), @devtools.new_frame_console_messages)
  end

  def console_errors
    console_entries.select { |entry| entry.level == "SEVERE" }.map(&:message)
  end

  # No errors (uncaught exceptions, failed loads, CSP violations) and no
  # warnings from the map controller or MapLibre.
  def assert_clean_console
    assert_empty console_errors, "console errors"
    map_warnings = console_entries.select { |entry| entry.level == "WARNING" && entry.message.match?(/map|maplibre/i) }
    assert_empty map_warnings.map(&:message), "map warnings in the console"
  end

  def external_requests
    @devtools.requests
  end

  # Waits (polling, up to the timeout) until the block returns truthy.
  def wait_until(timeout: Capybara.default_max_wait_time, message: nil, &condition)
    Selenium::WebDriver::Wait.new(timeout:, interval: 0.05, message:).until(&condition)
  end

  # MapLibre only reaches "load" once the style is in and the worker runs,
  # and the controller unhides "Play journey" only then (with two or more
  # stops). An empty box, a hidden map or an error all fail this.
  MAP_LOAD_TIMEOUT = 15

  def assert_map_loaded(play: "Play journey")
    assert_selector "section[data-controller=map]:not([hidden]) canvas.maplibregl-canvas", wait: MAP_LOAD_TIMEOUT
    assert_button play, wait: MAP_LOAD_TIMEOUT
  end

  # prefers-reduced-motion: the journey jumps between stops instead of flying.
  def emulate_reduced_motion
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-reduced-motion", value: "reduce" } ])
    yield
  ensure
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [])
  end
end
