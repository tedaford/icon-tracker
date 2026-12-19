# A stand-in for a parish website that embeds the schedule: a tiny Rack app
# on http://127.0.0.1:<port>, a different origin (and site) from the app
# under test, which the browser reaches as http://localhost:<port>. Tests
# publish a page with EmbedHostServer.page(html) and visit the URL it
# returns. One server per test process, started on first use.
class EmbedHostServer
  def self.page(html) = (@instance ||= new).page(html)

  def initialize
    @pages = {}
    @server = Capybara::Server.new(self, host: "127.0.0.1", port: nil).boot
  end

  def page(html)
    path = "/parish/#{SecureRandom.hex(8)}"
    @pages[path] = html
    "http://127.0.0.1:#{@server.port}#{path}"
  end

  def call(env)
    html = @pages[env["PATH_INFO"]]
    return [ 404, { "content-type" => "text/plain" }, [ "Not found" ] ] unless html
    [ 200, { "content-type" => "text/html; charset=utf-8" }, [ html ] ]
  end
end
