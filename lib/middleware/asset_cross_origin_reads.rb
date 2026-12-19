# Lets any origin read the compiled assets in development and test, as
# production already does.
#
# In production the assets are files under public/assets, served by
# ActionDispatch::Static with config.public_file_server.headers, which
# include "access-control-allow-origin: *"
# (config/initializers/content_security_policy.rb). In development and test
# Propshaft serves them itself, without that header. An embed with a map in
# an iframe sandboxed without allow-same-origin (the recommended snippet)
# has an opaque origin, so its module scripts are fetched in CORS mode and
# were refused there: the map never appeared outside production.
#
# Only installed while Propshaft's own asset server is on.
class AssetCrossOriginReads
  def initialize(app, prefix:)
    @app = app
    @prefix = prefix.end_with?("/") ? prefix : "#{prefix}/"
  end

  def call(env)
    status, headers, body = @app.call(env)
    headers["access-control-allow-origin"] ||= "*" if env["PATH_INFO"].to_s.start_with?(@prefix)
    [ status, headers, body ]
  end
end
