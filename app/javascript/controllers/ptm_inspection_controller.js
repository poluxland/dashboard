import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["withFinding", "details"]

  connect() {
    this.sync()
  }

  sync() {
    const hideDetails = !this.withFindingTarget.checked
    this.detailsTarget.hidden = hideDetails
    this.detailsTarget.disabled = hideDetails
  }
}
