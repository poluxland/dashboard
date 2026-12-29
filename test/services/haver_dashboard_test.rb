require "test_helper"

class HaverDashboardTest < ActiveSupport::TestCase
  setup do
    @date = Date.new(2026, 11, 14)
    measurements = EnvasadoraReport::SILOS.values.flat_map { |silo| silo[:readings] }.index_with(10)
    @report = EnvasadoraReport.create!(measurements.merge(date: @date, turno: "TM", author_email: "test@msindustrial.cl", prodhaver: 8000, horas_haver: 4, sacos_rotos_haver: 80, sacos_descartados_haver: 0))
    imported = TptImport.create!(filename: "haver.xlsx", author_email: "test@msindustrial.cl")
    [ [ 6, 4, "Correr", "Running Normally" ], [ 10, 1, "Parada planificada", "Intervención o Revisión" ], [ 11, 1, "Parada no planificada", "Cintas Haver" ] ].each do |hour, duration, impact, reason|
      imported.tpt_events.create!(started_at: Time.utc(2026, 11, 14, hour), duration_seconds: duration * 3600, impact: impact, reason: reason, production_state: "Estado", source_row: hour, source_fingerprint: SecureRandom.hex)
    end
  end

  def dashboard(ideal: "50")
    HaverDashboard.new(period: "7", ideal: ideal)
  end

  test "splits Vorne startup at the scheduled shift boundary without duplicating the stop" do
    TptEvent.delete_all
    monday = Date.new(2026, 11, 16)
    @report.update!(date: monday)
    @report.dup.tap { |report| report.turno = "TT" }.save!
    event = TptImport.first.tpt_events.create!(started_at: Time.utc(2026, 11, 16, 13, 42, 15),
      duration_seconds: 3975, impact: "No programada", reason: "Inicio de turno",
      production_state: "Sin producción", source_row: 1, source_fingerprint: SecureRandom.hex)
    result = dashboard
    causes = result.pareto_causes.index_by { |cause| cause[:label] }
    assert_in_delta 17.75, causes.fetch("Cierre de turno")[:minutes]
    assert_in_delta 48.5, causes.fetch("Inicio de turno")[:minutes]
    assert_equal 1, causes.values.sum { |cause| cause[:events] }
    assert_in_delta 100, causes.values.sum { |cause| cause[:percentage] }
    assert_equal "Inicio de turno", event.reload.reason
    event.update!(reason: "Otra causa")
    baseline = dashboard
    assert_equal baseline.totals, result.totals
    assert_in_delta baseline.pareto_causes.sole[:minutes], causes.values.sum { |cause| cause[:minutes] }
    event.update!(reason: "Inicio de turno", started_at: Time.utc(2026, 11, 16, 14))
    assert_equal "Inicio de turno", dashboard.pareto_causes.sole[:label]
  end

  test "counts stops strictly longer than five minutes while retaining every minute" do
    TptEvent.delete_all
    [ 299, 300, 300.001 ].each_with_index do |seconds, index|
      TptImport.first.tpt_events.create!(started_at: Time.utc(2026, 11, 14, 6) + index.hours, duration_seconds: seconds,
        impact: "Parada no planificada", reason: "Cintas", production_state: "Abajo",
        source_row: index + 1, source_fingerprint: SecureRandom.hex)
    end
    result = dashboard
    assert_equal 1, result.pareto_causes.sole[:events]
    assert_equal 1, result.dashboard.rows.sole[:event_count]
    assert_in_delta 899.001, result.pareto_causes.sole[:minutes] * 60
    assert_in_delta 899.001, result.dashboard.rows.sole[:downtime_seconds]
  end

  test "effective rate counts slow rotation once and respects the shift boundary" do
    TptEvent.delete_all
    [ [ 5, 3 ], [ 7, 2 ] ].each do |hour, duration|
      TptImport.first.tpt_events.create!(started_at: Time.utc(2026, 11, 14, hour), duration_seconds: duration * 3600,
        impact: "Correr", reason: "Slow and/or Small Stops", production_state: "Corriendo lento",
        source_row: hour, source_fingerprint: SecureRandom.hex)
    end
    result = dashboard(ideal: "60")
    assert_in_delta 3, result.totals[:rotation_hours]
    assert_in_delta 200.0 / 3, result.days.sole[:rate]
    assert_in_delta 200.0 / 3 / 60 * 100, result.totals[:performance]
  end

  test "Missing Reason is excluded from downtime and reliability" do
    TptEvent.find_by!(reason: "Cintas Haver").update!(reason: "Missing Reason")
    summary = dashboard.totals
    assert_in_delta 0, summary[:failure_hours]
    assert_in_delta 100, summary[:reliability]
    assert_in_delta 100.0 * 5 / 6, summary[:availability]
    assert_in_delta 50, summary[:rate]
  end

  test "quality subtracts broken and discarded bags from reported good production" do
    @report.update!(sacos_descartados_haver: 120, sacos_no_reconocidos_haver: 52)
    summary = dashboard.totals
    assert_equal 8000, summary[:good_bags]
    assert_equal 80, summary[:broken_bags]
    assert_equal 120, summary[:discarded_bags]
    assert_equal 52, summary[:unrecognized_bags]
    assert_equal 200, summary[:total_haver]
    assert_in_delta 97.5, summary[:quality]
    assert_in_delta 65, summary[:oee]
    @report.update!(sacos_descartados_haver: nil)
    assert_nil dashboard.totals[:quality]
    assert_equal 80, dashboard.totals[:total_haver]
    assert_equal 1, dashboard.totals[:missing_quality]
  end

  test "retains losses without good production without changing operating indicators" do
    idle = @report.dup
    idle.assign_attributes(date: @date - 1, prodhaver: 0, horas_haver: 0, sacos_rotos_haver: 4)
    idle.save!
    result = dashboard
    assert_equal 84, result.totals[:total_haver]
    assert_equal 8000, result.totals[:good_bags]
    assert_in_delta 98.95, result.totals[:quality]
    assert_in_delta 100 * 4.0 / 6, result.totals[:availability]
    assert_equal 1, result.totals[:reports]
    day = result.days.find { |row| row[:date] == idle.date }
    assert_equal 4, day[:total_haver]
    assert_nil day[:quality]
    assert_nil day[:availability]
  end

  test "shows reported counts with partial coverage while leaving period quality unknown" do
    copy = @report.dup
    copy.assign_attributes(date: @date - 1, sacos_rotos_haver: nil, sacos_no_reconocidos_haver: 52, sacos_descartados_haver: nil)
    copy.save!
    summary = dashboard.totals
    assert_equal 16000, summary[:good_bags]
    assert_equal 80, summary[:broken_bags]
    assert_equal 52, summary[:unrecognized_bags]
    assert_equal 80, summary[:total_haver]
    assert_equal 1, summary[:missing_quality]
    assert_nil summary[:quality]
    assert_nil summary[:broken]
    assert_nil summary[:discarded]
    assert_nil summary[:oee]
  end

  test "subtracts maintenance and failures for availability and OEE" do
    summary = dashboard.totals
    assert_in_delta 200, summary[:tons]
    assert_in_delta 50, summary[:rate]
    assert_in_delta 100, summary[:performance]
    assert_in_delta 100 * 4.0 / 6, summary[:availability]
    assert_in_delta 80, summary[:reliability]
    assert_in_delta 1, summary[:broken]
    assert_equal 0, summary[:discarded]
    assert_in_delta 99, summary[:quality]
    assert_in_delta 66, summary[:oee]
    assert_equal [ @date ], dashboard.days.map { |day| day[:date] }
  end

  test "uses confirmed ideal by default and preserves unknown broken bags" do
    assert_in_delta 66, dashboard(ideal: nil).totals[:oee]
    assert_in_delta 100, dashboard(ideal: nil).totals[:performance]
    @report.update!(sacos_rotos_haver: nil)
    assert_nil dashboard.totals[:quality]
    assert_nil dashboard.totals[:broken]
    assert_nil dashboard.totals[:oee]
  end

  test "effective rate uses only measured running time even with partial coverage" do
    TptEvent.where(impact: "Parada planificada").delete_all
    TptEvent.find_by!(impact: "Correr").update!(duration_seconds: 3600)
    summary = dashboard.totals
    assert_in_delta 6, summary[:available_hours]
    assert_in_delta 100 * 5.0 / 6, summary[:availability]
    assert_in_delta 100 * 5.0 / 6, summary[:reliability]
    assert_in_delta 200, summary[:rate]
    assert_equal 1, summary[:partial_vorne]
    @report.update!(horas_haver: 3)
    assert_equal summary, dashboard.totals
  end

  test "excludes shifts without Haver production from table charts and totals" do
    idle = @report.dup
    idle.assign_attributes(date: @date - 1, prodhaver: 0, horas_haver: 2, sacos_rotos_haver: nil)
    idle.save!
    unknown = idle.dup
    unknown.assign_attributes(date: @date - 2, source_fingerprint: "missing-production", source_data: { "present_fields" => [] })
    unknown.save!
    result = dashboard
    assert_equal 1, result.shifts.size
    assert_equal @date, result.shifts.sole[:date]
    assert_equal [ @date ], result.days.map { |day| day[:date] }
    assert_equal 1, result.totals[:reports]
    assert_in_delta 50, result.totals[:rate]
    assert_in_delta 1, result.totals[:broken]
    assert_in_delta 66, result.totals[:oee]
  end

  test "keeps separate shift values and comments while aggregating chart days" do
    @report.update!(date: @date - 1, comentarios_haver: "Turno mañana")
    afternoon = @report.dup
    afternoon.assign_attributes(turno: "TT", prodhaver: 2000, horas_haver: 1, comentarios_haver: "Turno tarde")
    afternoon.save!
    result = dashboard
    assert_equal 2, result.shifts.size
    morning = result.shifts.find { |row| row[:shift] == "TM" }
    evening = result.shifts.find { |row| row[:shift] == "TT" }
    assert_equal @date - 1, morning[:date]
    assert_in_delta 200, morning[:tons]
    assert_in_delta 50, evening[:tons]
    assert_equal "Turno mañana", morning[:comment]
    assert_equal "Turno tarde", evening[:comment]
    assert_in_delta 250, result.days.find { |day| day[:date] == @date - 1 }[:tons]
    assert_in_delta 250, result.totals[:tons]
  end

  test "period ratios use totals instead of daily averages" do
    @report.update!(sacos_rotos_haver: 0)
    copy = @report.dup
    copy.assign_attributes(date: @date - 1, prodhaver: 2000, sacos_rotos_haver: 200, horas_haver: 1)
    copy.save!
    assert_in_delta 2, dashboard.totals[:broken]
    TptImport.first.tpt_events.create!(started_at: Time.utc(2026, 11, 13, 6), duration_seconds: 7.hours.to_i,
      impact: "Correr", reason: "Running Normally", production_state: "Estado", source_row: 98, source_fingerprint: SecureRandom.hex)
    assert_in_delta 250.0 / 11, dashboard.totals[:rate]
    assert_in_delta 11.0 / 13 * 100, dashboard.totals[:availability]
    assert_in_delta 11.0 / 12 * 100, dashboard.totals[:reliability]
  end

  test "rejects invalid filters and negative or fractional bag counts" do
    assert_raises(HaverDashboard::InvalidFilter) { dashboard(ideal: "0") }
    @report.sacos_rotos_haver = -1
    assert_not @report.valid?
    @report.sacos_rotos_haver = "1.5"
    assert_not @report.valid?
  end

  test "estimates missing shifts and weights their times with recorded shifts" do
    copy = @report.dup
    copy.assign_attributes(date: @date - 1, horas_haver: 2)
    copy.save!
    result = dashboard
    missing = result.shifts.find { |row| row[:date] == copy.date }
    assert_in_delta 100, missing[:rate]
    assert_in_delta 99 * 4.0 / 7, missing[:oee]
    assert_equal 1, missing[:estimated_rates]
    assert_in_delta 100 / 1.15, missing[:reliability]
    assert_in_delta 200.0 / 7, missing[:availability]
    assert_in_delta 0.3, missing[:estimated_failure_hours]
    assert_in_delta 4.7, missing[:operational_stop_hours]
    assert_equal 1, result.totals[:missing_vorne]
    assert_in_delta 400, result.totals[:tons]
    assert_in_delta 400.0 / 6, result.totals[:rate]
    assert_in_delta 4, result.totals[:rotation_hours]
    assert_in_delta 6, result.totals[:rate_hours]
    assert_in_delta 600.0 / 13, result.totals[:utilization]
    assert_in_delta 600.0 / 7.3, result.totals[:reliability]
    assert_in_delta 600.0 / 13, result.totals[:availability]
    assert result.totals[:oee].positive?
  end

  test "estimates fit the shift even without valid declared hours and yield to real data" do
    TptEvent.delete_all
    [ 0, 6 ].each do |hours|
      @report.update!(horas_haver: hours)
      summary = dashboard.totals
      assert_in_delta 6 / 1.15, summary[:operating_hours]
      assert_in_delta 100 / 1.15, summary[:availability]
      assert_in_delta 100 / 1.15, summary[:reliability]
      assert_in_delta 200.0 / (hours.zero? ? 6 / 1.15 : 6), summary[:rate]
      assert_equal 1, summary[:estimated_rates]
      assert summary[:oee].positive?
      assert_in_delta 0, summary[:operational_stop_hours]
      assert_empty dashboard.dashboard.pareto
    end
    TptImport.first.tpt_events.create!(started_at: Time.utc(2026, 11, 14, 6), duration_seconds: 6.hours.to_i,
      impact: "Correr", reason: "Running Normally", production_state: "Estado", source_row: 1, source_fingerprint: SecureRandom.hex)
    summary = dashboard.totals
    assert_equal 0, summary[:missing_vorne]
    assert_equal 0, summary[:estimated_failure_hours]
    assert_equal 0, summary[:estimated_rates]
    assert_in_delta 100, summary[:reliability]
    assert_in_delta 100, summary[:availability]
    assert_in_delta 200.0 / 6, summary[:rate]
  end

  test "LCA and PTM use the same effective time for an eight hour shift" do
    date = Date.new(2026, 11, 16)
    @report.update!(date: date, prodhaver: 15_600, horas_haver: 3)
    source = TptImport.first
    [ [ 0, 390, "Correr", "Running Normally" ], [ 390, 30, "Parada no planificada", "Cintas Haver" ],
      [ 410, 40, "No programada", "Colación" ], [ 450, 30, "Parada planificada", "Mantenimiento" ] ].each do |start, minutes, impact, reason|
      source.tpt_events.create!(started_at: Time.utc(2026, 11, 16, 6) + start.minutes, duration_seconds: minutes * 60,
        impact: impact, reason: reason, production_state: "Estado", source_row: start + 100, source_fingerprint: SecureRandom.hex)
    end
    PtmReport.create!(date: date, shift: "TM", production: 15_600, author_email: "test@msindustrial.cl",
      ptm_events_attributes: [ { equipment: "Radimat", minutes: 30, stop_type: "failure" },
        { equipment: "Radimat", minutes: 60, stop_type: "other" } ])
    ptm = PtmDashboard.new(date_range: date..date)
    haver = dashboard
    summary = haver.totals
    assert_includes haver.dashboard.pareto.pluck(:label), "Colación"
    assert_in_delta 6.5, summary[:operating_hours]
    assert_in_delta 1, summary[:operational_stop_hours]
    assert_in_delta 0.5, summary[:failure_hours]
    assert_in_delta 60, summary[:rate]
    assert_in_delta 81.25, summary[:availability]
    assert_in_delta 92.85714, summary[:reliability]
    assert_in_delta ptm.totals[:rate], summary[:rate]
    assert_in_delta ptm.totals[:available], summary[:availability]
    assert_in_delta ptm.reliability, summary[:reliability]
  end

  test "a fully stopped extra shift has no hourly rate and counts overlapping stops once" do
    @report.update!(turno: "TN")
    TptImport.first.tpt_events.create!(started_at: Time.utc(2026, 11, 14, 21), duration_seconds: 7.hours.to_i,
      impact: "No programada", reason: "Aseo", production_state: "Estado", source_row: 99, source_fingerprint: SecureRandom.hex)
    summary = dashboard.totals
    assert_in_delta 6, summary[:available_hours]
    assert_in_delta 0, summary[:availability]
    assert_in_delta 0, summary[:utilization]
    assert_nil summary[:rate]
    assert_nil summary[:reliability]
  end

  test "reuses envasadora Pareto and excludes events from nonproducing shifts" do
    expected = EnvasadoraDashboard.new({ period: "7" }, default_source: "haver").call.pareto
    assert_equal expected, dashboard.dashboard.pareto
    idle = @report.dup
    idle.assign_attributes(date: @date - 1, prodhaver: 0)
    idle.save!
    TptImport.first.tpt_events.create!(started_at: Time.utc(2026, 11, 13, 6), duration_seconds: 3600,
      impact: "Parada no planificada", reason: "Turno sin producción", production_state: "Estado", source_row: 99, source_fingerprint: SecureRandom.hex)
    result = dashboard.dashboard.pareto
    assert_equal expected, result
    assert_in_delta 100, result.last[:cumulative]
  end
end
