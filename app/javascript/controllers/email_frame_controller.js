import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  connect() {
    this.resize = this.resize.bind(this)
    this.element.addEventListener("load", this.resize)
    this.resize()
  }

  disconnect() {
    this.element.removeEventListener("load", this.resize)
  }

  resize() {
    const doc = this.element.contentDocument
    if (!doc) return
    this.element.style.height = `${Math.max(doc.documentElement.scrollHeight, 120)}px`
  }
}
