require_relative "../test_helpers/public_system_test_case"

# The journey map (map_controller.js, MapLibre) in a real browser: it loads
# under the strict CSP, plots what the privacy rule allows, and plays the
# journey. The basemap is a local stub (see PublicSystemTestCase).
class MapTest < PublicSystemTestCase
  # Holy Trinity's parish point is 41.234567, -74.345678 (fixtures); while
  # its visit is hidden none of this may reach the browser.
  SECRETS = [ "Holy Trinity", "Cathedral Avenue", "SECRET-SCHEDULE", "SECRET-NOTES", "41.23", "74.34" ].freeze

  setup do
    @icon = icons(:pokrov)
    @hidden = visits(:details_hidden)
    @hidden.update_columns(schedule: "SECRET-SCHEDULE", notes: "SECRET-NOTES")
    # The past visit is at Holy Trinity too, with its details public; move
    # it so that page-wide checks for the parish name mean something.
    visits(:past).update_columns(parish_id: parishes(:st_nicholas).id)
  end

  test "the icon page map loads every stop, and a hidden visit only at its city" do
    visit icon_path(@icon)
    assert_map_loaded

    features = map_source_features("visits")
    assert_equal 3, features.size
    stops = evaluate_script("#{MAP_CONTROLLER}.stops")
    assert_equal [ visits(:past).id, visits(:upcoming).id, @hidden.id ], stops.pluck("id")

    hidden_index = stops.index { |stop| stop["id"] == @hidden.id }
    hidden = features.find { |feature| feature.dig("properties", "index") == hidden_index }
    assert_equal [ -74.3, 41.2 ], hidden.dig("geometry", "coordinates")
    assert_equal "city", hidden.dig("properties", "precision")
    assert_equal "Riverton, NY, US", stops[hidden_index]["label"]

    # Everything the browser holds: the live DOM and the controller's data.
    browser_data = evaluate_script("document.documentElement.outerHTML") + stops.to_json + features.to_json
    SECRETS.each { |secret| assert_not_includes browser_data, secret }

    # Clicking the hidden stop opens a popup with what the list shows.
    click_map_at(-74.3, 41.2)
    within ".maplibregl-popup" do
      assert_text "Riverton, NY, US"
      assert_text "will be announced on"
      SECRETS.each { |secret| assert_no_text secret }
    end
    assert_equal [ VisitMap::BASEMAP_STYLE_URL ], external_requests.map(&:url)
    assert_clean_console
  end

  test "Play journey flies from stop to stop and can be stopped" do
    visit icon_path(@icon)
    assert_map_loaded

    click_on "Play journey"
    assert_button "Stop"
    assert_no_button "Play journey"
    assert_selector ".visit-map__marker"
    assert_selector ".visit-map__status", text: /\AStop 1 of 3: .+ · St\. Nicholas Orthodox Church, Springfield, FL, US\z/
    # The second stop comes after a pause and a flight across the map.
    assert_selector ".visit-map__status", text: /\AStop 2 of 3: /, wait: 15
    assert_selector ".maplibregl-popup", text: "St. Nicholas Orthodox Church"

    click_on "Stop"
    assert_button "Play journey"
    assert_no_selector ".visit-map__marker"
    assert_clean_console
  end

  test "with reduced motion the journey jumps to each stop and runs to the end" do
    emulate_reduced_motion do
      visit embed_icon_path(@icon, map: 1)
      assert_map_loaded

      click_on "Play journey"
      assert_selector ".visit-map__status", text: /\AStop 1 of 2: .+ · St\. Nicholas Orthodox Church, Springfield, FL, US\z/
      assert_selector ".visit-map__status", text: /\AStop 2 of 2: .+ · Riverton, NY, US\z/, wait: 10
      within(".maplibregl-popup") { assert_text "Parish and schedule to be announced." }
      assert_selector ".visit-map__status", text: "End of the journey.", wait: 10
      assert_button "Play journey"
      assert_no_selector ".visit-map__marker"
    end
    SECRETS.each { |secret| assert_not_includes page.html, secret }
    assert_clean_console
  end

  test "the journey plays in Russian, with Russian dates and MapLibre's controls in Russian" do
    emulate_reduced_motion do
      visit icon_path(@icon, locale: "ru")
      assert_selector "section[data-controller=map]:not([hidden]) canvas.maplibregl-canvas", wait: MAP_LOAD_TIMEOUT
      assert_button "Показать путь", wait: MAP_LOAD_TIMEOUT

      assert_selector ".maplibregl-ctrl-zoom-in[title='Приблизить']"
      assert_selector ".maplibregl-ctrl-attrib", text: "© участники OpenStreetMap"

      click_on "Показать путь"
      assert_button "Остановить"
      assert_selector ".visit-map__status", text: /\AОстановка 1 из 3: \d[^·]* [а-я]+ \d{4} · St\. Nicholas Orthodox Church, Springfield, FL, US\z/
      assert_selector ".visit-map__status", text: /\AОстановка 3 из 3: .+ · Riverton, NY, US\z/, wait: 15
      within(".maplibregl-popup") { assert_text "Принимающий приход и расписание будут объявлены" }
      assert_selector ".visit-map__status", text: "Путь пройден до конца.", wait: 10
      assert_button "Показать путь"
    end
    SECRETS.each { |secret| assert_not_includes page.html, secret }
    assert_clean_console
  end

  test "arriving from another page through Turbo still loads the map" do
    # The map needs the icon page's own CSP (connect-src for the basemap),
    # so the page asks Turbo for a full load.
    visit root_path
    click_on @icon.name
    assert_selector "h1", text: @icon.name
    assert_map_loaded
    assert_clean_console
  end

  test "without WebGL 2 the map stays hidden and the visit list still shows" do
    without_webgl2 do
      visit icon_path(@icon)
      assert_selector "#upcoming-heading"
      # It gives up with a warning (before the fix: an uncaught error).
      wait_until(message: "the map neither gave up nor failed") do
        console_entries.any? { |entry| entry.level == "SEVERE" || entry.message.include?("Map unavailable") }
      end
      assert_selector "section[data-controller=map]", visible: :hidden
      assert_no_selector "section[data-controller=map]"
      assert_selector "li#visit_#{visits(:upcoming).id}", text: "St. Nicholas Orthodox Church"
      assert_empty console_errors
    end
  end

  private

  # The icon page's map controller (the site's Stimulus application is
  # window.Stimulus; the embed does not expose one).
  MAP_CONTROLLER = "Stimulus.getControllerForElementAndIdentifier(document.querySelector('[data-controller=map]'), 'map')".freeze

  # The GeoJSON features MapLibre holds for a source, once it is idle.
  def map_source_features(source)
    evaluate_async_script(<<~JS, source)
      const [source, done] = arguments
      const map = #{MAP_CONTROLLER}.map
      const read = () => map.getSource(source).getData().then((data) => done(data.features))
      map.loaded() ? read() : map.once("idle", read)
    JS
  end

  # Clicks the map canvas where this point is drawn.
  def click_map_at(longitude, latitude)
    x, y, width, height = evaluate_async_script(<<~JS, longitude, latitude)
      const [longitude, latitude, done] = arguments
      const map = #{MAP_CONTROLLER}.map
      const report = () => {
        const point = map.project([longitude, latitude])
        const canvas = map.getCanvas().getBoundingClientRect()
        done([point.x, point.y, canvas.width, canvas.height])
      }
      map.loaded() ? report() : map.once("idle", report)
    JS
    canvas = find("canvas.maplibregl-canvas")
    page.driver.browser.action.move_to(canvas.native, (x - width / 2).round, (y - height / 2).round).click.perform
  end

  # Makes canvas.getContext("webgl2") fail on every page loaded in the block,
  # as in a browser without WebGL 2.
  def without_webgl2
    script = page.driver.browser.execute_cdp("Page.addScriptToEvaluateOnNewDocument", source: <<~JS)
      const getContext = HTMLCanvasElement.prototype.getContext
      HTMLCanvasElement.prototype.getContext = function (type, ...rest) {
        return type === "webgl2" ? null : getContext.call(this, type, ...rest)
      }
    JS
    yield
  ensure
    page.driver.browser.execute_cdp("Page.removeScriptToEvaluateOnNewDocument", identifier: script["identifier"]) if script
  end
end
