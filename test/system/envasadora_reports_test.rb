require "application_system_test_case"

class EnvasadoraReportsTest < ApplicationSystemTestCase
  test "operator configures cement in a separate tab and reviews calculated stock before sending" do
    OmniAuth.config.mock_auth[:google_oauth2] = OmniAuth::AuthHash.new(
      provider: "google_oauth2", uid: "envasadora-test",
      info: { email: "supervisor.envasadora@msindustrial.cl", name: "Usuario", email_verified: true },
      extra: { id_info: { "hd" => "msindustrial.cl", "email_verified" => true } }
    )
    visit "/auth/google_oauth2/callback"
    visit new_envasadora_report_path
    select "Turno Mañana", from: "Turno"
    EnvasadoraReport::REQUIRED_NUMERIC_FIELDS.each { |field| fill_in "envasadora_report_#{field}", with: "0" }
    EnvasadoraReport::SILOS.each do |_id, silo|
      silo[:readings].each { |field| fill_in "envasadora_report_#{field}", with: "10" }
    end
    assert_no_selector "select[name*='_cement']"
    settings = window_opened_by { click_on "Configurar silos" }
    within_window(settings) do
      select "HPM", from: "Silo 19"
      click_on "Guardar cambios"
      assert_text "Se guardaron los cementos"
    end
    settings.close
    assert_selector "td[data-field=silo19_cement]", text: "HPM"
    assert_field "envasadora_report_silo19a", with: "10"
    page.save_screenshot(Rails.root.join("tmp/envasadora-form.png"))
    click_on "Guardar y revisar reporte"
    assert_text "Reporte guardado"
    assert_selector "tr", text: /HPM.*2\.000/
    assert_button "Enviar reporte por correo"
    page.scroll_to(:top)
    page.save_screenshot(Rails.root.join("tmp/envasadora-report.png"))
    click_on "Enviar reporte por correo"
    assert_text "Reporte envasadora enviado"
    assert_no_button "Enviar reporte por correo"
  end
end
