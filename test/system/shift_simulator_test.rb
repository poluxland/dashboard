require "application_system_test_case"

class ShiftSimulatorTest < ApplicationSystemTestCase
  test "simulate a shift and explore downtime without saving a report" do
    OmniAuth.config.mock_auth[:google_oauth2] = OmniAuth::AuthHash.new(
      provider: "google_oauth2", uid: "simulator-test",
      info: { email: "usuario@msindustrial.cl", name: "Usuario", email_verified: true },
      extra: { id_info: { "hd" => "msindustrial.cl", "email_verified" => true } }
    )
    visit "/auth/google_oauth2/callback"
    visit shift_simulator_path
    assert_selector "#mantenimientoDropdown + ul a[href='#{shift_simulator_path}']", visible: :all
    assert_selector "#availability output", text: "81,25 %"
    assert_selector "#reliability output", text: "92,86 %"
    assert_selector "#production output", text: "390 t"
    assert_text "390 ÷ (390 + 30) × 100"
    assert_text "390 min ÷ 60 ≈ 6,5 h"
    assert_text "15.600 × 25 ÷ 1.000 ≈ 390 t"
    fill_in "Fallas", with: "0"
    assert_selector "#reliability output", text: "100 %"
    assert_selector "#availability output", text: "87,5 %"
    assert_selector "#production output", text: "420 t"
    fill_in "Ritmo en marcha", with: "1200"
    fill_in "Peso por saco", with: "20"
    assert_selector "#production output", text: "168 t"
    fill_in "Otras paradas", with: "480"
    assert_selector "#reliability output", text: "Sin dato"
    assert_selector "#production output", text: "0 t"
    fill_in "Fallas", with: "1"
    assert_text "Las paradas suman 481 min"
    assert_no_selector "#availability"
    fill_in "Fallas", with: "-1"
    assert_text "iguales o mayores que cero"
    fill_in "Fallas", with: "0"
    fill_in "Duración del turno", with: "0"
    assert_text "deben ser mayores que cero"
    click_on "Restablecer ejemplo"
    assert_selector "#production output", text: "390 t"
    page.current_window.resize_to(390, 844)
    assert page.evaluate_script("document.documentElement.scrollWidth <= window.innerWidth")
    fill_in "Ritmo en marcha", with: "0"
    assert_selector "#reliability output", text: "Sin dato"
    assert_selector "#availability output", text: "81,25 %"
  end
end
