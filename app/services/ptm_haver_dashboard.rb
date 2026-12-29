class PtmHaverDashboard
  include HaverQuality

  DEFAULT_IDEAL = 30.0
  Period = Data.define(:from, :to, :pareto)
  attr_reader :dashboard, :ideal, :days, :shifts, :totals, :pareto_causes

  def initialize(range = nil, ideal = nil)
    @ideal = HaverDashboard.parse_ideal(ideal.presence || DEFAULT_IDEAL)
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

  def failure_pareto
    causes(@source.reports.flat_map(&:ptm_events).select do |event|
      event.stop_type == "failure" && !HaverPareto.excluded?(event.reason) && !HaverPareto.excluded?(event.equipment)
    end)
  end

  def pareto_chart
    { labels: pareto_causes.pluck(:label), minutes: pareto_causes.pluck(:minutes), cumulative: pareto_causes.pluck(:cumulative) }
  end

  private

  def causes(events = @source.reports.flat_map(&:ptm_events))
    counts = events.select { |event| event.minutes.to_f > 5 }
      .map { |event| event.reason.presence || "Sin informar" }.tally
    rows = @source.pareto(:reason, events: events)
    total = rows.sum { |row| row[:minutes] }
    rows.map do |row|
      row.merge(events: counts.fetch(row[:label], 0), percentage: total.positive? ? row[:minutes] * 100 / total : 0)
    end
  end

  def summarize(rows)
    values = @source.totals(rows)
    timed = rows.select(&:usable_times?)
    shift_hours = timed.size * PtmReport::SHIFT_HOURS
    effective_hours = shift_hours - timed.sum(&:stopped_minutes).to_f / 60
    measured = timed.select { |row| row.production.present? }
    hours = measured.sum { |row| PtmReport::SHIFT_MINUTES - row.stopped_minutes }.fdiv(60)
    bags = bag_metrics(good_bags: rows.map(&:production), broken_bags: rows.map(&:broken_bags),
      discarded_bags: rows.map(&:discarded_bags), unrecognized_bags: rows.map(&:unrecognized_bags))
    availability = values[:available]&.to_f
    performance = values[:rate]&.to_f&.*(100.0 / ideal)
    bags.merge(tons: values[:tons], rate: values[:rate]&.to_f, performance: performance, availability: availability,
      effective_hours: effective_hours, shift_hours: shift_hours, utilization: ratio(effective_hours, shift_hours)&.*(100),
      oee: calculate_oee(availability, performance, bags[:quality]),
      reliability: @source.reliability(rows)&.to_f, rotation_hours: hours,
      measured_tons: measured.sum(&:production) * PtmReport::TONS_PER_SACK,
      limited_shifts: 0, missing_vorne: 0)
  end
end
