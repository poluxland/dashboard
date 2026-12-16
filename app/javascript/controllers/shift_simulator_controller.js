import { Controller } from "@hotwired/stimulus"

const formatter = new Intl.NumberFormat("es-CL", { maximumFractionDigits: 2 })
const fmt = value => formatter.format(value)
const percent = ratio => fmt(100 * ratio) + " %"

export default class extends Controller {
  static targets = ["input", "error", "breakdown", "operation", "segment", "minutes",
                    "results", "value", "equation", "interpretation"]

  connect() { this.calculate() }

  reset() {
    this.inputTargets.forEach(input => { input.value = input.defaultValue })
    this.calculate()
  }

  calculate() {
    const values = Object.fromEntries(this.inputTargets.map(input => [input.dataset.key, input.valueAsNumber]))
    const { duration, pauses, failures, bags } = values
    if (Object.values(values).some(value => !Number.isFinite(value) || value < 0)) {
      return this.invalid("Completa todos los campos con números iguales o mayores que cero.")
    }
    if (!duration) return this.invalid("La duración del turno debe ser mayor que cero.")
    if (![duration, pauses, failures].every(Number.isSafeInteger)) {
      return this.invalid("Ingresa la duración y las paradas en minutos enteros.")
    }
    if (!Number.isSafeInteger(bags)) return this.invalid("Ingresa una cantidad entera de sacos.")
    const running = duration - pauses - failures
    if (running < 0) {
      return this.invalid(`Las paradas suman ${fmt(pauses + failures)} min y el turno dura ${fmt(duration)} min. Revisa que no hayas contado un mismo minuto dos veces.`)
    }

    const tons = bags * 0.025
    const hours = running / 60
    const hourlyTons = hours > 0 ? tons / hours : null

    this.errorTarget.hidden = true
    this.resultsTarget.hidden = this.breakdownTarget.hidden = false
    this.operationTarget.textContent = `${fmt(duration)} − ${fmt(failures)} − ${fmt(pauses)} = ${fmt(running)} min`
    const times = [running, pauses, failures]
    this.segmentTargets.forEach((segment, i) => { segment.style.width = (100 * times[i] / duration) + "%" })
    this.minutesTargets.forEach((label, i) => { label.textContent = fmt(times[i]) + " min" })

    const availability = percent(running / duration)
    this.showResult(0, availability,
      `(${fmt(duration)} − ${fmt(failures)} − ${fmt(pauses)}) ÷ ${fmt(duration)} × 100 = ${availability}`,
      `El equipo operó ${fmt(running)} de los ${fmt(duration)} minutos del turno. Las paradas sumaron ${fmt(pauses + failures)} minutos.`)

    const base = running + failures
    if (tons > 0 && base > 0) {
      const reliability = percent(running / base)
      this.showResult(1, reliability,
        `${fmt(running)} ÷ (${fmt(running)} + ${fmt(failures)}) × 100 = ${reliability}`,
        `Al excluir ${fmt(pauses)} min de detenciones operacionales, quedan ${fmt(base)} min. De ellos, ${fmt(failures)} min se perdieron por fallas.`)
    } else {
      this.showResult(1, "Sin dato", `Base de cálculo = ${fmt(base)} min`,
        base === 0 ? "Todas las horas se asignaron a detenciones operacionales. No hay tiempo que evaluar." :
          "La confiabilidad en LCA y PTM solo considera turnos con producción positiva. En este ejemplo se produjeron 0 toneladas.")
    }

    const dividend = tons.toLocaleString("es-CL")
    const steps = [
      `${fmt(bags)} × 0,025 = ${dividend} t`,
      `(${fmt(duration)} − ${fmt(failures)} − ${fmt(pauses)}) min ÷ 60 ≈ ${fmt(hours)} h`
    ]
    if (hourlyTons === null) {
      this.showResult(2, "Sin dato", steps.join("\n"),
        "Sin horas de operación no se puede dividir la producción por el tiempo. Revisa las paradas y los sacos ingresados.")
      return
    }

    const rate = fmt(hourlyTons) + " t/h"
    // Keep the full calculation visible when rounding an operand would change the result.
    const divisor = Number(hours.toFixed(2)) === hours ? fmt(hours) : `(${fmt(running)} ÷ 60)`
    steps.push(`${dividend} t ÷ ${divisor} h ≈ ${rate}`)
    this.showResult(2, rate, steps.join("\n"),
      `El rendimiento promedio fue de ${rate}. Si produces la misma cantidad de sacos en menos horas de operación, el rendimiento por hora aumenta.`)
  }

  showResult(index, value, equation, interpretation) {
    this.valueTargets[index].textContent = value
    this.equationTargets[index].textContent = equation
    this.interpretationTargets[index].textContent = interpretation
  }

  invalid(message) {
    this.errorTarget.textContent = message
    this.errorTarget.hidden = false
    this.resultsTarget.hidden = this.breakdownTarget.hidden = true
  }
}
