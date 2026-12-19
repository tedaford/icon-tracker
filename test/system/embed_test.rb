require_relative "../test_helpers/public_system_test_case"

# The embed in a real cross-origin host page, the way a parish uses it: the
# host is http://127.0.0.1:<port> (EmbedHostServer), the app is
# http://localhost:<port>. The snippets come from IconsHelper, the same code
# the icon page's "Embed this" section offers for copying.
class EmbedTest < PublicSystemTestCase
  setup do
    @icon = icons(:pokrov)
  end

  test "the auto-height snippet's helper resizes the frame to its content" do
    visit host_page(auto_height_snippet)
    frame = find("iframe[data-icon-tracker]")
    assert_equal "480", frame[:height]

    content_height = within_frame(frame) do
      assert_text "St. Nicholas Orthodox Church"
      evaluate_script("Math.ceil(document.documentElement.getBoundingClientRect().height)")
    end
    refute_equal 480, content_height, "the content must differ from the initial height for this test to mean anything"

    wait_until(message: "the frame was not resized") { frame_style_height(frame) == "#{content_height}px" }
    assert_equal content_height, evaluate_script("Math.round(arguments[0].getBoundingClientRect().height)", frame)
    assert_includes host_log["heights"], content_height
    assert_clean_console
  end

  test "the helper still resizes the frame when the host loads it after the frame" do
    snippet = auto_height_snippet
    helper_tag = snippet[%r{<script\b[^>]*/embed/v1\.js[^>]*></script>}] or flunk "no helper script in the snippet"
    visit host_page(snippet.sub(helper_tag, ""))
    frame = find("iframe[data-icon-tracker]")
    within_frame(frame) { assert_text "St. Nicholas Orthodox Church" }
    wait_until(message: "the frame never posted its height") { host_log["heights"].any? }

    # Like a site builder that injects page scripts late: the frame has
    # already said its height once, before anyone was listening.
    execute_script(<<~JS, helper_tag)
      var template = document.createElement("template");
      template.innerHTML = arguments[0];
      var script = document.createElement("script");
      for (var attribute of template.content.querySelector("script").attributes) script.setAttribute(attribute.name, attribute.value);
      document.body.appendChild(script);
    JS

    wait_until(timeout: 8, message: "the late helper never resized the frame") { frame_style_height(frame).end_with?("px") }
    assert_not_equal 480, evaluate_script("Math.round(arguments[0].getBoundingClientRect().height)", frame)
    assert_clean_console
  end

  test "the plain snippet renders without any script on the host and keeps its height" do
    visit host_page(plain_snippet)
    frame = find("iframe[src*='/embed/icons/pokrov']")
    within_frame(frame) { assert_text "St. Nicholas Orthodox Church" }

    # The embed still posts its height; nothing on the host acts on it.
    wait_until { host_log["heights"].any? }
    assert_equal "", frame_style_height(frame)
    assert_equal 480, evaluate_script("Math.round(arguments[0].getBoundingClientRect().height)", frame)
    assert_clean_console
  end

  test "a tampered integrity hash stops the helper from running" do
    wrong = "sha384-#{Digest::SHA384.base64digest("not the released v1.js")}"
    visit host_page(auto_height_snippet.sub(IconsHelper.embed_script_integrity, wrong))
    frame = find("iframe[data-icon-tracker]")
    within_frame(frame) { assert_text "St. Nicholas Orthodox Church" }

    wait_until { host_log["scriptErrors"] == 1 && host_log["heights"].any? }
    assert_equal "", frame_style_height(frame), "the blocked helper must not resize the frame"
    errors = console_errors
    assert_equal 1, errors.size, errors.inspect
    assert_match(/integrity/i, errors.first)
  end

  test "a page other than the embed is refused inside a frame" do
    visit host_page(<<~HTML)
      <iframe id="icon-page" src="#{app_url(icon_path(@icon))}" width="600" height="400"></iframe>
      <iframe id="embed" src="#{app_url(embed_icon_path(@icon))}" width="600" height="400"></iframe>
    HTML
    within_frame(find("#embed")) { assert_text "St. Nicholas Orthodox Church" }
    wait_until { console_errors.any? }
    assert_equal 1, console_errors.size, console_errors.inspect
    assert_match(/Framing 'http:\/\/localhost:\d+\/' violates the following Content Security Policy directive: "frame-ancestors 'none'"/, console_errors.first)
    within_frame(find("#icon-page")) do
      assert_no_text @icon.name
      assert_no_selector "h1"
    end
  end

  test "the map embed works inside the frame without allow-same-origin (plain snippet)" do
    # An opaque origin: module scripts load in CORS mode and MapLibre starts
    # its worker from a data: URL (worker-src data: on the embed only).
    visit host_page(plain_snippet(map: true))
    within_frame(find("iframe[src*='?map=1']")) do
      assert_map_loaded
      play_first_stop
    end
    assert_equal [ VisitMap::BASEMAP_STYLE_URL ], external_requests.map(&:url)
    assert_clean_console
  end

  test "the map embed works inside the frame with allow-same-origin, and the frame grows to fit it" do
    visit host_page(auto_height_snippet(map: true))
    frame = find("iframe[data-icon-tracker]")
    content_height = within_frame(frame) do
      assert_map_loaded
      play_first_stop
      evaluate_script("Math.ceil(document.documentElement.getBoundingClientRect().height)")
    end
    assert_operator content_height, :>, 480
    wait_until(message: "the frame was not resized") { frame_style_height(frame) == "#{content_height}px" }
    assert_equal [ VisitMap::BASEMAP_STYLE_URL ], external_requests.map(&:url)
    assert_clean_console
  end

  test "a snippet with a chosen language shows the embed in it, whatever the visitor's browser" do
    visit host_page(plain_snippet(locale: :ru))
    frame = find("iframe[src$='/embed/icons/pokrov?locale=ru']")
    assert_equal "Предстоящие посещения: Pokrov Icon of the Theotokos", frame[:title]
    within_frame(frame) do
      assert_text "St. Nicholas Orthodox Church"
      assert_selector ".badge--confirmed", text: "Подтверждено"
      assert_selector "a[target=_blank][href$='/icons/pokrov?locale=ru']", text: "Полное расписание, история и свидетельства"
    end
    assert_clean_console
  end

  # Guards the other tests: chromedriver's log does not include
  # out-of-process iframes, so BrowserDevTools collects their console.
  test "console errors inside a cross-origin frame are seen" do
    visit host_page(plain_snippet)
    within_frame(find("iframe")) do
      assert_text "St. Nicholas Orthodox Church"
      execute_script("console.error('error inside the frame')")
    end
    wait_until { console_errors.any? }
    assert_equal [ "[frame] error inside the frame" ], console_errors
  end

  private

  def play_first_stop
    click_on "Play journey"
    assert_button "Stop"
    assert_selector ".visit-map__status", text: /\AStop 1 of 2: .+ · St\. Nicholas Orthodox Church, Springfield, FL, US\z/
    click_on "Stop"
    assert_button "Play journey"
  end

  def app_url(path) = "http://localhost:#{Capybara.current_session.server.port}#{path}"

  def snippet_renderer
    ApplicationController.renderer.new(http_host: "localhost:#{Capybara.current_session.server.port}", https: false)
  end

  def auto_height_snippet(map: false)
    html = snippet_renderer.render(inline: "<%== embed_auto_height_snippet(icon) %>", locals: { icon: @icon })
    map ? with_map(html) : html
  end

  def plain_snippet(map: false, locale: nil)
    html = snippet_renderer.render(inline: "<%== embed_iframe_snippet(icon, locale:) %>", locals: { icon: @icon, locale: })
    map ? with_map(html) : html
  end

  # docs/embedding.md: add ?map=1 to the embed URL.
  def with_map(snippet) = snippet.sub(%r{(/embed/icons/[\w-]+)"}, '\1?map=1"')

  # The parish page. Its own script (the host is not the app, so no CSP)
  # records what the host window sees: height messages and script load
  # failures, such as the helper blocked by Subresource Integrity.
  def host_page(snippet)
    EmbedHostServer.page(<<~HTML)
      <!DOCTYPE html>
      <html lang="en">
        <head>
          <meta charset="utf-8">
          <title>St. Example Parish</title>
          <link rel="icon" href="data:,">
          <script>
            window.hostLog = { heights: [], scriptErrors: 0 };
            addEventListener("message", function (event) {
              if (event.data && event.data.type === "icon-tracker:height") hostLog.heights.push(event.data.height);
            });
            addEventListener("error", function (event) {
              if (event.target instanceof HTMLScriptElement) hostLog.scriptErrors++;
            }, true);
          </script>
        </head>
        <body>
          <h1>St. Example Parish</h1>
          #{snippet}
        </body>
      </html>
    HTML
  end

  def host_log = evaluate_script("window.hostLog")

  def frame_style_height(frame) = evaluate_script("arguments[0].style.height", frame)
end
