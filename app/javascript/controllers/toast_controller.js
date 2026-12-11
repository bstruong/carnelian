import { Controller } from "@hotwired/stimulus"

// Auto-dismissing flash toast.
export default class extends Controller {
  static values = { timeout: { type: Number, default: 5000 } }

  connect() {
    this.timer = setTimeout(() => this.dismiss(), this.timeoutValue)
  }

  disconnect() {
    clearTimeout(this.timer)
  }

  dismiss() {
    this.element.classList.add("toast-leaving")
    setTimeout(() => this.element.remove(), 200)
  }
}
