require "test_helper"

class PtmReportsControllerTest < ActionDispatch::IntegrationTest
  test "requires login" do
    get ptm_reports_path
    assert_redirected_to login_path
  end

  test "dashboard and nested form render and save" do
    sign_in_with_google
    get ptm_reports_path
    assert_response :success
    assert_select "canvas", count: 6
    assert_select "#ptm-availability .h4", text: "—"
    assert_select "#ptm-reliability .h4", text: "—"
    get new_ptm_report_path
    assert_response :success
    assert_select "template", count: 1
    assert_difference "PtmReport.count" do
      post ptm_reports_path, params: { ptm_report: { date: "2026-11-17", shift: "TM", production: 3000,
        ptm_events_attributes: {
          "0" => { equipment: "Mnatenimiento", reason: "Revisión", minutes: 30, stop_type: "other" },
          "1" => { equipment: "Radimat", reason: "Sensor", minutes: 30, stop_type: "failure" }
        } } }
    end
    assert_redirected_to ptm_reports_path(period: "month")
    assert_equal "Mantenimiento", PtmReport.last.ptm_events.first.equipment
    get ptm_reports_path(period: "all")
    assert_response :success
    assert_select "td", text: "Mantenimiento", count: 0
    assert_select ".card-body .small", text: "3.000 sacos"
    assert_select ".card-body .small", text: "375 sacos/h"
    assert_select "td .small", text: "3.000 sacos"
    assert_select "#ptm-availability .h4", text: "87,5%"
    assert_select "#ptm-availability p.small", text: "(Tiempo total − tiempo de paro) ÷ tiempo total × 100"
    assert_select "#ptm-reliability .h4", text: "93,3%"
    assert_select "#ptm-reliability p.small", text: "Horas de operación ÷ (horas de operación + horas de falla) × 100"
    get edit_ptm_report_path(PtmReport.last)
    assert_response :success
  end

  test "reliability only uses producing shifts with classified stops and usable durations" do
    base = { date: Date.current, author_email: "prueba", production: 1000 }
    PtmReport.create!(**base, shift: "TM", ptm_events_attributes: [
      { equipment: "Radimat", minutes: 30, stop_type: "failure" }
    ])
    PtmReport.create!(**base, shift: "TT", ptm_events_attributes: [
      { equipment: "Radimat", minutes: 30, stop_type: "failure" },
      { equipment: "Otra", minutes: 30 }
    ])
    PtmReport.create!(**base.merge(production: 0), shift: "TN", ptm_events_attributes: [
      { equipment: "Radimat", minutes: 30, stop_type: "failure" }
    ])
    PtmReport.create!(**base.merge(date: Date.current.yesterday), shift: "TM", source_key: "incomplete", ptm_events_attributes: [
      { equipment: "Radimat", stop_type: "failure" }
    ])
    PtmReport.create!(**base.merge(date: Date.current.yesterday), shift: "TT")

    result = PtmDashboard.new("all").reliability
    assert_equal 2, result[:coverage]
    assert_equal 1, result[:failures]
    assert_in_delta 15.5 / (15.5 + 0.5) * 100, result[:percentage], 0.001
  end

  test "reliability reports 100 percent without failures and is undefined with a zero denominator" do
    report = PtmReport.create!(date: Date.current, shift: "TM", author_email: "prueba", production: 1000)
    assert_equal 100.0, PtmDashboard.new("all").reliability[:percentage]

    stop = report.ptm_events.create!(equipment: "Radimat", minutes: 240, stop_type: "failure")
    assert_equal 50.0, PtmDashboard.new("all").reliability[:percentage]

    stop.update!(minutes: 480, stop_type: "other")
    result = PtmDashboard.new("all").reliability
    assert_equal 1, result[:coverage]
    assert_nil result[:percentage]
  end

  test "duplicate shifts rejected and imported records protected" do
    sign_in_with_google
    report = PtmReport.create!(date: Date.current, shift: "TN", source_key: "imported", author_email: "import")
    get edit_ptm_report_path(report)
    assert_redirected_to ptm_reports_path
    assert_no_difference "PtmReport.count" do
      post ptm_reports_path, params: { ptm_report: { date: Date.current, shift: "TN", production: 0 } }
    end
    assert_response :unprocessable_entity
  end
end
