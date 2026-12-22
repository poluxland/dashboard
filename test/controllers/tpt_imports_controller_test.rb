require "test_helper"

class TptImportsControllerTest < ActionDispatch::IntegrationTest
  test "requiere autenticación" do
    get tpt_imports_url
    assert_redirected_to login_url
    post tpt_imports_url
    assert_redirected_to login_url
  end

  test "muestra la carga y rechaza archivos ausentes o distintos a XLSX" do
    sign_in_with_google
    get tpt_imports_url
    assert_response :success
    assert_select "h1", "VentoHaver TPT"
    assert_select "input[type=file][name=archivo]", count: 1
    post tpt_imports_url
    assert_response :unprocessable_entity
    assert_no_difference("TptImport.count") do
      with_mantencion_xlsx([]) do |upload|
        post tpt_imports_url, params: { archivo: upload }
      end
    end
    assert_response :unprocessable_entity
  end

  test "muestra eventos y advertencias del historial" do
    sign_in_with_google
    report = TptImport.create!(filename: "informe.xlsx", author_email: "usuario@msindustrial.cl", imported_count: 1, issues: [ "Fila 11: duración negativa" ])
    report.tpt_events.create!(source_row: 11, impact: "Correr", production_state: "Corriendo", reason: "Running Normally", started_at: Time.utc(2026, 10, 15), duration_seconds: -1, source_fingerprint: "test")
    get tpt_import_url(report)
    assert_response :success
    assert_select "tr.table-warning", count: 1
    assert_select "details", text: /duración negativa/
    get tpt_imports_url
    assert_response :success
    assert_select ".alert-warning", text: /1 eventos tienen duración negativa/
  end

  test "excluye razones ausentes del histórico y del detalle sin borrar originales" do
    sign_in_with_google
    reasons = [ " 0 ", "Missin Reason", " MISSING_reason ", "Falla sin causa", "Falla sin causa registrada",
                "Sin razón", "Causa no identificada", "Sin motivo", "Falla sin causa registrada en sensor 2" ]
    report = TptImport.create!(filename: "vorne.xlsx", author_email: "test@msindustrial.cl", imported_count: reasons.size)
    reasons.each_with_index do |reason, index|
      report.tpt_events.create!(source_row: index + 1, impact: "Parada no planificada", production_state: "Abajo",
        reason: reason, started_at: Time.utc(2026, 10, 15), duration_seconds: 3600, source_fingerprint: SecureRandom.hex)
    end

    get tpt_imports_url
    assert_select "h2", text: /Histórico acumulado · 1 eventos/
    assert_select ".card-body .h4", text: /1[.,]00 h/
    get tpt_import_url(report)
    assert_select "tbody tr", count: 1, text: /sensor 2/
    assert_equal reasons.size, report.tpt_events.count
  end

  test "importa un informe válido y pagina el detalle" do
    sign_in_with_google
    file = Tempfile.new([ "ventohaver", ".xlsx" ])
    package = Axlsx::Package.new
    package.workbook.add_worksheet(name: "Datos TPT") do |sheet|
      sheet.add_row TptExcelImporter::HEADERS
      101.times do |number|
        sheet.add_row [ "Correr", "Corriendo", "Running Normally", "2026-10-15 08:30:#{format('%02d', number % 60)}", 0.1, 1, 60, 60, 60, 60 ].tap { |row| row[2] = "Razón #{number}" }
      end
    end
    package.serialize(file.path)
    upload = Rack::Test::UploadedFile.new(file.path, "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet")
    assert_difference("TptEvent.count", 101) { post tpt_imports_url, params: { archivo: upload } }
    assert_redirected_to tpt_import_url(TptImport.last)
    follow_redirect!
    assert_response :success
    assert_select "tbody tr", count: 100
    assert_select "a[href*='page=2']"
    get tpt_import_url(TptImport.last, page: 2)
    assert_response :success
    assert_select "tbody tr", count: 1
  ensure
    file&.close!
  end
end
