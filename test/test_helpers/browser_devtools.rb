require "net/http"

# A DevTools (CDP) connection to the whole browser, for what Selenium's log
# and chromedriver cannot do on their own:
#
# 1. Keep the browser off the internet. Chrome pauses every https:// request
#    through the Fetch domain (the app under test is plain http on
#    localhost, so its own requests pass untouched). A request for a stubbed
#    URL gets the canned response; any other fails as blocked by the client.
#    Every paused request is recorded.
# 2. Read the console of cross-origin iframes. Those run in their own
#    renderer process (site isolation) and chromedriver's browser log never
#    sees them, so it attaches to each iframe target and collects its errors,
#    warnings, uncaught exceptions and CSP violations.
#
# Being attached to the browser target rather than one tab, it also pauses
# requests from out-of-process iframes (the embed in a host page). Selenium's own
# interception needs the selenium-devtools gem; this uses only
# selenium-webdriver's WebSocketConnection and raw CDP commands.
class BrowserDevTools
  Request = Data.define(:url, :resource_type, :stubbed)
  ConsoleMessage = Data.define(:level, :message)

  def initialize(driver)
    address = driver.capabilities["goog:chromeOptions"].fetch("debuggerAddress")
    version = JSON.parse(Net::HTTP.get(URI("http://#{address}/json/version")))
    @started_at = Time.now.to_f * 1000
    @stubs = {}
    @requests = Queue.new
    @frame_console = Queue.new
    @connection = Selenium::WebDriver::WebSocketConnection.new(url: version.fetch("webSocketDebuggerUrl"))

    @connection.add_callback("Fetch.requestPaused") { |params| answer(params) }
    command "Fetch.enable", patterns: [ { urlPattern: "https://*" } ]

    @connection.add_callback("Target.targetCreated") { |params| watch_frame(params["targetInfo"]) }
    @connection.add_callback("Runtime.consoleAPICalled") { |params| record_console_call(params) }
    @connection.add_callback("Runtime.exceptionThrown") { |params| record_exception(params) }
    @connection.add_callback("Log.entryAdded") { |params| record_log_entry(params["entry"]) }
    command "Target.setDiscoverTargets", discover: true, filter: [ { type: "iframe" } ]
  end

  # Answers requests for exactly this URL, readable by any origin (also the
  # opaque origin of a sandboxed iframe).
  def stub(url, body:, content_type:)
    @stubs[url] = { body:, content_type: }
  end

  # Every request paused so far.
  def requests = (@seen_requests ||= []).concat(drain(@requests))

  # Console messages from cross-origin iframes since the last call, at
  # chromedriver's levels ("SEVERE", "WARNING", "INFO").
  def new_frame_console_messages = drain(@frame_console)

  def close
    @connection.close
  end

  private

  def command(method, session_id: nil, **params)
    payload = { method:, params: }
    payload[:sessionId] = session_id if session_id
    response = @connection.send_cmd(**payload)
    raise "CDP #{method} failed: #{response["error"]}" if response["error"]
    response
  end

  def drain(queue)
    list = []
    list << queue.pop until queue.empty?
    list
  end

  def answer(params)
    url = params.dig("request", "url")
    stub = @stubs[url]
    @requests << Request.new(url:, resource_type: params["resourceType"], stubbed: !stub.nil?)
    if stub
      command "Fetch.fulfillRequest", requestId: params["requestId"], responseCode: 200,
        responseHeaders: [ { name: "Content-Type", value: stub[:content_type] },
                           { name: "Access-Control-Allow-Origin", value: "*" } ],
        body: Base64.strict_encode64(stub[:body])
    else
      command "Fetch.failRequest", requestId: params["requestId"], errorReason: "BlockedByClient"
    end
  end

  # Runtime.enable and Log.enable report what was logged before they were
  # called as well, so attaching just after the frame starts loses nothing.
  # They can also replay messages of an earlier test's frame that ran in the
  # same renderer process, hence the timestamps in record.
  def watch_frame(target)
    return unless target["type"] == "iframe"
    session_id = command("Target.attachToTarget", targetId: target["targetId"], flatten: true).dig("result", "sessionId")
    command "Runtime.enable", session_id: session_id
    command "Log.enable", session_id: session_id
  end

  LEVELS = { "error" => "SEVERE", "assert" => "SEVERE", "warning" => "WARNING", "warn" => "WARNING" }.freeze

  def record_console_call(params)
    text = params["args"].map { |arg| arg["value"] || arg["description"] || arg["type"] }.join(" ")
    record(params["type"], text, params["timestamp"])
  end

  def record_exception(params)
    details = params["exceptionDetails"]
    record("error", "Uncaught #{details.dig("exception", "description") || details["text"]}", params["timestamp"])
  end

  def record_log_entry(entry)
    record(entry["level"], "#{entry["source"]} - #{entry["url"]} #{entry["text"]}".squish, entry["timestamp"])
  end

  # Timestamps are milliseconds since the epoch.
  def record(type, text, timestamp)
    return if timestamp && timestamp < @started_at
    @frame_console << ConsoleMessage.new(level: LEVELS.fetch(type, "INFO"), message: "[frame] #{text}")
  end
end
