require "test_helper"

class PtmInspectionFindingsControllerTest < ActionDispatch::IntegrationTest
  test "requires corporate login" do
    get ptm_inspection_findings_path
    assert_redirected_to login_path
  end

  test "inspector can register a finding and complete it from the summary" do
    sign_in_with_google

    get ptm_inspection_findings_path
    assert_response :success
    assert_select "a.dropdown-item[href=?]", ptm_inspection_findings_path, text: "Inspector de mantenimiento"
    assert_select "a.dropdown-item[href=?]", operation_activities_path, text: "Actividades operaciones"
    assert_select "a[href=?]", new_ptm_inspection_finding_path, text: "Registrar Inspección"
    assert_select "p", text: "Todavía no hay inspecciones registradas."
    assert_select '[aria-labelledby="ptm-summary"] .card-body', text: /Cumplimiento\s+—/

    get new_ptm_inspection_finding_path
    assert_response :success
    assert_select "input[type=radio][name=?][checked]", "ptm_inspection_finding[finding_detected]", count: 0
    assert_select "select[name=?] option[selected]", "ptm_inspection_finding[status]", text: "Pendiente"

    assert_difference "PtmInspectionFinding.count", 2 do
      post ptm_inspection_findings_path, params: { ptm_inspection_finding: finding_attributes }
      assert_redirected_to ptm_inspection_findings_path
      post ptm_inspection_findings_path, params: {
        ptm_inspection_finding: finding_attributes.merge(equipment_tag: "P428 DC03", priority: "Media", status: "Programar")
      }
      assert_redirected_to ptm_inspection_findings_path
    end

    finding = PtmInspectionFinding.find_by!(equipment_tag: "921 PU04")
    assert_equal "usuario@msindustrial.cl", finding.created_by_email
    get ptm_inspection_findings_path, params: { q: "pu04", priority: "Alta", status: "Pendiente" }
    assert_response :success
    assert_select "tbody tr", count: 1
    assert_select "tbody td", text: "921 PU04"
    assert_select '[aria-labelledby="ptm-summary"] .card-body', text: /Total hallazgos\s+2/

    get edit_ptm_inspection_finding_path(finding)
    assert_response :success
    patch ptm_inspection_finding_path(finding), params: {
      ptm_inspection_finding: { status: "Completado", corrective_action: "Bomba normalizada." }
    }
    assert_redirected_to ptm_inspection_findings_path
    follow_redirect!
    assert_select '[aria-labelledby="ptm-summary"] .card-body', text: /Prioridad alta\s+1/
    assert_select '[aria-labelledby="ptm-summary"] .card-body', text: /Pendientes\s+0/
    assert_select '[aria-labelledby="ptm-summary"] .card-body', text: /Cumplimiento\s+50,0\s+%/
    assert_select "tbody td", text: "Bomba normalizada."
    assert_equal "usuario@msindustrial.cl", finding.reload.updated_by_email
  end

  test "records inspections without findings and counts only findings toward completion" do
    sign_in_with_google
    PtmInspectionFinding.create!(finding_attributes.merge(status: "Completado"))

    assert_difference "PtmInspectionFinding.count" do
      post ptm_inspection_findings_path, params: {
        ptm_inspection_finding: { inspection_date: "2026-11-25", equipment_tag: "PTM 01", area: "Molino",
          finding_detected: "false", priority: "Alta", status: "Pendiente" }
      }
    end
    assert_redirected_to ptm_inspection_findings_path
    inspection = PtmInspectionFinding.find_by!(equipment_tag: "PTM 01")
    assert_equal false, inspection.finding_detected
    assert_nil inspection.priority
    assert_nil inspection.status

    get ptm_inspection_findings_path, params: { result: "no_finding" }
    assert_response :success
    assert_select "tbody tr", count: 1
    assert_select "tbody td", text: "Sin hallazgos"
    assert_select '[aria-labelledby="ptm-summary"] .card-body', text: /Total inspecciones\s+2/
    assert_select '[aria-labelledby="ptm-summary"] .card-body', text: /Sin hallazgos\s+1/
    assert_select '[aria-labelledby="ptm-summary"] .card-body', text: /Cumplimiento\s+100,0\s+%/
  end

  test "the previous summary link leads to the inspector module" do
    get "/inspeccion-mecanica-ptm"
    assert_redirected_to ptm_inspection_findings_path
  end

  test "rejects incomplete findings and unknown statuses" do
    sign_in_with_google
    assert_no_difference "PtmInspectionFinding.count" do
      post ptm_inspection_findings_path, params: {
        ptm_inspection_finding: finding_attributes.merge(description: " ", status: "Inválido")
      }
    end
    assert_response :unprocessable_entity
    assert_select ".alert-danger li", text: /Hallazgo detectado/
    assert_select ".alert-danger li", text: /Estado/
  end

  private

  def finding_attributes
    {
      inspection_date: "2026-11-25",
      equipment_tag: " 921 PU04 ",
      area: "Sistema de Bombeo 921",
      description: "Normalizar bomba",
      failure_type: "Mecánica / Bombeo",
      priority: "Alta",
      status: "Pendiente"
    }
  end
end
