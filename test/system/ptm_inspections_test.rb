require "application_system_test_case"

class PtmInspectionsTest < ApplicationSystemTestCase
  test "inspector can switch results and register an inspection without finding details" do
    page.current_window.resize_to(800, 800)
    OmniAuth.config.mock_auth[:google_oauth2] = OmniAuth::AuthHash.new(
      provider: "google_oauth2", uid: "ptm-inspection-test",
      info: { email: "usuario@msindustrial.cl", name: "Usuario", email_verified: true },
      extra: { id_info: { "hd" => "msindustrial.cl", "email_verified" => true } }
    )

    visit "/auth/google_oauth2/callback"
    visit ptm_inspection_findings_path
    click_on "Registrar Inspección"
    assert_no_field "Hallazgo detectado"
    choose "Con hallazgo"
    assert_field "Hallazgo detectado"
    choose "Sin hallazgos"
    assert_no_field "Hallazgo detectado"

    fill_in "Tag / Equipo", with: "PTM 01"
    fill_in "Área / Sistema", with: "Molino"
    click_on "Guardar inspección"
    assert_text "Inspección registrada."
    within("tbody") { assert_text "Sin hallazgos" }
  end
end
