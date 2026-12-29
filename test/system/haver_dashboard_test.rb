require "application_system_test_case"

class HaverDashboardSystemTest < ApplicationSystemTestCase
  setup do
    OmniAuth.config.mock_auth[:google_oauth2] = OmniAuth::AuthHash.new(
      provider: "google_oauth2", uid: "ptm-test",
      info: { email: "usuario@msindustrial.cl", name: "Usuario", email_verified: true },
      extra: { id_info: { "hd" => "msindustrial.cl", "email_verified" => true } }
    )
    visit "/auth/google_oauth2/callback"
    assert_current_path root_path
  end

  test "quality chart shows discarded bags as a percentage of good bags" do
    day = Date.new(2026, 11, 16)
    fields = EnvasadoraReport::SILOS.values.flat_map { |silo| silo[:readings] }.index_with(10)
    EnvasadoraReport.create!(fields.merge(date: day, turno: "TM", prodhaver: 2000, horas_haver: 4,
      sacos_rotos_haver: 10, sacos_descartados_haver: 25, author_email: "test@msindustrial.cl"))
    visit haver_dashboard_path(from: day, to: day)
    assert_selector "canvas[data-haver-dashboard-target=broken][width]"
    data = page.evaluate_script("Chart.getChart(document.querySelector('[data-haver-dashboard-target=broken]')).data.datasets.map(d => [d.label, d.data[0]])")
    assert_equal [ [ "Calidad de sacos", 98.25 ], [ "Sacos rotos", 0.5 ], [ "Sacos descartados", 1.25 ] ], data
    assert_selector "dd", text: "1,25%"
  end

  test "Pareto switches between all causes and failures without changing the period" do
    day = Date.new(2026, 11, 16)
    fields = EnvasadoraReport::SILOS.values.flat_map { |silo| silo[:readings] }.index_with(10)
    EnvasadoraReport.create!(fields.merge(date: day, turno: "TM", prodhaver: 2000, horas_haver: 4,
      author_email: "test@msindustrial.cl"))
    EnvasadoraReport.create!(fields.merge(date: day, turno: "TT", prodhaver: 1000, horas_haver: 2,
      author_email: "test@msindustrial.cl"))
    source = TptImport.create!(filename: "pareto.xlsx", author_email: "test@msindustrial.cl")
    [ "Inicio de turno", "Cierre de turno", "Aseo", "Power Off", "Motor", "Colación", "Powered Off" ].each_with_index do |reason, i|
      source.tpt_events.create!(reason: reason, impact: i == 5 ? "Parada planificada" : "Parada no planificada",
        production_state: "Abajo", started_at: Time.utc(2026, 11, 16, 6 + i), duration_seconds: 600,
        source_row: i + 1, source_fingerprint: SecureRandom.hex)
    end
    visit haver_dashboard_path(from: day, to: day)
    within "#haver-pareto" do
      assert_selector "button[aria-pressed=true]", text: "Total"
      assert_selector "dd", text: "70 min"
      find("summary").click
      assert_selector "tbody tr", count: 7
      click_button "Solo Fallas"
      assert_selector "button[aria-pressed=true]", text: "Solo Fallas"
      assert_selector "dd", text: "10 min"
      assert_selector "tbody tr", count: 1
      assert_selector "tbody td", text: "Motor"
      assert_selector "dd", text: "100% del tiempo de fallas"
      assert_selector "canvas[data-haver-dashboard-target=pareto][width]"
      chart = "window.Chart.getChart(document.querySelector('#haver-pareto canvas')).data"
      assert_equal [ "Motor" ], page.evaluate_script("#{chart}.labels")
      assert_equal [ [ 10 ], [ 100 ] ], page.evaluate_script("#{chart}.datasets.map(series => series.data)")
      click_button "Promedio"
      assert_no_selector "dd", text: /% del tiempo/
      assert_selector "dd", text: "35 min/turno"
      assert_selector "dt", text: "Principal causa por tiempo"
      assert_selector "dt", text: "Principal falla por tiempo"
      assert_selector "dd", exact_text: "Motor"
      assert_selector "dd", exact_text: "5 min/turno", count: 2
      assert_selector "dd", exact_text: "2"
      assert_selector "#haver-pareto-average tbody tr", count: 7
      assert_selector "tbody td", exact_text: "5", count: 7
      assert_equal [ 5 ] * 7, page.evaluate_script("#{chart}.datasets[0].data")
      assert_equal "Minutos por turno", page.evaluate_script("#{chart}.datasets[0].label")
      cumulative = page.evaluate_script("#{chart}.datasets[1].data")
      click_button "Total"
      assert_no_selector "dt", text: "Principal falla por tiempo"
      assert_equal [ 10 ] * 7, page.evaluate_script("#{chart}.datasets[0].data")
      assert_equal cumulative, page.evaluate_script("#{chart}.datasets[1].data")
      assert_equal "Minutos detenidos", page.evaluate_script("#{chart}.datasets[0].label")
      assert_equal 7, page.evaluate_script("#{chart}.labels.length")
      assert_selector "tbody tr", count: 7
      assert_selector "dd", text: "70 min"
    end
    assert_field "Desde", with: day.iso8601
  end

  test "compact controls and summaries fit desktop and mobile" do
    visit haver_dashboard_path
    assert_selector "#haver-summary .card", count: 5
    assert_selector "canvas", count: 5
    assert_equal 1, all("#haver-summary .card").map { |card| card.native.rect.y }.uniq.size
    page.current_window.resize_to(390, 850)
    find("nav[aria-label='Período']").click_link "Semana anterior"
    assert_selector "nav[aria-label='Período'] a[aria-current='page']", text: "Semana anterior"
    assert_selector "#haver-summary .card", count: 5
    assert page.evaluate_script("document.querySelector('#haver-range').closest('.card').scrollWidth <= window.innerWidth")
    assert page.evaluate_script("document.querySelector('#haver-summary').scrollWidth <= window.innerWidth")
    click_button "Consultar"
    assert_selector "nav[aria-label='Planta'] a[aria-current='page']", text: "LCA"
  end
end
