import { Controller } from "@hotwired/stimulus"

// Renders a Cloudflare Turnstile widget (only present on the page when the
// server has TURNSTILE_SITE_KEY set). The script is loaded once, explicitly,
// so it keeps working across Turbo page changes. The CSP allows the
// challenges.cloudflare.com origin only when Turnstile is configured.
//
// The widget speaks the page's language (<html lang>). If the script cannot
// load, the form cannot pass the check, so say so (the messages value,
// js.turnstile in config/locales/public.*.yml; English fallback below).
const SCRIPT_URL = "https://challenges.cloudflare.com/turnstile/v0/api.js?render=explicit"
const MESSAGES = {
  load_failed: "The spam check could not load. Please reload the page and try again."
}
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
  static values = { sitekey: String, messages: Object }

  async connect() {
    try {
      const turnstile = await loadTurnstile()
      if (this.element.isConnected) {
        this.widgetId = turnstile.render(this.element, { sitekey: this.sitekeyValue, language: document.documentElement.lang || "auto" })
      }
    } catch (error) {
      console.error(error)
      if (this.element.isConnected) this.showFailure()
    }
  }

  showFailure() {
    const message = document.createElement("p")
    message.className = "hint"
    message.setAttribute("role", "alert")
    message.textContent = this.messagesValue.load_failed ?? MESSAGES.load_failed
    this.element.replaceChildren(message)
  }

  disconnect() {
    if (this.widgetId !== undefined && window.turnstile) window.turnstile.remove(this.widgetId)
    this.widgetId = undefined
  }
}
