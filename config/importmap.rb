# Pin npm packages by running ./bin/importmap
#
# Two entry points: "application" (every page of the site) and "embed" (the
# framed embed, only when it shows a map). `preload:` names the entry
# points whose pages get a modulepreload link for the pin.

pin "application", preload: "application"
pin "embed", preload: "embed"
pin "@hotwired/turbo-rails", to: "turbo.min.js", preload: "application"
pin "@hotwired/stimulus", to: "stimulus.min.js", preload: %w[application embed]
pin "@hotwired/stimulus-loading", to: "stimulus-loading.js", preload: "application"
pin_all_from "app/javascript/controllers", under: "controllers", preload: "application"

# Map library, imported dynamically by map_controller.js so that only pages
# with a map download it. vendor/javascript/maplibre-gl-worker.js is its web
# worker (not pinned); keep both files on the same version.
pin "maplibre-gl", preload: false # @6.21.0
