import { Controller } from "@hotwired/stimulus"

// Only keep operator-entered fields in this tab. Never restore CSRF or silo configuration.
export default class extends Controller {
  static values = { key: String, saved: String, editKey: String, invalid: Boolean }
  static targets = ["banner", "message", "status"]

  connect() {
    if (document.documentElement.hasAttribute("data-turbo-preview")) return
    if (this.hasBannerTarget) {
      window.Turbo?.cache.exemptPageFromCache()
      this.onInvalid = () => {
        this.statusTarget.textContent = "No se envió el reporte. Corrige los campos marcados antes de enviar."
      }
      this.element.addEventListener("invalid", this.onInvalid, true)
    }
    try {
      const draft = JSON.parse(sessionStorage.getItem(this.keyValue))
      if (!this.hasBannerTarget) {
        if (this.savedValue && draft?.id === this.savedValue) sessionStorage.removeItem(this.keyValue)
        if (this.editKeyValue) sessionStorage.removeItem(this.editKeyValue)
        return
      }

      if (this.invalidValue) {
        this.statusTarget.textContent = "No se envió el reporte. Revisa los errores al inicio del formulario."
        return
      }
      if (!draft) return
      for (const field of this.fields) {
        if (Object.hasOwn(draft.values, field.name)) field.value = draft.values[field.name]
      }
      if (this.token) this.token.value = draft.id
      this.element.elements["envasadora_report[turno]"].dispatchEvent(new Event("change"))
      this.bannerTarget.hidden = false
      this.messageTarget.textContent = "Recuperamos el borrador de esta pestaña. Verifica la fecha, el turno y los cementos antes de enviar."
    } catch {
      this.storageWarning()
    }
  }

  disconnect() {
    if (this.onInvalid) this.element.removeEventListener("invalid", this.onInvalid, true)
  }

  get fields() {
    return Array.from(this.element.elements).filter(field => field.name?.startsWith("envasadora_report["))
  }

  get token() { return this.element.elements.submission_id }

  save() {
    try {
      const values = Object.fromEntries(this.fields.map(field => [field.name, field.value]))
      sessionStorage.setItem(this.keyValue, JSON.stringify({ id: this.token?.value, values }))
      this.statusTarget.textContent = "Borrador guardado en esta pestaña. Aún no se ha enviado."
    } catch {
      this.storageWarning()
    }
  }

  storageWarning() {
    if (this.hasStatusTarget) this.statusTarget.textContent = "No se pudo acceder al borrador. Mantén esta pestaña abierta."
  }

  networkError() {
    this.statusTarget.textContent = "No se pudo confirmar el envío. Revisa tu conexión y vuelve a intentar desde esta pestaña."
  }

  discard() {
    if (!window.confirm("¿Descartar los datos recuperados de esta pestaña?")) return
    sessionStorage.removeItem(this.keyValue)
    window.location.reload()
  }
}
