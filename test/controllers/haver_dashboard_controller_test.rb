require "test_helper"

class HaverDashboardControllerTest < ActionDispatch::IntegrationTest
  test "average uses all PTM shifts and handles empty filters" do
    sign_in_with_google
    day = Date.yesterday
    url = haver_dashboard_path(plant: "ptm", from: day, to: day)
    get url
    assert_select "#haver-pareto dl[data-mode=average] dd", text: "—"
    %w[TM TT].each do |shift|
      report = PtmReport.create!(date: day, shift: shift, production: 1000, author_email: "test@msindustrial.cl")
      report.ptm_events.create!(equipment: "Motor", reason: "Inicio de turno", minutes: 60, stop_type: "other") if shift == "TM"
    end
    get url
    assert_select "#haver-pareto dl[data-mode=average] dd", text: "30 min/turno"
    assert_equal [ 30 ], JSON.parse(css_select("#haver-pareto").first["data-average"])
    assert_select "#haver-pareto dl[data-mode=average] dd", text: "Sin fallas identificadas"
    PtmReport.find_by!(date: day, shift: "TT").ptm_events.create!(equipment: "Motor", reason: "Sensor", minutes: 12, stop_type: "failure")
    get url
    assert_select "#haver-pareto dl[data-mode=average]" do
      assert_select "dd", text: "Inicio de turno"
      assert_select "dd", text: "30 min/turno"
      assert_select "dd", text: "Sensor"
      assert_select "dd", text: "6 min/turno"
      assert_select "dd", text: /% del tiempo/, count: 0
    end
  end

  test "quick filters cover rolling and calendar periods on both plants" do
    sign_in_with_google
    travel_to Time.utc(2026, 12, 29, 15) do
      PtmReport.create!(date: Date.new(2026, 12, 28), shift: "TM", production: 4000, author_email: "test@msindustrial.cl")
      PtmReport.create!(date: Date.new(2026, 11, 30), shift: "TM", production: 2000, author_email: "test@msindustrial.cl")
      { "week" => %w[2026-12-21 2026-12-27], "year" => %w[2026-01-01 2026-12-29],
        "month" => %w[2026-12-01 2026-12-29], "previous" => %w[2026-11-01 2026-11-30] }.each do |period, dates|
        %w[lca ptm].each do |plant|
          get haver_dashboard_path(plant: plant, period: period)
          assert_response :success
          assert_select "nav[aria-label=Período] a[aria-current=page]", HaverPeriod::OPTIONS.fetch(period)
          assert_select "#haver-range input[name=from][value=?]", dates.first
          assert_select "#haver-range input[name=to][value=?]", dates.last
          assert_select "#haver-summary .card", count: 5
          assert_select "canvas", count: 5
        end
      end
      get haver_dashboard_path(plant: "ptm", period: "all", ideal: 35)
      assert_select "#haver-summary .h4", text: "150 t"
      assert_select "a[href=?]", haver_dashboard_path(plant: "ptm", period: "7", ideal: "35")
      get haver_dashboard_path(plant: "ptm", period: "7")
      assert_select "input[name=from][value='2026-12-22']"
      assert_select "#haver-summary .h4", text: "100 t"
    end
  end

  test "plant links keep each quick period active in both directions" do
    sign_in_with_google
    HaverPeriod::OPTIONS.each do |period, label|
      get haver_dashboard_path(period: period, ideal: 55)
      { "PTM" => "30.0", "LCA" => "50.0" }.each do |plant, ideal|
        link = css_select("nav[aria-label=Planta] a").find { |a| a.text == plant }
        get link["href"]
        assert_response :success
        assert_select "nav[aria-label=Planta] a[aria-current=page]", plant
        assert_select "nav[aria-label=Período] a.btn-primary[aria-current=page]", label
        assert_select "input[name=ideal][value=?]", ideal
      end
    end
  end

  test "plant switch keeps dates and uses the protected PTM dashboard" do
    sign_in_with_google
    day = Date.yesterday
    dates = { from: day.iso8601, to: day.iso8601 }
    get haver_dashboard_path, params: dates
    assert_select "nav[aria-label=Planta] a[aria-current=page]", "LCA"
    targets = css_select("canvas").map { |node| node["data-haver-dashboard-target"] }
    assert_equal %w[production indicators pareto broken bagCounts], targets
    url = haver_dashboard_path(**dates, plant: "ptm")
    assert_select "a[href=?]", url
    get url
    assert_response :success
    assert_select ".alert-info", "No hay turnos PTM en este período."
    assert_select "[data-controller=ptm-dashboard]", count: 0
    PtmReport.create!(date: day, shift: "TM", production: 4000, author_email: "test@msindustrial.cl",
      ptm_events_attributes: [ { equipment: "Motor", reason: "Prueba PTM", minutes: 60, stop_type: "failure" } ])
    get ptm_reports_path, params: dates
    charts = css_select("[data-ptm-dashboard-charts-value]").first["data-ptm-dashboard-charts-value"]
    get url
    assert_response :success
    assert_select "h1", "Informe Haver · PTM"
    assert_select "input[name=plant][value=ptm]"
    assert_select "input[name=ideal][value='30.0']"
    assert_select "[data-haver-dashboard-ideal-value='30.0']"
    assert_equal targets, css_select("canvas").map { |node| node["data-haver-dashboard-target"] }
    data = css_select("[data-haver-dashboard-days-value]").first
    row = JSON.parse(data["data-haver-dashboard-days-value"]).sole
    original = JSON.parse(charts)["days"].sole
    assert_equal original.values_at("tons", "rate", "available").map(&:to_f), row.values_at("tons", "rate", "availability")
    assert_equal 100, row["tons"]
    assert_select "#haver-summary > div:last-child .card", text: %r{Utilización.*87,5%.*Tiempo de trabajo ÷ Tiempo de turno\s*\z}m
    assert_select "#haver-summary", text: /Detenciones registradas/, count: 0
    assert_select "#haver-summary .h4", text: "87,5%", count: 3
    assert_select "#haver-summary .h4", text: "14,3 ton/h"
    assert_in_delta 87.5, row["reliability"]
    assert_nil row["quality"]
    assert_nil row["oee"]
    assert_equal [ "Prueba PTM" ], JSON.parse(css_select("#haver-pareto").first["data-failures"]).pluck("label")
    assert_equal [ "Prueba PTM" ], JSON.parse(data["data-haver-dashboard-pareto-value"])["labels"]
    assert_select "#haver-shift-detail, #haver-bag-quality", count: 2
    assert_select "a[href=?]", haver_dashboard_path(**dates, plant: "lca")
    get url, params: { ideal: "65" }
    assert_select "input[name=ideal][value='65.0']"
    assert_select "a[href=?]", haver_dashboard_path(**dates, plant: "lca")
    get haver_dashboard_path(**dates, plant: "lca", ideal: "50")
    assert_select "a[href=?]", url
    get haver_dashboard_path, params: { plant: "ptm", from: day, to: day - 1 }
    assert_response :unprocessable_entity
    assert_select "h1", "Informe Haver · PTM"
  end

  test "the report requires login for every plant and preserves the requested URL" do
    [ haver_dashboard_path, haver_dashboard_path(plant: "ptm"), haver_dashboard_path(plant: "lca", period: "week") ].each do |path|
      get path
      assert_redirected_to login_path
      assert_equal path, session[:return_to]
    end
    get new_envasadora_report_path
    assert_redirected_to login_path
  end

  test "signed in users can filter the report" do
    sign_in_with_google
    get haver_dashboard_path, params: { from: "2026-12-01", to: "2026-12-19", ideal: "55" }
    assert_response :success
    assert_select "#consulta-diaria, button[name=period]", count: 0
    assert_select "#haver-range input[type=date]", count: 2
    assert_select "input[name=from][value='2026-12-01']"
    assert_select "input[name=to][value='2026-12-19']"
    assert_select "input[name=ideal][form=haver-range][value='55.0']"
    get haver_dashboard_path, params: { from: "2026-12-19", to: "2026-12-01" }
    assert_response :unprocessable_entity
  end

  test "the email link reproduces the ten causes at the Chilean cutoff even after later imports" do
    day = Date.new(2026, 12, 21)
    cutoff = HaverDailyReport::CHILE.local(2026, 12, 22, 1, 7, 15)
    fields = EnvasadoraReport::SILOS.values.flat_map { |silo| silo[:readings] }.index_with(10)
    EnvasadoraReport.create!(fields.merge(date: day, turno: "TM", prodhaver: 1000, horas_haver: 4,
      author_email: "test@msindustrial.cl", created_at: cutoff - 1.hour))
    source = TptImport.create!(filename: "vorne.xlsx", author_email: "test@msindustrial.cl")
    12.times do |i|
      source.tpt_events.create!(reason: "Causa #{i + 1}", impact: "Parada no planificada", production_state: "Abajo",
        source_fingerprint: SecureRandom.hex, source_row: i + 1, started_at: Time.utc(2026, 12, 21, 7),
        duration_seconds: (i + 1) * 60, created_at: i == 11 ? cutoff + 1.second : cutoff - 1.minute)
    end
    message = HaverDailyMailer.report(scheduled_at: cutoff, test: true).message
    link = Nokogiri::HTML(message.html_part.decoded).css("a").find { |a| a.text == "Ver Informe Haver" }["href"]
    assert_includes message.text_part.decoded, link
    get URI.parse(link).request_uri
    assert_redirected_to login_path
    sign_in_with_google
    assert_redirected_to URI.parse(link).request_uri
    follow_redirect!
    assert_response :success
    assert_select "input[name=cutoff][value=?]", cutoff.iso8601(6)
    assert_select "#haver-pareto-detail tbody tr", count: 10
    assert_select "#haver-pareto dd", text: "66 min"
    assert_select "#haver-summary > div:last-child .card", text: %r{Utilización.*50%.*Tiempo de trabajo ÷ Tiempo de turno\s*\z}m
    assert_select "#haver-pareto dd", text: "6"
    data = JSON.parse(Nokogiri::HTML(response.body).at_css("[data-haver-dashboard-pareto-value]")["data-haver-dashboard-pareto-value"])
    causes = HaverDailyReport.new(scheduled_at: cutoff).pareto_causes
    assert_equal (2..11).to_a.reverse.map { |i| "Causa #{i}" }, data["labels"]
    %w[label minutes cumulative].each do |key|
      assert_equal causes.pluck(key.to_sym), data[key == "label" ? "labels" : key]
    end
    get haver_dashboard_path, params: { cutoff: cutoff.iso8601, period: "7" }
    assert_select "input[name=cutoff]", count: 0
    assert_select "#haver-pareto-detail td", text: "Causa 12"
    get haver_dashboard_path, params: { cutoff: "invalid" }
    assert_response :unprocessable_entity
  end

  test "renders period charts totals and confirmed ideal" do
    sign_in_with_google
    get haver_dashboard_path
    assert_response :success
    assert_select "h1", "Informe Haver · LCA"
    assert_select "a[href=?]", new_envasadora_report_path, text: "Nuevo reporte de envasadora"
    assert_select "dd", text: "Se usa el giro medido por Vorne."
    assert_select "canvas", count: 5
    assert_select "canvas[data-haver-dashboard-target]" do |canvases|
      assert_equal %w[production indicators pareto broken bagCounts], canvases.map { |canvas| canvas["data-haver-dashboard-target"] }
    end
    assert_select "#haver-pareto > .col-lg-3 h3", "Resumen del período"
    assert_select "#haver-pareto dt", "Tiempo total de detenciones"
    assert_select "#haver-pareto dt", "Detenciones de más de 5 min"
    assert_select "#haver-pareto dt", "Principal causa por tiempo"
    assert_select 'canvas[data-haver-dashboard-target="bagCounts"]', count: 1
    assert_select "#haver-pareto-detail"
    assert_select "input[name=ideal][value='50.0']"
    assert_select "td[colspan='17']", text: "Sin producción ni pérdidas Haver informadas en este período."
    assert_select "#haver-bag-quality th", text: "Buenos"
    assert_select "#haver-bag-quality th", text: "No reconocidos"
    assert_select "#haver-bag-quality th", text: "Descartados"
    assert_select "#haver-bag-quality th", text: "Total Haver"
    get haver_dashboard_path, params: { ideal: "50", period: "30" }
    assert_response :success
    assert_select "th", text: "Turno"
    get haver_dashboard_path, params: { ideal: "-5" }
    assert_response :unprocessable_entity
  end
end
