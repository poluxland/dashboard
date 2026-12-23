import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["query", "reset"]

  disconnect() {
    this.cancel()
  }

  cancel() {
    clearTimeout(this.timer)
  }

  search(event) {
    this.cancel()
    if (event.isComposing) return

    this.resetTarget.hidden = !this.queryTarget.value
    this.timer = setTimeout(() => this.apply(), 300)
  }

  clear(event) {
    event.preventDefault()
    this.queryTarget.value = ""
    this.resetTarget.hidden = true
    this.queryTarget.focus()
    this.apply()
  }

  apply() {
    this.element.requestSubmit()
  }
}
