# Pages that show a visit map (MapLibre GL JS drawing OpenFreeMap vector
# tiles) need a few extra Content Security Policy sources. Only those pages
# get them; every other page keeps the strict default policy.
#
# - connect-src: the basemap style, TileJSON, vector tiles, glyphs and
#   sprites all come from one origin, fetched by MapLibre.
# - worker-src 'self': MapLibre's module worker (vendored, same origin).
#   With `opaque_origin_workers: true` (the embed) also data:, because in an
#   iframe sandboxed without allow-same-origin the document has an opaque
#   origin and MapLibre can only start its worker from a data: URL.
module VisitMap
  extend ActiveSupport::Concern

  BASEMAP_ORIGIN = "https://tiles.openfreemap.org".freeze
  BASEMAP_STYLE_URL = "#{BASEMAP_ORIGIN}/styles/positron".freeze

  class_methods do
    # The block, if given, decides per request whether the page shows a map.
    def allow_visit_map(opaque_origin_workers: false, **options, &condition)
      content_security_policy(**options) do |policy|
        next if condition && !instance_exec(&condition)
        policy.connect_src :self, BASEMAP_ORIGIN
        policy.worker_src(*[ :self, (:data if opaque_origin_workers) ].compact)
      end
    end
  end
end
