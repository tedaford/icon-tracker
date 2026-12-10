import { Controller } from "@hotwired/stimulus"

// Runs the WebAuthn ceremonies against the Rails endpoints:
//
//   <form data-controller="passkey"
//         data-passkey-options-url-value="/session/passkey/options"
//         data-passkey-callback-url-value="/session/passkey"
//         data-action="submit->passkey#authenticate">
//
// 1. POST to optionsUrl (JSON) for the creation/request options; the server
//    keeps the challenge in its session.
// 2. Call navigator.credentials.create()/get() after converting the
//    base64url fields to ArrayBuffers.
// 3. POST the credential, base64url-encoded, to callbackUrl and follow the
//    redirect_to URL in its JSON response.
//
// The base64url conversion is done by hand so this works in browsers
// without PublicKeyCredential.parseCreationOptionsFromJSON().
export default class extends Controller {
  static targets = ["email", "nickname", "error", "button"]
  static values = { optionsUrl: String, callbackUrl: String }

  connect() {
    if (!window.PublicKeyCredential) {
      this.showError("This browser does not support passkeys.")
      this.buttonTargets.forEach((button) => (button.disabled = true))
    }
  }

  async register(event) {
    event.preventDefault()
    await this.run(async () => {
      const options = await this.fetchOptions({})
      const publicKey = {
        ...options,
        challenge: base64urlToBuffer(options.challenge),
        user: { ...options.user, id: base64urlToBuffer(options.user.id) },
        excludeCredentials: (options.excludeCredentials || []).map(decodeDescriptor),
      }
      const credential = await navigator.credentials.create({ publicKey })
      return this.sendCredential({
        credential: encodeAttestation(credential),
        nickname: this.hasNicknameTarget ? this.nicknameTarget.value : "",
      })
    })
  }

  // Usernameless sign-in when no email target is present or it is empty.
  async authenticate(event) {
    event.preventDefault()
    await this.run(async () => {
      const email = this.hasEmailTarget ? this.emailTarget.value.trim() : ""
      const options = await this.fetchOptions(email ? { email_address: email } : {})
      const publicKey = {
        ...options,
        challenge: base64urlToBuffer(options.challenge),
        allowCredentials: (options.allowCredentials || []).map(decodeDescriptor),
      }
      const credential = await navigator.credentials.get({ publicKey })
      return this.sendCredential({ credential: encodeAssertion(credential) })
    })
  }

  // private

  async run(ceremony) {
    this.showError("")
    this.buttonTargets.forEach((button) => (button.disabled = true))
    try {
      await ceremony()
    } catch (error) {
      if (error && error.name === "NotAllowedError") {
        this.showError("The passkey request was cancelled or timed out.")
      } else if (error && error.name === "InvalidStateError") {
        this.showError("This device already has a passkey for your account.")
      } else {
        this.showError((error && error.message) || "Something went wrong. Please try again.")
      }
    } finally {
      this.buttonTargets.forEach((button) => (button.disabled = false))
    }
  }

  async fetchOptions(body) {
    const response = await this.post(this.optionsUrlValue, body)
    if (!response.ok) throw new Error(await errorMessage(response))
    return response.json()
  }

  async sendCredential(body) {
    const response = await this.post(this.callbackUrlValue, body)
    if (!response.ok) throw new Error(await errorMessage(response))
    const { redirect_to: url } = await response.json()
    if (window.Turbo) {
      window.Turbo.visit(url)
    } else {
      window.location.assign(url)
    }
  }

  post(url, body) {
    return fetch(url, {
      method: "POST",
      credentials: "same-origin",
      headers: {
        "Content-Type": "application/json",
        Accept: "application/json",
        "X-CSRF-Token": document.querySelector('meta[name="csrf-token"]')?.content || "",
      },
      body: JSON.stringify(body),
    })
  }

  showError(message) {
    if (this.hasErrorTarget) {
      this.errorTarget.textContent = message
      this.errorTarget.hidden = message === ""
    }
  }
}

async function errorMessage(response) {
  if (response.status === 429) return "Too many attempts. Try again in a few minutes."
  try {
    const body = await response.json()
    if (body.error) return body.error
  } catch {
    // Not JSON; fall through to the generic message.
  }
  return "That didn't work. Please try again."
}

function decodeDescriptor(descriptor) {
  return { ...descriptor, id: base64urlToBuffer(descriptor.id) }
}

function encodeAttestation(credential) {
  const response = credential.response
  return {
    id: credential.id,
    rawId: bufferToBase64url(credential.rawId),
    type: credential.type,
    authenticatorAttachment: credential.authenticatorAttachment,
    clientExtensionResults: credential.getClientExtensionResults(),
    response: {
      clientDataJSON: bufferToBase64url(response.clientDataJSON),
      attestationObject: bufferToBase64url(response.attestationObject),
      transports: typeof response.getTransports === "function" ? response.getTransports() : [],
    },
  }
}

function encodeAssertion(credential) {
  const response = credential.response
  return {
    id: credential.id,
    rawId: bufferToBase64url(credential.rawId),
    type: credential.type,
    authenticatorAttachment: credential.authenticatorAttachment,
    clientExtensionResults: credential.getClientExtensionResults(),
    response: {
      clientDataJSON: bufferToBase64url(response.clientDataJSON),
      authenticatorData: bufferToBase64url(response.authenticatorData),
      signature: bufferToBase64url(response.signature),
      userHandle: response.userHandle ? bufferToBase64url(response.userHandle) : null,
    },
  }
}

function base64urlToBuffer(value) {
  const base64 = value.replace(/-/g, "+").replace(/_/g, "/")
  const padded = base64 + "=".repeat((4 - (base64.length % 4)) % 4)
  const binary = atob(padded)
  const bytes = new Uint8Array(binary.length)
  for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i)
  return bytes.buffer
}

function bufferToBase64url(buffer) {
  const bytes = new Uint8Array(buffer)
  let binary = ""
  for (let i = 0; i < bytes.length; i++) binary += String.fromCharCode(bytes[i])
  return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "")
}
