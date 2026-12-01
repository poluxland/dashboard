import HaverDashboardController from "controllers/haver_dashboard_controller"

export default class extends HaverDashboardController {
  static targets = ["production", "stops", "shifts", "availability", "equipment", "causes", "error"]
  static values = { charts: Object }
  drawCharts() {
    const { days, shifts, equipment, causes } = this.chartsValue
    const labels = days.map(day => day.date)
    const series = (label, rows, key, color, options = {}) => ({ label, data: rows.map(row => row[key]), borderColor: color, backgroundColor: color, ...options })
    const sacksTooltip = rows => ({ dataset, dataIndex }) => {
      const hourly = dataset.yAxisID === "rate"
      const sacks = rows[dataIndex][hourly ? "sack_rate" : "sacks"]
      if (sacks != null) return `${this.number(sacks)} ${hourly ? "sacos/h" : "sacos"}`
    }
    this.addChart(this.productionTarget, labels, [
      series("Producción (t)", days, "tons", "#93c5fd", { type: "bar", yAxisID: "tons" }),
      series("Rendimiento (ton/h de turno)", days, "rate", "#2563eb", { yAxisID: "rate" })
    ], { tons: { beginAtZero: true }, rate: { beginAtZero: true, position: "right", grid: { drawOnChartArea: false } } }, sacksTooltip(days))
    this.addChart(this.stopsTarget, labels, [series("Detenciones (min)", days, "minutes", "#f59e0b", { type: "bar" })], { y: { beginAtZero: true } })
    this.addChart(this.shiftsTarget, shifts.map(row => row.shift), [series("Producción (t)", shifts, "tons", "#2563eb", { type: "bar" })], { y: { beginAtZero: true } }, sacksTooltip(shifts))
    this.addChart(this.availabilityTarget, labels, [series("Tiempo sin detenciones (%)", days, "available", "#16a34a")], { y: { beginAtZero: true, max: 100 } })
    for (const [canvas, rows] of [[this.equipmentTarget, equipment], [this.causesTarget, causes]]) {
      const visible = rows.slice(0, 12)
      this.addChart(canvas, visible.map(row => row.label), [
        series("Minutos", visible, "minutes", "#93c5fd", { type: "bar", yAxisID: "minutes" }),
        series("% acumulado", visible, "cumulative", "#dc3545", { yAxisID: "percent" })
      ], { x: { ticks: { maxRotation: 35, callback: function(value) {
        const label = this.getLabelForValue(value)
        return label.length > 24 ? `${label.slice(0, 24)}…` : label
      } } }, minutes: { beginAtZero: true }, percent: { beginAtZero: true, max: 100, position: "right", grid: { drawOnChartArea: false } } })
    }
    this.element.dataset.chartsReady = "true"
  }
}
