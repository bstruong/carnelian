import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = [ "card", "confirm", "label" ]

  connect() {
    this.index = 0
    this.onKey = this.onKey.bind(this)
    document.addEventListener("keydown", this.onKey)
    this.focusCard()
  }

  disconnect() {
    document.removeEventListener("keydown", this.onKey)
  }

  onKey(event) {
    if (event.target.matches("input, textarea, select")) return
    if (event.key === "j" || event.key === "ArrowDown") { event.preventDefault(); this.move(1) }
    if (event.key === "k" || event.key === "ArrowUp") { event.preventDefault(); this.move(-1) }
    if (event.key === "c") { event.preventDefault(); this.confirmTargets[this.index]?.click() }
    if (event.key === "l") { event.preventDefault(); this.labelTargets[this.index]?.focus() }
  }

  move(step) {
    if (!this.cardTargets.length) return
    this.index = (this.index + step + this.cardTargets.length) % this.cardTargets.length
    this.focusCard()
  }

  focusCard() {
    this.cardTargets[this.index]?.focus()
  }
}
