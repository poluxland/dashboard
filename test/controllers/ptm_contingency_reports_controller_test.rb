require "test_helper"

class PtmContingencyReportsControllerTest < ActionDispatch::IntegrationTest
  test "requires corporate login" do
    get ptm_contingency_reports_path
    assert_redirected_to login_path
  end

  test "registers and edits a report with optional evidence" do
    sign_in_with_google
    get ptm_contingency_reports_path
    assert_response :success
    assert_select "a.dropdown-item[href=?]", ptm_contingency_reports_path, text: "Reporte de contingencia"
    get new_ptm_contingency_report_path
    assert_response :success
    assert_select "input[type=file][multiple]"

    assert_difference "PtmContingencyReport.count" do
      post ptm_contingency_reports_path, params: { ptm_contingency_report: {
        occurred_on: "2026-11-30", equipment: " Cinta 423 ", area: "Molino", symptoms: "Cinta detenida",
        supervisor_contacted: "true", risk_assessment_done: "false", lockout: "No aplica", failure_type: "Mecánica",
        equipment_stopped: "true", downtime_minutes: "55", resolution: "Provisoria", returned_to_service: "true",
        photos: [ photo_upload ]
      } }
    end

    report = PtmContingencyReport.last
    assert_redirected_to report
    follow_redirect!
    assert_select "h1", text: "Contingencia #{report.folio}"
    assert_select "a", text: "contingencia.png"
    assert_equal "Cinta 423", report.equipment
    assert_equal 55, report.downtime_minutes
    assert_equal false, report.risk_assessment_done
    assert_equal "usuario@msindustrial.cl", report.created_by_email
    assert_nil report.notice_sent_at

    get edit_ptm_contingency_report_path(report)
    assert_response :success
    patch ptm_contingency_report_path(report), params: { ptm_contingency_report: { resolution: "Definitiva" } }
    assert_redirected_to report
    assert_equal "Definitiva", report.reload.resolution
    assert_equal 1, report.photos.size
  end

  test "requires the key contingency and safety details" do
    sign_in_with_google
    assert_no_difference "PtmContingencyReport.count" do
      post ptm_contingency_reports_path, params: { ptm_contingency_report: { equipment: "Cinta 423" } }
    end
    assert_response :unprocessable_entity
    assert_select "[role=alert] li", text: /AST \/ ART realizada/
    assert_select "[role=alert] li", text: /Motivo del llamado/
  end

  private

  def photo_upload
    png = Base64.decode64("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aD1sAAAAASUVORK5CYII=")
    Rack::Test::UploadedFile.new(StringIO.new(png), "image/png", original_filename: "contingencia.png")
  end
end
