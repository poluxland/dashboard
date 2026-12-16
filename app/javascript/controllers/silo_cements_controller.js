import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["cement", "snapshot", "status"]
  static values = { url: String }

  disconnect() { this.request?.abort() }

  async refresh() {
    this.request?.abort()
    this.request = new AbortController()
    try {
      const response = await fetch(this.urlValue, { cache: "no-store", signal: this.request.signal })
      if (!response.ok) throw new Error()
      const defaults = await response.json()
      const values = this.cementTargets.map(cell => defaults[cell.dataset.field])
      if (values.some(value => !value)) throw new Error()

      this.cementTargets.forEach((cell, index) => { cell.textContent = values[index] })
      this.snapshotTarget.value = values.join("|")
      this.statusTarget.textContent = "Cementos actualizados según la configuración de silos."
    } catch (error) {
      if (error.name !== "AbortError") {
        this.statusTarget.textContent = "No se pudieron actualizar los cementos. Al guardar se comprobará la configuración."
      }
    }
  }
}
