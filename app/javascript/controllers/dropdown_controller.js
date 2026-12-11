import { Controller } from "@hotwired/stimulus"

// Closes a <details> dropdown on outside click or Escape.
export default class extends Controller {
  connect() {
    this.onDocumentClick = (event) => {
      if (this.element.open && !this.element.contains(event.target)) this.element.open = false
    }
    this.onKeydown = (event) => {
      if (event.key === "Escape" && this.element.open) {
        this.element.open = false
        this.element.querySelector("summary")?.focus()
      }
    }
    document.addEventListener("click", this.onDocumentClick)
    document.addEventListener("keydown", this.onKeydown)
  }

  disconnect() {
    document.removeEventListener("click", this.onDocumentClick)
    document.removeEventListener("keydown", this.onKeydown)
  }
}
