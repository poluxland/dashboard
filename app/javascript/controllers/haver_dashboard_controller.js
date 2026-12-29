import EnvasadoraDashboardController from "controllers/envasadora_dashboard_controller"

export default class extends EnvasadoraDashboardController {
  static targets = ["production", "indicators", "broken", "bagCounts", "pareto", "error", "paretoButton", "paretoPanel"]
  static values = { ideal: Number, days: Array, pareto: Object }

  drawCharts() {
    const days = this.daysValue
    const labels = days.map(day => {
      const [, month, date] = day.date.split("-")
      return `${date}/${month}`
    })
    const rateLabels = labels.map((label, i) => days[i].estimated_rates > 0 ? label + " *" : label)
    const series = (label, key, color, options = {}) => ({
      label, data: days.map(day => day[key]), borderColor: color,
      backgroundColor: color, spanGaps: false, ...options
    })
    this.addChart(this.productionTarget, rateLabels, [
      series("Producción (t)", "tons", "#93c5fd", { type: "bar", yAxisID: "tons", order: 2 }),
      series("Rendimiento efectivo (ton/h)", "rate", "#2563eb", { type: "line", yAxisID: "rate" }),
      {
        label: `Rendimiento ideal (${this.number(this.idealValue)} ton/h)`,
        data: days.map(() => this.idealValue), yAxisID: "rate", order: 1,
        borderColor: "#15803d", backgroundColor: "#15803d", borderDash: [7, 4],
        borderWidth: 2, pointRadius: days.length === 1 ? 4 : 0
      }
    ], {
      tons: { beginAtZero: true, title: { display: true, text: "Toneladas" } },
      rate: { position: "right", beginAtZero: true, grid: { drawOnChartArea: false }, title: { display: true, text: "Rendimiento (ton/h)" } }
    })
    this.addChart(this.indicatorsTarget, rateLabels, [
      series("Disponibilidad", "availability", "#2563eb"),
      series("Confiabilidad", "reliability", "#16a34a"),
      series("OEE", "oee", "#d97706")
    ], { y: { beginAtZero: true, title: { display: true, text: "%" } } })
    this.addChart(this.brokenTarget, labels, [
      series("Calidad de sacos", "quality", "#16a34a"),
      series("Sacos rotos", "broken", "#dc3545"),
      series("Sacos descartados", "discarded", "#d97706", { pointStyle: "triangle", borderDash: [5, 3] })
    ], {
      y: { beginAtZero: true, title: { display: true, text: "% de sacos buenos informados" } }
    })
    this.addChart(this.bagCountsTarget, labels, [
      series("No reconocidos", "unrecognized_bags", "#2563eb"),
      series("Rotos", "broken_bags", "#dc3545"),
      series("Descartados", "discarded_bags", "#d97706")
    ], {
      y: { beginAtZero: true, ticks: { precision: 0 }, title: { display: true, text: "Cantidad de sacos" } }
    })
    this.drawPareto(this.selectedPareto())
  }

  selectedPareto() {
    const active = this.paretoButtonTargets.find(button => button.getAttribute("aria-pressed") === "true")
    if (active?.dataset.mode === "average") {
      return { ...this.paretoValue, minutes: JSON.parse(active.closest("section").dataset.average), unit: "Minutos por turno" }
    }
    if (active?.dataset.mode !== "failures") return this.paretoValue

    const rows = JSON.parse(active.closest("section").dataset.failures)
    return {
      labels: rows.map(row => row.label),
      minutes: rows.map(row => row.minutes),
      cumulative: rows.map(row => row.cumulative)
    }
  }

  selectPareto({ currentTarget }) {
    const mode = currentTarget.dataset.mode
    for (const button of this.paretoButtonTargets) {
      const selected = button === currentTarget
      button.setAttribute("aria-pressed", String(selected))
      button.classList.toggle("btn-primary", selected)
      button.classList.toggle("btn-outline-primary", !selected)
    }
    for (const panel of this.paretoPanelTargets) panel.hidden = panel.dataset.mode !== mode

    const chart = this.charts?.find(item => item.canvas === this.paretoTarget)
    if (!chart) return
    const data = this.selectedPareto()
    chart.data.labels = data.labels
    chart.data.datasets[0].label = data.unit || "Minutos detenidos"
    chart.options.scales.minutes.title.text = data.unit || "Minutos"
    chart.data.datasets[0].data = data.minutes
    chart.data.datasets[1].data = data.cumulative
    chart.update()
  }

  addChart(canvas, labels, datasets, scales, afterLabel) {
    this.charts.push(new window.Chart(canvas, {
      type: "line", data: { labels, datasets },
      options: { responsive: true, maintainAspectRatio: false, scales,
        interaction: { mode: "index", intersect: false },
        plugins: { tooltip: { callbacks: {
          label: context => {
            const value = context.parsed.y
            const formatted = this.hasBrokenTarget && canvas === this.brokenTarget && value != null
              ? value.toLocaleString("es-CL", { maximumFractionDigits: 2 }) + "%"
              : this.number(value)
            return `${context.dataset.label}: ${formatted}`
          },
          ...(afterLabel ? { afterLabel } : {})
        } } }
      }
    }))
  }
}
