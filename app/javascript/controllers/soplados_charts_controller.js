import EnvasadoraDashboardController from "controllers/envasadora_dashboard_controller"

export default class extends EnvasadoraDashboardController {
  static targets = ["horno", "temperature", "pressure", "so3", "carbon", "jetin", "error"]
  static values = { series: Object, jetin: Array, from: Number, to: Number }

  drawCharts() {
    const charts = {
      horno: [["horno", "Alimentación horno (t/h)", "#2563eb"]],
      temperature: [["presion5", "Temperatura CC54", "#b45309"]],
      pressure: [
        ["presion1", "Ducto ascendente P1", "#2563eb"],
        ["presion2", "Ducto ascendente P2", "#15803d"],
        ["presion3", "CC54 P1", "#7e22ce"],
        ["presion4", "CC54 P2", "#b45309"],
        ["presion6", "Quench P1", "#be123c"]
      ],
      so3: [["so3", "SO₃", "#7e22ce"]],
      carbon: [
        ["carbon_horno", "Carbón horno (t/h)", "#2563eb"],
        ["carbon_precalcinador", "Carbón precalcinador (t/h)", "#15803d"]
      ]
    }
    for (const [name, fields] of Object.entries(charts)) {
      const canvas = this.targets.find(name)
      if (canvas) this.drawLine(canvas, fields)
    }
    this.drawJetin()
    this.element.dataset.chartsReady = "true"
  }

  drawLine(canvas, fields) {
    const days = (this.toValue - this.fromValue) / 86_400_000
    let ticks = { month: "short", year: "numeric" }
    if (days < 1.1) ticks = { hour: "2-digit", minute: "2-digit", hourCycle: "h23" }
    else if (days <= 95) ticks = { day: "numeric", month: "short" }
    const day = new Intl.DateTimeFormat("es-CL", { timeZone: "America/Santiago", ...ticks })
    const detail = new Intl.DateTimeFormat("es-CL", { timeZone: "America/Santiago", dateStyle: "short", timeStyle: "short" })
    const datasets = fields.filter(([key]) => this.seriesValue[key].length > 0).map(([key, label, color]) => ({
      label,
      data: this.seriesValue[key].map(([x, y]) => ({ x, y })),
      borderColor: color,
      backgroundColor: color,
      pointRadius: this.seriesValue[key].length <= 3 ? 3 : 1,
      pointHitRadius: 8,
      borderWidth: 1.5
    }))

    this.charts.push(new window.Chart(canvas, {
      type: "line",
      data: { datasets },
      options: {
        maintainAspectRatio: false,
        scales: {
          x: {
            type: "linear",
            min: this.fromValue,
            max: this.toValue,
            ticks: { maxTicksLimit: 6, maxRotation: 0, callback: value => day.format(value) }
          }
        },
        plugins: {
          legend: { display: datasets.length > 1 },
          tooltip: { callbacks: { title: items => detail.format(items[0].parsed.x) } }
        }
      }
    }))
  }

  drawJetin() {
    const states = [["Sí", "#15803d"], ["No", "#2563eb"], ["Sin informar", "#94a3b8"]]
    this.charts.push(new window.Chart(this.jetinTarget, {
      type: "bar",
      data: {
        labels: this.jetinValue.map(row => row[0]),
        datasets: states.map(([label, color], index) => ({
          label, backgroundColor: color, data: this.jetinValue.map(row => row[index + 1])
        }))
      },
      options: {
        maintainAspectRatio: false,
        interaction: { mode: "index", intersect: false },
        scales: {
          x: { stacked: true, ticks: { maxTicksLimit: 12 } },
          y: { stacked: true, beginAtZero: true, ticks: { precision: 0 }, title: { display: true, text: "Registros" } }
        }
      }
    }))
  }
}
