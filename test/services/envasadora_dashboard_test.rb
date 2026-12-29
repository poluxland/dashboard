require "test_helper"

class EnvasadoraDashboardTest < ActiveSupport::TestCase
  setup do
    @import = TptImport.create!(filename: "test.xlsx", author_email: "test@msindustrial.cl")
    @date = Date.new(2026, 10, 15)
  end

  def report(date: @date, shift: "TM", production: 100, hours: 2)
    measurements = EnvasadoraReport::SILOS.values.flat_map { |silo| silo[:readings] }.index_with { 10 }
    EnvasadoraReport.create!(measurements.merge(date: date, turno: shift, prodhaver: production, prodvento: 50,
                                               horas_haver: hours, horas_vento: 1, author_email: "test@msindustrial.cl"))
  end

  def event(at:, seconds:, impact: "Parada no planificada", reason: "Cintas Haver")
    @import.tpt_events.create!(source_row: 11, started_at: at, duration_seconds: seconds, impact: impact,
                               production_state: impact == "Correr" ? "Corriendo" : "Abajo", reason: reason,
                               source_fingerprint: SecureRandom.hex)
  end

  def dashboard(params = {})
    EnvasadoraDashboard.new({ from: @date.iso8601, to: @date.iso8601 }.merge(params), default_source: "haver").call
  end

  test "a confirmed short Haver shift uses declared hours without charging startup across neighboring shifts" do
    date = Date.new(2026, 10, 16)
    report(date: date, shift: "TT")
    report(date: date, shift: "TN", production: 3456, hours: 2.5).update!(source_data: { "limited_haver_shift" => true })
    report(date: date.next_day, shift: "TM")
    event(at: Time.utc(2026, 10, 16, 20, 42, 15), seconds: 9.hours.to_i, impact: "No programada", reason: "Inicio de turno")
    event(at: Time.utc(2026, 10, 17, 5, 42, 15), seconds: 3600, impact: "No programada", reason: "Inicio de turno")

    haver = HaverDashboard.new(from: date.iso8601, to: date.next_day.iso8601)
    night = haver.shifts.find { |shift| shift[:shift] == "TN" }
    assert_equal 3456, night[:good_bags]
    assert_in_delta 2.5, night[:available_hours]
    assert_in_delta 250.0 / 9, night[:utilization]
    assert_in_delta 2.5, night[:operating_hours]
    assert_in_delta 0, night[:estimated_failure_hours]
    assert_in_delta 3456 * 0.025 / 2.5, night[:rate]
    assert_equal 1, night[:estimated_rates]
    assert_equal 0, night[:rotation_hours]
    causes = haver.dashboard.pareto.index_by { |cause| cause[:label] }
    assert_in_delta 17.75, causes.fetch("Cierre de turno")[:minutes]
    assert_in_delta 42.25, causes.fetch("Inicio de turno")[:minutes]
    assert_in_delta 60, causes.values.sum { |cause| cause[:minutes] }
    row = haver.dashboard.rows.find { |r| r[:shift] == "TN" }
    assert_empty row[:causes]
    assert_equal 0, row[:observed_seconds]
    assert_equal 9, haver.dashboard.planned_hours_for(row, "horas_vento")
  end

  test "uses latest report per date and shift without adding inventory or other machines" do
    report(production: 900)
    latest = report(production: 120)
    result = dashboard
    assert_equal 120, result.production_total
    assert_equal 1, result.production_shift_count
    assert_equal 1, result.duplicate_report_count
    assert_equal latest, result.rows.sole[:report]
    assert_in_delta 1.5, result.production_per_hour
    assert_nil result.availability
    assert_equal 170, dashboard(source: "ambas").production_total
    assert_equal 50, dashboard(source: "vento").production_total
  end

  test "splits events at shift boundaries and midnight and counts each failure once" do
    %w[TM TT TN].each { |shift| report(shift: shift) }
    event(at: Time.utc(2026, 10, 15, 12, 30), seconds: 3600)
    event(at: Time.utc(2026, 10, 16, 0, 30), seconds: 3600, reason: "Rotativa")
    result = dashboard
    assert_equal 3, result.rows.size
    assert_in_delta 30, result.rows.find { |row| row[:shift] == "TM" }[:downtime_seconds] / 60
    assert_in_delta 30, result.rows.find { |row| row[:shift] == "TT" }[:downtime_seconds] / 60
    assert_in_delta 60, result.rows.find { |row| row[:shift] == "TN" }[:downtime_seconds] / 60
    assert_equal 2, result.pareto.sum { |row| row[:events] }
    assert_in_delta 60, result.mttr
  end

  test "clips events to selected shifts and dates and excludes negatives" do
    report
    event(at: Time.utc(2026, 10, 15, 5, 30), seconds: 7200)
    event(at: Time.utc(2026, 10, 15, 7), seconds: -1)
    result = dashboard(shifts: [ "TM" ])
    assert_in_delta 90, result.mttr
    assert_equal 1, result.negative_count
    assert_equal 1, result.rows.sole[:event_count]
    assert_empty dashboard(weekdays: [ "1" ]).rows
  end

  test "availability uses observed scheduled intervals and does not treat missing coverage as running" do
    report
    event(at: Time.utc(2026, 10, 15, 6), seconds: 3600, impact: "Correr", reason: "Running Normally")
    event(at: Time.utc(2026, 10, 15, 7), seconds: 1800)
    event(at: Time.utc(2026, 10, 15, 7, 15), seconds: 1800)
    event(at: Time.utc(2026, 10, 15, 7, 45), seconds: 900, impact: "No programada", reason: "Colación")
    result = dashboard
    assert_in_delta 100.0 * 60 / 105, result.availability
    assert_in_delta 30.0 / 60, result.mtbf
    assert_in_delta 22.5, result.mttr
    assert_in_delta 100.0 * 2 / 7, result.rows.sole[:coverage]
    assert_in_delta 45, result.rows.sole[:downtime_seconds] / 60
    included = dashboard(exclude_unscheduled: "0")
    assert_in_delta 60, included.rows.sole[:downtime_seconds] / 60
    assert_in_delta result.availability, included.availability
  end

  test "preserves missing versus zero production in tables and averages" do
    report(production: 0)
    event(at: Time.utc(2026, 10, 15, 15), seconds: 600)
    result = dashboard
    assert_equal 0, result.production_total
    assert_equal 1, result.production_shift_count
    assert_nil result.rows.find { |row| row[:shift] == "TT" }
    assert_equal 0, result.tpt_only_count
    assert_equal 1, result.production_only_count
    assert_equal 0, result.charts[:weekday][:datasets].find { |series| series[:label] == "TM" }[:data][3]
    assert_nil result.charts[:weekday][:datasets].find { |series| series[:label] == "TT" }[:data][3]
  end

  test "does not inflate production per hour when some producing shifts lack hours" do
    report(shift: "TM", production: 100, hours: 2)
    report(shift: "TT", production: 200, hours: 0)
    result = dashboard
    assert_equal 300, result.production_total
    assert_equal 1, result.missing_hours_count
    assert_nil result.production_per_hour
  end

  test "excludes Missing Reason without changing production or the original event" do
    report(production: 100)
    event(at: Time.utc(2026, 10, 15, 6), seconds: 3600, impact: "Correr", reason: "Running Normally")
    event(at: Time.utc(2026, 10, 15, 7), seconds: 1800, reason: "Cintas Haver")
    event(at: Time.utc(2026, 10, 15, 7, 30), seconds: 3600, reason: " Missing reason ")
    result = dashboard
    assert_equal 100, result.production_total
    assert_equal 1, result.rows.sole[:event_count]
    assert_in_delta 90 * 60, result.rows.sole[:observed_seconds]
    assert_in_delta 100.0 * 2 / 3, result.availability
    assert_in_delta 1, result.mtbf
    assert_in_delta 30, result.mttr
    assert_equal [ "Cintas Haver" ], result.charts[:pareto][:labels]
    assert_equal "Cintas Haver", result.rows.sole[:major_cause].first
    assert_equal 30, dashboard(pareto: "impact").pareto.sole[:minutes]
    assert @import.tpt_events.exists?(reason: " Missing reason ")
    assert_equal 3, @import.tpt_events.count
  end

  test "pareto retains remaining causes as Others and cumulative totals reconcile" do
    report
    7.times { |number| event(at: Time.utc(2026, 10, 15, 8) + number * 60, seconds: 60, reason: "Razón #{number}") }
    result = dashboard(top: "5")
    assert_equal 6, result.pareto.size
    assert_equal "Otros (2)", result.pareto.last[:label]
    assert_in_delta 7, result.pareto.sum { |row| row[:minutes] }
    assert_in_delta 100, result.pareto.last[:cumulative]
  end

  test "counts only portions overlapping reported shifts without changing the source event" do
    report(shift: "TM")
    report(shift: "TN")
    original = event(at: Time.utc(2026, 10, 15, 12, 30), seconds: 9.hours)
    result = dashboard
    assert_equal %w[TN TM], result.rows.map { |row| row[:shift] }
    assert_equal 0, result.tpt_only_count
    assert_in_delta 3600, result.rows.sum { |row| row[:observed_seconds] }
    assert_in_delta 60, result.pareto.sole[:minutes]
    assert_equal 1, result.pareto.sole[:events]
    assert_in_delta 60, result.mttr
    assert_equal 9.hours, original.reload.duration_seconds
    assert_equal 1, @import.tpt_events.count
  end

  test "assigns complete recorded days using the variable weekday shift boundaries" do
    expected_hours = { 12 => { "TM" => 8, "TT" => 8, "TN" => 8 },
                       13 => { "TM" => 7, "TT" => 9, "TN" => 8 },
                       14 => { "TM" => 7, "TT" => 9, "TN" => 8 },
                       15 => { "TM" => 7, "TT" => 8, "TN" => 9 },
                       16 => { "TM" => 7, "TT" => 8, "TN" => 9 } }
    expected_hours.each do |day, shifts|
      date = Date.new(2026, 10, day)
      shifts.each_key { |shift| report(date: date, shift: shift) }
      event(at: Time.utc(2026, 10, day, 6), seconds: 24.hours, impact: "Correr")
      result = dashboard(from: date.iso8601, to: date.iso8601)
      assert_equal 3, result.rows.size
      result.rows.each do |row|
        assert_equal date, row[:date]
        assert_equal shifts.fetch(row[:shift]), row[:planned_hours]
        assert_in_delta shifts.fetch(row[:shift]).hours, row[:observed_seconds]
        assert_in_delta 100, row[:coverage]
      end
      assert_in_delta 100, result.availability
    end
  end

  test "machine summaries use each machines production hours and mass" do
    report(production: 900)
    latest = report(production: 100, hours: 2)
    latest.update!(prodbb: 10, horas_bigbag: 2)
    report(shift: "TT", production: 200, hours: 4).update!(prodbb: 20, horas_bigbag: 4)
    machines = dashboard.machine_summaries.index_by { |machine| machine[:label] }
    assert_equal 300, machines["Haver"][:total]
    assert_in_delta 1.25, machines["Haver"][:tons_per_hour]
    assert_equal 100, machines["Ventomatic"][:total]
    assert_in_delta 1.25, machines["Ventomatic"][:tons_per_hour]
    assert_equal 30, machines["Bigbag"][:total]
    assert_in_delta 7.5, machines["Bigbag"][:tons_per_hour]
    assert_in_delta 3, machines["Bigbag"][:average_hours]
    assert_in_delta 7.5, machines["Bigbag"][:average_shift_hours]
    assert_equal 2, machines["Haver"][:reported_shifts]
    assert_equal 100, dashboard(shifts: [ "TM" ]).machine_summaries.first[:total]
  end

  test "stock averages use snapshots not summed stock and ignore duplicate reports" do
    report.update!(extrsacos: 900)
    first = report
    first.update!(extrsacos: 10)
    second = report(shift: "TT")
    second.update!(extrsacos: 30)
    stock = dashboard.stock_summaries.find { |value| value[:product] == "Extra" }
    assert_equal 2, stock[:count]
    assert_in_delta 20, stock[:floor]
    assert_in_delta (first.inventory["Extra"][:total] + second.inventory["Extra"][:total]) / 2.0, stock[:total]
  end

  test "incomplete historic hours and stock stay missing rather than zero" do
    record = report
    record.update_columns(source_fingerprint: "dashboard-partial", source_data: { "present_fields" => [ "prodhaver", "horas_haver" ], "invalid_fields" => [ "horas_haver" ] })
    result = dashboard
    assert_nil result.machine_summaries.first[:tons_per_hour]
    assert_nil result.machine_summaries.first[:average_hours]
    assert_nil result.machine_summaries.last[:total]
    assert result.stock_summaries.all? { |stock| stock[:total].nil? && stock[:count].zero? }
  end

  test "rejects invalid dates and reversed periods" do
    assert_raises(EnvasadoraDashboard::InvalidFilter) { dashboard(from: "2026-02-30") }
    assert_raises(EnvasadoraDashboard::InvalidFilter) { dashboard(from: "2026-10-16", to: "2026-10-15") }
  end

  test "TN belongs to start date and Saturday TM coverage uses six programmed hours" do
    report(shift: "TN")
    report(date: Date.new(2026, 10, 17), shift: "TM")
    event(at: Time.utc(2026, 10, 16, 1), seconds: 3600)
    result = EnvasadoraDashboard.new({ from: "2026-10-15", to: "2026-10-15", shifts: [ "TN" ] }, default_source: "haver").call
    assert_equal @date, result.rows.sole[:date]
    assert_equal "TN", result.rows.sole[:shift]
    event(at: Time.utc(2026, 10, 17, 6), seconds: 8.hours, impact: "Correr", reason: "Running Normally")
    saturday = EnvasadoraDashboard.new({ from: "2026-10-17", to: "2026-10-17" }, default_source: "haver").call
    assert_equal 6, saturday.rows.sole[:planned_hours]
    assert_equal 100, saturday.rows.sole[:coverage]
    assert_equal 100, saturday.availability
    event(at: Time.utc(2026, 10, 17, 12), seconds: 3600)
    after_schedule = EnvasadoraDashboard.new({ from: "2026-10-17", to: "2026-10-17" }, default_source: "haver").call
    assert_nil after_schedule.mttr
    assert_equal 100, after_schedule.availability
  end
end
