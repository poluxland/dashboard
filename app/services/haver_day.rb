class HaverDay
  STATES = {
    normal: "Operación normal", slow: "Operación lenta y microparadas",
    unknown: "Fallas sin identificar", known: "Fallas identificadas",
    start: "Inicio de turno", planned: "Paradas planificadas",
    external: "Externo", cleaning: "Aseo", other: "Otros sin producción",
    missing: "Sin datos TPT", total: "Total"
  }.freeze

  attr_reader :date, :shifts

  def initialize(date, cutoff: nil)
    @date = date
    reports = EnvasadoraReport.where(date: date)
    events = TptEvent.where("duration_seconds > 0")
    if cutoff
      reports = reports.where(created_at: ..cutoff)
      events = events.where(created_at: ..cutoff)
    end
    latest = reports.order(:created_at, :id).index_by(&:turno)
    windows = %w[TM TT TN].filter_map do |shift|
      next unless latest[shift]&.value_for_analytics("prodhaver").to_f.positive?

      [ shift, *EnvasadoraShiftSchedule.window(date, shift) ]
    end
    @shifts = {}
    return if windows.empty?

    events = events.where("started_at < ? AND started_at + duration_seconds * INTERVAL '1 second' > ?",
      windows.last.last, windows.first.second).order(:started_at, :id).to_a
    windows.each do |shift, left, right|
      @shifts[shift] = summarize(events, left, right)
    end
  end

  private

  def summarize(events, left, right)
    minutes = Hash.new(0.0)
    cursor = left
    events.each do |event|
      # Assign overlapping seconds to the first event in machine order.
      start = [ cursor, event.started_at.utc ].max
      finish = [ right, event.started_at.utc + event.duration_seconds.to_r ].min
      next unless finish > start

      minutes[state(event)] += (finish - start) / 60.0
      cursor = finish
    end
    total = (right - left) / 60.0
    minutes[:missing] = [ total - minutes.values.sum, 0 ].max
    minutes[:total] = total
    minutes
  end

  def state(event)
    case event.impact
    when "Correr"
      event.production_state == "Corriendo lento" ? :slow : :normal
    when "Parada no planificada"
      event.missing_reason? ? :unknown : :known
    when "Parada planificada" then :planned
    else
      { "Inicio de turno" => :start, "Externo" => :external, "Aseo" => :cleaning }.fetch(event.reason, :other)
    end
  end
end
