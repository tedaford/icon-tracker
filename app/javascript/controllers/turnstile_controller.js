import { Controller } from "@hotwired/stimulus"

// Renders a Cloudflare Turnstile widget (only present on the page when the
// server has TURNSTILE_SITE_KEY set). The script is loaded once, explicitly,
// so it keeps working across Turbo page changes. The CSP allows the
// challenges.cloudflare.com origin only when Turnstile is configured.
const SCRIPT_URL = "https://challenges.cloudflare.com/turnstile/v0/api.js?render=explicit"
let scriptPromise

function loadTurnstile() {
  scriptPromise ||= new Promise((resolve, reject) => {
    const script = document.createElement("script")
    script.src = SCRIPT_URL
    script.async = true
    script.onload = () => resolve(window.turnstile)
    script.onerror = () => { scriptPromise = null; reject(new Error("Turnstile failed to load")) }
    document.head.appendChild(script)
  })
  return scriptPromise
}

export default class extends Controller {
  static values = { sitekey: String }

  async connect() {
    try {
      const turnstile = await loadTurnstile()
      if (this.element.isConnected) {
        this.widgetId = turnstile.render(this.element, { sitekey: this.sitekeyValue })
      }
    } catch (error) {
      console.error(error)
    }
  }

  disconnect() {
    if (this.widgetId !== undefined && window.turnstile) window.turnstile.remove(this.widgetId)
    this.widgetId = undefined
  }
}
