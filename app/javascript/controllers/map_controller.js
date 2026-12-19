import { Controller } from "@hotwired/stimulus"

// Map of an icon's public visits (icon page and embed), drawn with the
// vendored MapLibre GL JS on OpenFreeMap vector tiles.
//
// The stops value is the icon's journey (IconSerializer#journey), oldest
// first, each with a `point` that already obeys the privacy rule:
// precision "parish" once details are public, "city" before.
//
// - Past stops are joined by a solid route line; current and upcoming
//   stops continue it as a dashed line. Confirmed and tentative stops have
//   different colours; city-only points are hollow inside a faint halo.
// - Clicking a stop opens a popup with a copy of the stop's entry in the
//   visit list on the same page (server-rendered, so the privacy rule is
//   applied in one place). Without a list entry it shows the stop's label.
// - "Play journey" moves a marker from stop to stop with the camera
//   following. With prefers-reduced-motion it jumps between stops instead
//   of flying. Every stop is announced in a live region.
//
// MapLibre (about 300 kB gzipped, plus its worker) is imported only when a
// map is on the page.
//
// Its text comes from the page in the interface language (the messages
// value, js.map in config/locales/public.*.yml); MESSAGES are the English
// fallbacks.

const COLORS = { past: "#5b534c", confirmed: "#8a1c2b", tentative: "#a8843a" }
// The basemap's own line ("OpenFreeMap © OpenMapTiles Data from
// OpenStreetMap") comes with its TileJSON; ODbL also wants the contributors
// credited, so add that explicitly.
const ATTRIBUTION_URL = "https://www.openstreetmap.org/copyright"
const STOP_ZOOM = 6
const FIT_MAX_ZOOM = 7
const FIT_PADDING = 48
const PAUSE_MS = 1400
const REDUCED_PAUSE_MS = 2500

const MESSAGES = {
  play: "Play journey",
  stop: "Stop",
  stop_of: "Stop %{index} of %{total}: %{description}",
  end: "End of the journey.",
  attribution: "© OpenStreetMap contributors"
}
// MapLibre's own interface text (its `locale` option), by our message key.
// Where the page gives none, MapLibre's English stays.
const MAPLIBRE_TEXT = {
  "Map.Title": "map_title",
  "Marker.Title": "marker_title",
  "NavigationControl.ZoomIn": "zoom_in",
  "NavigationControl.ZoomOut": "zoom_out",
  "Popup.Close": "close_popup",
  "AttributionControl.ToggleAttribution": "toggle_attribution",
  "AttributionControl.MapFeedback": "map_feedback",
  "CooperativeGesturesHandler.WindowsHelpText": "ctrl_scroll",
  "CooperativeGesturesHandler.MacHelpText": "cmd_scroll",
  "CooperativeGesturesHandler.MobileHelpText": "two_fingers"
}

export default class extends Controller {
  static targets = ["canvas", "play", "status"]
  static values = { stops: Array, styleUrl: String, workerUrl: String, messages: Object }

  async connect() {
    this.stops = this.stopsValue.filter((stop) => stop.point)
    if (this.stops.length === 0) return
    // Rendered hidden, so nothing shows where scripts cannot run.
    this.element.hidden = false

    let maplibregl
    try {
      maplibregl = await import("maplibre-gl")
    } catch (error) {
      this.fail(error)
      return
    }
    if (!this.element.isConnected) return

    this.maplibregl = maplibregl
    maplibregl.setWorkerUrl(new URL(this.workerUrlValue, document.baseURI).href)

    try {
      this.map = new maplibregl.Map({
        container: this.canvasTarget,
        style: this.styleUrlValue,
        bounds: this.bounds(),
        fitBoundsOptions: { padding: FIT_PADDING, maxZoom: FIT_MAX_ZOOM },
        attributionControl: { compact: false, customAttribution: this.attribution() },
        locale: this.maplibreLocale(),
        cooperativeGestures: this.isFramed(),
        dragRotate: false,
        pitchWithRotate: false
      })
    } catch (error) {
      // MapLibre throws here when the browser has no WebGL 2.
      this.fail(error)
      return
    }
    this.map.addControl(new maplibregl.NavigationControl({ showCompass: false }), "top-right")
    this.map.touchZoomRotate.disableRotation()
    // A missing worker or basemap style leaves an empty box: hide the map
    // (the list still has everything). Later tile errors are only logged.
    this.map.on("error", (event) => {
      if (!this.loaded && (!this.map.isStyleLoaded() || /worker/i.test(event.error?.message))) this.fail(event.error)
      else console.warn("Map:", event.error?.message || event)
    })
    this.map.on("load", () => {
      this.loaded = true
      this.localizeLabels()
      this.draw()
    })
  }

  // Place names in the page's language where the map data has them
  // (OpenStreetMap's name:ru, for example), otherwise as the basemap style
  // shows them. Street names are left alone.
  localizeLabels() {
    const language = document.documentElement.lang
    if (!language || language === "en") return

    for (const layer of this.map.getStyle().layers) {
      if (layer.type !== "symbol" || layer.id.startsWith("highway")) continue
      const field = this.map.getLayoutProperty(layer.id, "text-field")
      if (!Array.isArray(field)) continue
      this.map.setLayoutProperty(layer.id, "text-field", [ "coalesce", [ "get", `name:${language}` ], field ])
    }
  }

  disconnect() {
    this.playing = false
    clearTimeout(this.timer)
    this.map?.remove()
    this.map = null
  }

  // ---------- Drawing ----------

  draw() {
    const past = this.stops.filter((stop) => stop.timing === "past")
    const ahead = this.stops.filter((stop) => stop.timing !== "past")
    const lastPast = past.at(-1)

    this.map.addSource("visits", { type: "geojson", data: this.pointsGeoJSON() })
    this.map.addSource("route-past", { type: "geojson", data: this.lineGeoJSON(past) })
    this.map.addSource("route-ahead", { type: "geojson", data: this.lineGeoJSON(lastPast ? [lastPast, ...ahead] : ahead) })

    const color = ["case", ["==", ["get", "timing"], "past"], COLORS.past,
      ["==", ["get", "status"], "tentative"], COLORS.tentative, COLORS.confirmed]
    const isCity = ["==", ["get", "precision"], "city"]

    this.map.addLayer({
      id: "route-ahead", type: "line", source: "route-ahead",
      layout: { "line-cap": "round", "line-join": "round" },
      paint: { "line-color": COLORS.confirmed, "line-width": 2, "line-opacity": 0.55, "line-dasharray": [2, 2] }
    })
    this.map.addLayer({
      id: "route-past", type: "line", source: "route-past",
      layout: { "line-cap": "round", "line-join": "round" },
      paint: { "line-color": COLORS.confirmed, "line-width": 3, "line-opacity": 0.8 }
    })
    // City-only points: a faint halo says "somewhere around here".
    this.map.addLayer({
      id: "visits-area", type: "circle", source: "visits", filter: isCity,
      paint: { "circle-radius": 16, "circle-color": color, "circle-opacity": 0.16 }
    })
    this.map.addLayer({
      id: "visits", type: "circle", source: "visits",
      paint: {
        "circle-radius": ["case", ["==", ["get", "timing"], "past"], 5, 7],
        "circle-color": ["case", isCity, "#ffffff", color],
        "circle-stroke-color": ["case", isCity, color, "#ffffff"],
        "circle-stroke-width": ["case", isCity, 3, 2]
      }
    })

    for (const layer of ["visits", "visits-area"]) {
      this.map.on("click", layer, (event) => this.openPopup(event.features[0].properties.index))
      this.map.on("mouseenter", layer, () => { this.map.getCanvas().style.cursor = "pointer" })
      this.map.on("mouseleave", layer, () => { this.map.getCanvas().style.cursor = "" })
    }

    if (this.stops.length > 1) this.playTarget.hidden = false
  }

  coordinates(stop) {
    return [stop.point.longitude, stop.point.latitude]
  }

  pointsGeoJSON() {
    return {
      type: "FeatureCollection",
      features: this.stops.map((stop, index) => ({
        type: "Feature",
        geometry: { type: "Point", coordinates: this.coordinates(stop) },
        properties: { index, timing: stop.timing, status: stop.status, precision: stop.point.precision }
      }))
    }
  }

  lineGeoJSON(stops) {
    return { type: "Feature", properties: {}, geometry: { type: "LineString", coordinates: stops.map((stop) => this.coordinates(stop)) } }
  }

  bounds() {
    const lngs = this.stops.map((stop) => stop.point.longitude)
    const lats = this.stops.map((stop) => stop.point.latitude)
    const pad = this.stops.length === 1 ? 2 : 0
    return [[Math.min(...lngs) - pad, Math.min(...lats) - pad], [Math.max(...lngs) + pad, Math.max(...lats) + pad]]
  }

  // ---------- Popups ----------

  openPopup(index) {
    const stop = this.stops[index]
    this.popup?.remove()
    this.popup = new this.maplibregl.Popup({ maxWidth: "18rem", offset: 14, focusAfterOpen: false })
      .setLngLat(this.coordinates(stop))
      .setDOMContent(this.popupContent(stop))
      .addTo(this.map)
  }

  // A copy of the stop's entry in the visit list, so the popup shows exactly
  // what the list shows. Built from DOM nodes, never from HTML strings.
  popupContent(stop) {
    const wrapper = document.createElement("div")
    wrapper.className = "visit-map__popup"
    const entry = document.getElementById(`visit_${stop.id}`)
    if (entry) {
      for (const child of entry.children) wrapper.appendChild(child.cloneNode(true))
      wrapper.querySelectorAll("[id]").forEach((node) => node.removeAttribute("id"))
    } else {
      wrapper.textContent = this.describe(stop)
    }
    return wrapper
  }

  describe(stop) {
    return `${stop.dates} · ${stop.label}`
  }

  // ---------- Journey ----------

  toggle() {
    if (this.playing) this.stop()
    else this.play()
  }

  async play() {
    const stops = this.stops
    const reduceMotion = window.matchMedia("(prefers-reduced-motion: reduce)").matches
    this.playing = true
    this.playTarget.textContent = this.t("stop")
    this.popup?.remove()

    this.marker ||= new this.maplibregl.Marker({ element: this.markerElement() })
    this.marker.setLngLat(this.coordinates(stops[0])).addTo(this.map)
    this.followCamera = () => this.marker.setLngLat(this.map.getCenter())
    // Any user gesture on the map stops the journey (and is left alone).
    this.stopOnGesture = (event) => { if (event.originalEvent) this.stop({ stopCamera: false }) }
    this.map.on("movestart", this.stopOnGesture)

    for (const [index, stop] of stops.entries()) {
      if (!this.playing) break
      this.popup?.remove()
      if (reduceMotion || index === 0) {
        this.map.jumpTo({ center: this.coordinates(stop), zoom: STOP_ZOOM })
      } else {
        await this.flyTo(this.coordinates(stop))
      }
      if (!this.playing) break
      this.marker.setLngLat(this.coordinates(stop))
      this.announce(this.t("stop_of", { index: index + 1, total: stops.length, description: this.describe(stop) }))
      this.openPopup(index)
      await this.wait(reduceMotion ? REDUCED_PAUSE_MS : PAUSE_MS)
    }

    if (this.playing) {
      this.announce(this.t("end"))
      this.stop()
      this.map.fitBounds(this.bounds(), { padding: FIT_PADDING, maxZoom: FIT_MAX_ZOOM, animate: !reduceMotion })
    }
  }

  stop({ stopCamera = true } = {}) {
    this.playing = false
    clearTimeout(this.timer)
    this.resolveWait?.()
    if (!this.map) return
    this.map.off("move", this.followCamera)
    this.map.off("movestart", this.stopOnGesture)
    if (stopCamera) this.map.stop()
    this.marker?.remove()
    this.playTarget.textContent = this.t("play")
  }

  flyTo(center) {
    return new Promise((resolve) => {
      this.map.on("move", this.followCamera)
      this.map.once("moveend", () => {
        this.map.off("move", this.followCamera)
        resolve()
      })
      this.map.flyTo({ center, zoom: STOP_ZOOM, speed: 0.9, curve: 1.5 })
    })
  }

  wait(ms) {
    return new Promise((resolve) => {
      this.resolveWait = resolve
      this.timer = setTimeout(resolve, ms)
    })
  }

  markerElement() {
    const element = document.createElement("div")
    element.className = "visit-map__marker"
    element.setAttribute("aria-hidden", "true")
    return element
  }

  // ---------- Helpers ----------

  // The interface text for `key`, with %{name} filled in from `values`.
  t(key, values = {}) {
    const text = this.messagesValue[key] ?? MESSAGES[key]
    return text.replace(/%\{(\w+)\}/g, (match, name) => (name in values ? String(values[name]) : match))
  }

  // An HTML string (MapLibre's customAttribution): the text is escaped.
  attribution() {
    const link = document.createElement("a")
    link.href = ATTRIBUTION_URL
    link.target = "_blank"
    link.rel = "noopener"
    link.textContent = this.t("attribution")
    return link.outerHTML
  }

  maplibreLocale() {
    const locale = {}
    for (const [maplibreKey, key] of Object.entries(MAPLIBRE_TEXT)) {
      if (this.messagesValue[key]) locale[maplibreKey] = this.messagesValue[key]
    }
    return locale
  }

  announce(message) {
    if (this.hasStatusTarget) this.statusTarget.textContent = message
  }

  isFramed() {
    try { return window.self !== window.top } catch { return true }
  }

  fail(error) {
    console.warn("Map unavailable:", error?.message || error)
    this.element.hidden = true
    this.map?.remove()
    this.map = null
  }
}
