class HaverDashboard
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

  def pareto_chart
    { labels: pareto_causes.pluck(:label), minutes: pareto_causes.pluck(:minutes), cumulative: pareto_causes.pluck(:cumulative) }
  end

  def totals_for(&filter)
    summarize(@rows.select(&filter))
  end

  private

  def ratio(numerator, denominator)
    numerator / denominator.to_f if numerator && denominator && denominator.positive?
  end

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
    rotating = rows.select { |row| row[:rotation_seconds].positive? }
    rotation_hours = rotating.sum { |row| row[:rotation_seconds] } / 3600.0
    measured_tons = rotating.sum { |row| row[:production] } * 0.025
    rate = ratio(measured_tons, rotation_hours)
    performance = ratio(rate, @ideal)&.*(100)
    quality = bags[:quality]
    reliability = ratio(operating, operating + failures)&.*(100)
    availability = ratio(operating, available)&.*(100)
    oee = availability && performance && quality ? availability * performance * quality / 10_000 : nil
    bags.merge(tons: tons, rotation_hours: rotation_hours, measured_tons: measured_tons, rate: rate, performance: performance,
      availability: availability, reliability: reliability, oee: oee,
      available_hours: available / 3600, operating_hours: operating / 3600,
      operational_stop_hours: [ available - operating - failures, 0 ].max / 3600.0, failure_hours: failures / 3600,
      reports: rows.size, missing_vorne: missing.size, estimated_failure_hours: estimated_failures / 3600,
      limited_shifts: recorded.count { |row| row[:limited_haver_shift] },
      partial_vorne: recorded.count { |row| !row[:limited_haver_shift] && row[:coverage] < 100 })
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
    counts = quantities.transform_values { |values| values.compact.sum if values.any? { |value| !value.nil? } }
    missing_quality = rows.count { |row| %w[sacos_rotos_haver sacos_descartados_haver].any? { |field| row[:report].value_for_analytics(field).nil? } }
    losses = counts.values_at(:broken_bags, :discarded_bags).compact
    total = losses.sum if losses.any?
    loss_rate = ratio(total, counts[:good_bags])&.*(100) if missing_quality.zero? && quantities[:good_bags].none?(&:nil?)
    broken_rate = ratio(counts[:broken_bags], counts[:good_bags])&.*(100) if quantities[:broken_bags].none?(&:nil?) && quantities[:good_bags].none?(&:nil?)
    counts.merge(total_haver: total, quality: loss_rate && 100 - loss_rate,
      broken: broken_rate,
      missing_broken: quantities[:broken_bags].count(nil),
      missing_unrecognized: quantities[:unrecognized_bags].count(nil),
      missing_quality: missing_quality)
  end
end
