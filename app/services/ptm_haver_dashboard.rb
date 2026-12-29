class PtmHaverDashboard
  Period = Data.define(:from, :to, :pareto)
  attr_reader :dashboard, :ideal, :days, :shifts, :totals, :pareto_causes

  def initialize(range = nil, ideal = nil)
    @ideal = HaverDashboard.parse_ideal(ideal)
    @source = PtmDashboard.new("30", date_range: range)
    @dashboard = Period.new(@source.from, @source.to, causes)
    @pareto_causes = dashboard.pareto.first(HaverDashboard::PARETO_LIMIT)
    @days = @source.reports.group_by(&:date).sort.map do |date, rows|
      summarize(rows).merge(date: date)
    end
    @shifts = @source.reports.map do |row|
      summarize([ row ]).merge(date: row.date, shift: row.shift)
    end
    @totals = summarize(@source.reports)
  end

  def pareto_chart
    { labels: pareto_causes.pluck(:label), minutes: pareto_causes.pluck(:minutes), cumulative: pareto_causes.pluck(:cumulative) }
  end

  private

  def causes
    counts = @source.reports.flat_map(&:ptm_events).select { |event| event.minutes.to_f > 5 }
      .map { |event| event.reason.presence || "Sin informar" }.tally
    rows = @source.pareto(:reason)
    total = rows.sum { |row| row[:minutes] }
    rows.map do |row|
      row.merge(events: counts.fetch(row[:label], 0), percentage: total.positive? ? row[:minutes] * 100 / total : 0)
    end
  end

  def summarize(rows)
    values = @source.totals(rows)
    measured = rows.select { |row| row.production.present? && row.usable_times? }
    hours = measured.sum { |row| PtmReport::SHIFT_MINUTES - row.stopped_minutes }.fdiv(60)
    { tons: values[:tons], good_bags: values[:sacks], rate: values[:rate]&.to_f,
      performance: values[:rate]&.*(100.0 / ideal), availability: values[:available]&.to_f,
      reliability: @source.reliability(rows)&.to_f, rotation_hours: hours,
      measured_tons: measured.sum(&:production) * PtmReport::TONS_PER_SACK,
      limited_shifts: 0, missing_vorne: 0, missing_quality: 0, missing_unrecognized: 0,
      broken: nil, quality: nil, oee: nil, broken_bags: nil, discarded_bags: nil, unrecognized_bags: nil }
  end
end
