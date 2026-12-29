class HaverDashboard
  include HaverQuality

  class InvalidFilter < StandardError; end

  PARETO_LIMIT = 10
  DEFAULT_IDEAL = 50.0
  ESTIMATED_FAILURE_RATE = 0.15

  attr_reader :ideal, :days, :shifts, :totals, :dashboard, :pareto_causes

  def self.parse_ideal(value)
    return DEFAULT_IDEAL if value.blank?

    ideal = Float(value.to_s.tr(",", "."))
    raise InvalidFilter, "El rendimiento ideal debe ser mayor que cero." unless ideal.finite? && ideal.positive?

    ideal
  rescue ArgumentError
    raise InvalidFilter, "Revisa el rendimiento ideal."
  end

  def initialize(params = {})
    values = params.to_h.stringify_keys
    @ideal = self.class.parse_ideal(values["ideal"])
    filters = if values["from"].present? || values["to"].present?
      values.slice("from", "to")
    else
      { "period" => EnvasadoraDashboard::PERIODS.key?(values["period"]) ? values["period"] : "30" }
    end
    cutoff = values["reported_before"]
    @dashboard = EnvasadoraDashboard.new(filters.merge("top" => PARETO_LIMIT, "reported_before" => cutoff, "exclude_unscheduled" => "0"),
      default_source: "haver", only_producing: true, count_stops_over_seconds: 5.minutes.to_i).call
    @pareto_causes = @dashboard.pareto.first(PARETO_LIMIT)
    producing_rows = @dashboard.rows
    # Keep recorded losses on days with no good production in the bag totals.
    reports = EnvasadoraReport.where(date: @dashboard.from..@dashboard.to)
    reports = reports.where(created_at: ..cutoff) if cutoff
    reports = reports.order(:created_at, :id).index_by { |report| [ report.date, report.turno ] }.values
    losses_without_production = reports.filter_map do |report|
      production = report.value_for_analytics("prodhaver")
      next if production&.positive?
      next unless EnvasadoraReport::HAVER_QUALITY_FIELDS.keys.any? { |field| report.value_for_analytics(field).to_i.positive? }

      { date: report.date, shift: report.turno, production: production, report: report }
    end
    @rows = producing_rows + losses_without_production
    rows_by_date = @rows.group_by { |row| row[:date] }
    @days = rows_by_date.keys.sort.map do |date|
      summarize(rows_by_date.fetch(date)).merge(date: date)
    end
    @shifts = @rows.sort_by { |row| [ row[:date], EnvasadoraShiftSchedule.offsets(row[:date], row[:shift]).first ] }.reverse.map do |row|
      summarize([ row ]).merge(date: row[:date], shift: row[:shift],
        comment: row[:report].value_for_analytics("comentarios_haver"))
    end
    @totals = summarize(@rows)
  rescue ArgumentError
    raise InvalidFilter, "Revisa el rendimiento ideal."
  end

  def failure_pareto
    dashboard.failure_pareto
  end

  def pareto_chart
    { labels: pareto_causes.pluck(:label), minutes: pareto_causes.pluck(:minutes), cumulative: pareto_causes.pluck(:cumulative) }
  end

  def totals_for(&filter)
    summarize(@rows.select(&filter))
  end

  private

  def summarize(rows)
    bags = summarize_bags(rows)
    rows = rows.select { |row| row[:production]&.positive? }
    tons = rows.sum { |row| row[:production] } * 0.025 if rows.any?
    recorded, missing = rows.partition { |row| row[:limited_haver_shift] || row[:observed_seconds].positive? }
    available = rows.sum { |row| row[:planned_hours] } * 3600.0
    estimated_operation = missing.sum { |row| estimated_operation_seconds(row) }
    estimated_failures = estimated_operation * ESTIMATED_FAILURE_RATE
    failures = recorded.sum { |row| row[:failure_seconds] } + estimated_failures
    operating = recorded.sum { |row| row[:planned_hours] * 3600 - row[:downtime_seconds] } + estimated_operation
    rotating, without_rotation = rows.partition { |row| row[:rotation_seconds].positive? }
    rotation_hours = rotating.sum { |row| row[:rotation_seconds] } / 3600.0
    measured_tons = rotating.sum { |row| row[:production] } * 0.025
    estimates = without_rotation.filter_map do |row|
      hours = fallback_hours(row)
      [ row[:production] * 0.025, hours ] if hours&.positive?
    end
    rate_tons = measured_tons + estimates.sum(&:first)
    rate_hours = rotation_hours + estimates.sum(&:last)
    # Limited operation changes availability, but utilization uses the full shift.
    shift_hours = rows.sum { |row| (row[:finish] - row[:start]) / 3600.0 }
    rate = ratio(rate_tons, rate_hours)
    performance = ratio(rate, @ideal)&.*(100)
    quality = bags[:quality]
    reliability = ratio(operating, operating + failures)&.*(100)
    availability = ratio(operating, available)&.*(100)
    oee = calculate_oee(availability, performance, quality)
    bags.merge(tons: tons, rotation_hours: rotation_hours, measured_tons: measured_tons, rate: rate, performance: performance,
      effective_hours: rate_hours, shift_hours: shift_hours, utilization: ratio(rate_hours, shift_hours)&.*(100),
      rate_tons: rate_tons, rate_hours: rate_hours, estimated_rates: estimates.size,
      availability: availability, reliability: reliability, oee: oee,
      available_hours: available / 3600, operating_hours: operating / 3600,
      operational_stop_hours: [ available - operating - failures, 0 ].max / 3600.0, failure_hours: failures / 3600,
      reports: rows.size, missing_vorne: missing.size, estimated_failure_hours: estimated_failures / 3600,
      limited_shifts: recorded.count { |row| row[:limited_haver_shift] },
      partial_vorne: recorded.count { |row| !row[:limited_haver_shift] && row[:coverage] < 100 })
  end

  def fallback_hours(row)
    return if row[:downtime_seconds] >= row[:planned_hours] * 3600

    declared = row[:hours].to_f
    return declared if declared.positive? && declared <= row[:planned_hours]
    return estimated_operation_seconds(row) / 3600.0 if row[:observed_seconds].zero?
  end

  def estimated_operation_seconds(row)
    # Leave room for estimated failures even when the full shift was declared.
    maximum = row[:planned_hours] * 3600 / (1 + ESTIMATED_FAILURE_RATE)
    declared = row[:hours].to_f * 3600
    declared.positive? ? [ declared, maximum ].min : maximum
  end

  def summarize_bags(rows)
    quantities = {
      good_bags: rows.map { |row| row[:production] },
      broken_bags: rows.map { |row| row[:report].value_for_analytics("sacos_rotos_haver") },
      unrecognized_bags: rows.map { |row| row[:report].value_for_analytics("sacos_no_reconocidos_haver") },
      discarded_bags: rows.map { |row| row[:report].value_for_analytics("sacos_descartados_haver") }
    }
    bag_metrics(quantities)
  end
end
