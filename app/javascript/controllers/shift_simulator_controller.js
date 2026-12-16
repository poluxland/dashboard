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
    const { duration, pauses, failures, rate, weight } = values
    if (Object.values(values).some(value => !Number.isFinite(value) || value < 0)) {
      return this.invalid("Completa todos los campos con números iguales o mayores que cero.")
    }
    if (!duration || !weight) return this.invalid("La duración y el peso por saco deben ser mayores que cero.")
    if (![duration, pauses, failures].every(Number.isSafeInteger)) {
      return this.invalid("Ingresa la duración y las paradas en minutos enteros.")
    }
    const running = duration - pauses - failures
    if (running < 0) {
      return this.invalid(`Las paradas suman ${fmt(pauses + failures)} min y el turno dura ${fmt(duration)} min. Revisa que no hayas contado un mismo minuto dos veces.`)
    }

    const hourlyTons = rate * weight / 1000
    const bags = running * rate / 60
    const tons = bags * weight / 1000
    if (!Number.isFinite(tons) || !Number.isFinite(hourlyTons)) return this.invalid("Revisa el ritmo de producción y el peso por saco.")

    this.errorTarget.hidden = true
    this.resultsTarget.hidden = this.breakdownTarget.hidden = false
    this.operationTarget.textContent = `${fmt(duration)} − ${fmt(pauses)} − ${fmt(failures)} = ${fmt(running)} min`
    const times = [running, pauses, failures]
    this.segmentTargets.forEach((segment, i) => { segment.style.width = (100 * times[i] / duration) + "%" })
    this.minutesTargets.forEach((label, i) => { label.textContent = fmt(times[i]) + " min" })

    const availability = percent(running / duration)
    this.showResult(0, availability,
      `${fmt(running)} ÷ ${fmt(duration)} × 100 = ${availability}`,
      `El equipo operó ${fmt(running)} de los ${fmt(duration)} minutos del turno. Las paradas sumaron ${fmt(pauses + failures)} minutos.`)

    const base = running + failures
    if (tons > 0 && base > 0) {
      const reliability = percent(running / base)
      this.showResult(1, reliability,
        `${fmt(running)} ÷ (${fmt(running)} + ${fmt(failures)}) × 100 = ${reliability}`,
        `Al excluir ${fmt(pauses)} min de otras paradas, quedan ${fmt(base)} min. De ellos, ${fmt(failures)} min se perdieron por fallas.`)
    } else {
      this.showResult(1, "Sin dato", `Base de cálculo = ${fmt(base)} min`,
        base === 0 ? "Todas las horas se asignaron a otras paradas. No hay tiempo que evaluar." :
          "El criterio de PTM solo considera turnos con producción positiva. En este ejemplo se produjeron 0 toneladas.")
    }

    this.showResult(2, fmt(tons) + " t",
      [
        `${fmt(running)} min ÷ 60 ≈ ${fmt(running / 60)} h`,
        `(${fmt(running)} ÷ 60) × ${fmt(rate)} ≈ ${fmt(bags)} sacos`,
        `${fmt(bags)} × ${fmt(weight)} ÷ 1.000 ≈ ${fmt(tons)} t`
      ].join("\n"),
      `A este ritmo se producen ${fmt(hourlyTons)} toneladas por hora. En ${fmt(running)} minutos de operación se estiman ${fmt(tons)} toneladas.`)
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
