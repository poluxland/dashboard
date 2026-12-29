require "test_helper"

class PtmReportsControllerTest < ActionDispatch::IntegrationTest
  test "PTM bag counts feed Haver quality and OEE on create and edit" do
    sign_in_with_google
    day = Date.yesterday
    get new_ptm_report_path
    PtmReport::BAG_FIELDS.each_key do |key|
      assert_select "input#ptm_report_#{key}[type=number][min='0'][step='1']"
    end
    post ptm_reports_path, params: { ptm_report: { date: day, shift: "TM", production: 9600,
      broken_bags: 48, discarded_bags: 144, unrecognized_bags: 9 } }
    assert_response :redirect
    report = PtmReport.find_by!(date: day, shift: "TM")
    get edit_ptm_report_path(report)
    assert_select "input#ptm_report_unrecognized_bags[value='9']"
    get haver_dashboard_path(plant: "ptm", from: day, to: day)
    assert_response :success
    row = JSON.parse(css_select("[data-haver-dashboard-days-value]").first["data-haver-dashboard-days-value"]).sole
    assert_equal [ 48, 144, 9 ], row.values_at("broken_bags", "discarded_bags", "unrecognized_bags")
    assert_in_delta 98, row["quality"]
    assert_in_delta 30, row["rate"]
    assert_in_delta 98, row["oee"]
    assert_in_delta 0.5, row["broken"]
    assert_in_delta 1.5, row["discarded"]
    assert_select "dt", text: "Sacos descartados"
    patch ptm_report_path(report), params: { ptm_report: { broken_bags: 0, discarded_bags: 0, unrecognized_bags: "" } }
    assert_response :redirect
    totals = PtmHaverDashboard.new(day..day).totals
    assert_equal [ 100, 100, nil ], totals.values_at(:quality, :oee, :unrecognized_bags)
    patch ptm_report_path(report), params: { ptm_report: { broken_bags: -1, discarded_bags: "1.5" } }
    assert_response :unprocessable_entity
    assert_equal 0, report.reload.broken_bags
    PtmReport.create!(date: day, shift: "TT", production: 100, author_email: report.author_email)
    totals = PtmHaverDashboard.new(day..day).totals
    assert_nil totals[:quality]
    assert_nil totals[:oee]
    assert_equal 1, totals[:missing_quality]
  end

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
    assert_select "#ptm-rate .small", text: "428,6 sacos/h"
    assert_select "#ptm-rate button[aria-pressed=true]", text: "-F -O"
    assert_select "td .small", text: "3.000 sacos"
    assert_select "#ptm-availability .h4", text: "87,5%"
    assert_select "#ptm-availability p.small", text: "(Turno − fallas − detenciones operacionales) ÷ turno × 100"
    assert_select "#ptm-reliability .h4", text: "93,3%"
    assert_select "#ptm-reliability p.small", text: "h operación ÷ (h operación + h falla) × 100"
    get edit_ptm_report_path(PtmReport.last)
    assert_response :success
  end

  test "the card includes all rate modes for the current period while the chart uses running hours" do
    sign_in_with_google
    date = Date.current.iso8601
    PtmReport.create!(date: date, shift: "TM", author_email: "prueba", production: 3600,
      ptm_events_attributes: [
        { equipment: "Radimat", minutes: 60, stop_type: "failure" },
        { equipment: "Mantenimiento", minutes: 30, stop_type: "other" },
        { equipment: "Otro", minutes: 30 }
      ])

    get ptm_reports_path, params: { from: date, to: date, rate: "full_shift" }
    assert_response :success
    assert_select "#ptm-rate button[aria-pressed=true]", text: "+O +F"
    assert_select "#ptm-rate .h4", text: "11,3 ton/h"
    assert_select "#ptm-rate button[data-tons='15 ton/h'][data-sacks='600 sacos/h']", text: "-F -O"
    assert_select "#ptm-rate button[data-tons='13,8 ton/h'][data-sacks='553,8 sacos/h']", text: "+O -F"
    assert_select "#ptm-rate button[data-tons='11,3 ton/h'][data-sacks='450 sacos/h']", text: "+O +F"
    assert_select "[data-ptm-dashboard-charts-value]" do |nodes|
      data = JSON.parse(nodes.first["data-ptm-dashboard-charts-value"])
      assert_equal 600, data.fetch("days").first.fetch("sack_rate")
    end
  end

  test "hourly rate is undefined when all shifts with usable times have zero running hours" do
    PtmReport.create!(date: Date.current, shift: "TM", author_email: "prueba", production: 0,
      ptm_events_attributes: [ { equipment: "Radimat", minutes: 480, stop_type: "failure" } ])
    PtmReport.create!(date: Date.current, shift: "TT", author_email: "prueba", production: 1000,
      source_key: "incomplete", ptm_events_attributes: [ { equipment: "Radimat", stop_type: "failure" } ])

    assert_nil PtmDashboard.new("all").totals[:sack_rate]
    assert_nil PtmDashboard.new("all", rate_mode: "operational").totals[:sack_rate]
    assert_equal 62.5, PtmDashboard.new("all", rate_mode: "full_shift").totals[:sack_rate]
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

    assert_in_delta 15.5 / (15.5 + 0.5) * 100, PtmDashboard.new("all").reliability, 0.001
  end

  test "reliability reports 100 percent without failures and is undefined with a zero denominator" do
    report = PtmReport.create!(date: Date.current, shift: "TM", author_email: "prueba", production: 1000)
    assert_equal 100.0, PtmDashboard.new("all").reliability

    stop = report.ptm_events.create!(equipment: "Radimat", minutes: 240, stop_type: "failure")
    assert_equal 50.0, PtmDashboard.new("all").reliability

    stop.update!(minutes: 480, stop_type: "other")
    assert_nil PtmDashboard.new("all").reliability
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
