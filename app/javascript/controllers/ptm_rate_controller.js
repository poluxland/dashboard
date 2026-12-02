import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["tons", "sacks", "description", "button"]

  select({ currentTarget }) {
    const { tons, sacks = "", description } = currentTarget.dataset
    this.tonsTarget.textContent = tons
    this.sacksTarget.textContent = sacks
    this.sacksTarget.hidden = !sacks
    this.descriptionTarget.textContent = description

    for (const button of this.buttonTargets) {
      const selected = button === currentTarget
      button.setAttribute("aria-pressed", String(selected))
      button.classList.toggle("btn-primary", selected)
      button.classList.toggle("btn-outline-primary", !selected)
    }
  }
}
