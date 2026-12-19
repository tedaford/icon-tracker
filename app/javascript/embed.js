// Entry point for the framed embed, loaded only when the embed shows a map.
// Just Stimulus and the map controller: no Turbo, nothing else.
import { Application } from "@hotwired/stimulus"
import MapController from "controllers/map_controller"

const application = Application.start()
application.register("map", MapController)
