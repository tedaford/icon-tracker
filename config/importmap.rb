# Pin npm packages by running ./bin/importmap

pin "application"
pin "@hotwired/turbo-rails", to: "turbo.min.js"
pin "@hotwired/stimulus", to: "stimulus.min.js"
pin "@hotwired/stimulus-loading", to: "stimulus-loading.js"
pin_all_from "app/javascript/controllers", under: "controllers"

# Map library, imported dynamically by map_controller.js so that only pages
# with a map download it. vendor/javascript/maplibre-gl-worker.js is its web
# worker (not pinned); keep both files on the same version.
pin "maplibre-gl", preload: false # @6.21.0
