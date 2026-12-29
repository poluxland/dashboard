class PtmDashboard
  PERIODS = { "previous" => "Mes anterior", "7" => "Últimos 7 días", "30" => "Últimos 30 días", "month" => "Mes actual", "all" => "Todo" }.freeze
  DEFAULT_RATE_MODE = "running"
  RATE_MODES = {
    "running" => { label: "-F -O", description: "Solo tiempo en marcha" },
    "operational" => { label: "+O -F", description: "Incluye paros operacionales o programados" },
    "full_shift" => { label: "+O +F", description: "Incluye todos los paros" }
  }.freeze
  attr_reader :period, :from, :to, :reports, :rate_mode

  def initialize(period = nil, date_range: nil, rate_mode: nil)
    @date_range = date_range
    @rate_mode = RATE_MODES.key?(rate_mode) ? rate_mode : DEFAULT_RATE_MODE
    @period = PERIODS.key?(period) ? period : "previous" unless date_range
    latest = PtmReport.where("date <= ?", Date.current).maximum(:date) || Date.current
    @from, @to = case @period
    when nil then [ date_range.begin, date_range.end ]
    when "7", "30" then [ latest - (@period.to_i - 1), latest ]
    when "month" then [ latest.beginning_of_month, latest.end_of_month ]
    when "all" then [ PtmReport.minimum(:date) || latest, latest ]
    else [ latest.prev_month.beginning_of_month, latest.prev_month.end_of_month ]
    end
    @reports = PtmReport.includes(:ptm_events).where(date: @from..@to).where("date <= ?", Date.current).order(date: :desc, shift: :asc).to_a
  end

  def totals(rows = reports, rate_mode: self.rate_mode)
    known = rows.select { |report| report.production.present? }
    timed = rows.select(&:usable_times?)
    sacks = known.sum(&:production) if known.any?
    tons = sacks&.*(PtmReport::TONS_PER_SACK)
    sack_rate = sacks_per_hour(sacks, known.size, timed, rate_mode)
    total_minutes = timed.size * PtmReport::SHIFT_MINUTES
    available = (total_minutes - timed.sum(&:stopped_minutes)).fdiv(total_minutes) * 100 if total_minutes.positive?
    { tons: tons, sacks: sacks, rate: sack_rate&.*(PtmReport::TONS_PER_SACK), sack_rate: sack_rate,
      minutes: rows.sum(&:stopped_minutes), events: rows.sum { |r| r.ptm_events.size },
      available: available,
      coverage: timed.size, missing_production: rows.size - known.size }
  end

  def rates
    known = reports.select { |report| report.production.present? }
    sacks = known.sum(&:production) if known.any?
    timed = known.select(&:usable_times?)
    RATE_MODES.keys.index_with do |mode|
      sack_rate = sacks_per_hour(sacks, known.size, timed, mode)
      { rate: sack_rate&.*(PtmReport::TONS_PER_SACK), sack_rate: sack_rate }
    end
  end

  def reliability(rows = reports)
    classified = rows.select do |report|
      report.production.to_i.positive? && report.usable_times? &&
        (report.source_key.blank? || report.ptm_events.any?) && report.ptm_events.all? { |event| event.stop_type.present? }
    end
    failures = classified.flat_map(&:ptm_events).select { |event| event.stop_type == "failure" && event.minutes.positive? }
    operating_minutes = classified.size * PtmReport::SHIFT_MINUTES - classified.sum(&:stopped_minutes)
    denominator = operating_minutes + failures.sum(&:minutes)
    operating_minutes.fdiv(denominator) * 100 unless denominator.zero?
  end

  def pareto(attribute, events: reports.flat_map(&:ptm_events))
    values = events.group_by { |event| event.public_send(attribute).presence || "Sin informar" }
      .map { |label, events| { label: label, minutes: events.sum { |event| event.minutes.to_f }, events: events.size } }
      .sort_by { |row| -row[:minutes] }
    total = values.sum { |row| row[:minutes] }
    cumulative = 0
    values.each do |row|
      cumulative += row[:minutes]
      row[:cumulative] = total.positive? ? cumulative / total * 100 : 0
    end
    values
  end

  def review_reports
    @review_reports ||= begin
      scope = PtmReport.where.not(review_notes: [ nil, "" ])
      scope = scope.where(date: @date_range).where("date <= ?", Date.current) if @date_range
      scope.order(:date, :shift).to_a
    end
  end

  def charts
    days = reports.group_by(&:date).sort.map do |date, rows|
      totals(rows, rate_mode: DEFAULT_RATE_MODE).merge(date: date.iso8601)
    end
    shifts = PtmReport::SHIFTS.keys.map do |shift|
      totals(reports.select { |r| r.shift == shift }, rate_mode: DEFAULT_RATE_MODE).merge(shift: shift)
    end
    { days: days, shifts: shifts, equipment: pareto(:equipment), causes: pareto(:reason) }
  end

  private

  def sacks_per_hour(sacks, shift_count, timed, mode)
    return unless sacks
    return sacks.fdiv(shift_count * PtmReport::SHIFT_HOURS) if mode == "full_shift"

    shifts_with_production = timed.select { |report| report.production.present? }
    stopped = shifts_with_production.sum do |report|
      if mode == "operational"
        report.ptm_events.reject { |event| event.stop_type == "other" }.sum { |event| event.minutes.to_d }
      else
        report.stopped_minutes
      end
    end
    minutes = shifts_with_production.size * PtmReport::SHIFT_MINUTES - stopped
    shifts_with_production.sum(&:production).fdiv(minutes.fdiv(60)) if minutes.positive?
  end
end
