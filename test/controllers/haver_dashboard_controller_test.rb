require "test_helper"

class HaverDashboardControllerTest < ActionDispatch::IntegrationTest
  test "daily minutes include unnamed failures, shift start and overnight events without double counting" do
    fields = EnvasadoraReport::SILOS.values.flat_map { |silo| silo[:readings] }.index_with { 10 }
    email = "test@msindustrial.cl"
    EnvasadoraReport.create!(fields.merge(date: "2026-12-21", turno: "TN", prodhaver: 1000, horas_haver: 4, author_email: email))
    source = TptImport.create!(filename: "day.xlsx", author_email: email)
    [
      [ "Inicio de turno", "No programada", 0, 20 ],
      [ "Missing Reason", "Parada no planificada", 15, 15 ],
      [ "Cintas", "Parada no planificada", 150, 10 ],
      [ "Running Normally", "Correr", 470, 30 ]
    ].each_with_index do |(reason, impact, offset, minutes), i|
      source.tpt_events.create!(reason: reason, impact: impact, production_state: "Estado",
        source_fingerprint: SecureRandom.hex, source_row: i + 1, started_at: Time.utc(2026, 12, 21, 22) + offset.minutes,
        duration_seconds: minutes * 60)
    end

    get haver_dashboard_path, params: { day: "2026-12-21", period: "7" }
    assert_response :success
    assert_select "#consulta-diaria input[name=period][value='7']"
    assert_select "#consulta-diaria tbody tr" do |rows|
      minutes = rows.to_h { |row| [ row.at_css("th").text, row.at_css("td").text ] }
      assert_equal "20", minutes["Inicio de turno"]
      assert_equal "10", minutes["Fallas sin identificar"]
      assert_equal "10", minutes["Fallas identificadas"]
      assert_equal "10", minutes["Operación normal"]
      assert_equal "430", minutes["Sin datos TPT"]
      assert_equal "480", minutes["Total"]
    end
    get haver_dashboard_path, params: { day: "2026-12-22" }
    assert_select "#consulta-diaria", text: /No hay turnos/
  end

  test "visitors can consult and filter the report while creating a report requires login" do
    get haver_dashboard_path
    assert_response :success
    assert_select "h1", "Informe Haver · LCA"
    assert_select "a[href=?]", new_envasadora_report_path, count: 0

    get haver_dashboard_path, params: { period: "7", ideal: "55" }
    assert_response :success
    assert_select 'button[name="period"][value="7"][aria-current="true"]'
    assert_select "input[name=ideal][value='55.0']"

    get new_envasadora_report_path
    assert_redirected_to login_path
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
    assert_response :success
    assert_select "input[name=cutoff][value=?]", cutoff.iso8601(6)
    assert_select "#haver-pareto-detail tbody tr", count: 10
    assert_select "#haver-pareto dd", text: "66 min"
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
    assert_select "canvas", count: 5
    assert_select "canvas[data-haver-dashboard-target]" do |canvases|
      assert_equal %w[production indicators pareto broken bagCounts], canvases.map { |canvas| canvas["data-haver-dashboard-target"] }
    end
    assert_select "#haver-pareto > .col-lg-3 h3", "Resumen del período"
    assert_select "#haver-pareto dt", "Tiempo total de detenciones"
    assert_select "#haver-pareto dt", "Eventos de detención"
    assert_select "#haver-pareto dt", "Principal causa por tiempo"
    assert_select 'canvas[data-haver-dashboard-target="bagCounts"]', count: 1
    assert_select "#haver-pareto-detail"
    assert_select 'button[name="period"][value="30"][aria-current="true"]'
    assert_select "input[name=ideal][value='50.0']"
    assert_select "td[colspan='16']", text: "Sin producción ni pérdidas Haver informadas en este período."
    assert_select "#haver-bag-quality th", text: "Buenos"
    assert_select "#haver-bag-quality th", text: "No reconocidos"
    assert_select "#haver-bag-quality th", text: "Descartados"
    assert_select "#haver-bag-quality th", text: "Total Haver"
    get haver_dashboard_path, params: { ideal: "50", period: "30" }
    assert_response :success
    assert_select 'button[name="period"][value="30"][aria-current="true"]'
    assert_select "th", text: "Turno"
    get haver_dashboard_path, params: { ideal: "-5" }
    assert_response :unprocessable_entity
  end
end
