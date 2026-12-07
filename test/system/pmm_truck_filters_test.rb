require "application_system_test_case"

class PmmTruckFiltersSystemTest < ApplicationSystemTestCase
  test "category selections refresh the report without reloading the page" do
    OmniAuth.config.mock_auth[:google_oauth2] = OmniAuth::AuthHash.new(
      provider: "google_oauth2", uid: "arrivals-filters-test",
      info: { email: "usuario@msindustrial.cl", name: "Usuario", email_verified: true },
      extra: { id_info: { "hd" => "msindustrial.cl", "email_verified" => true } }
    )
    date = PmmTruck::CHILE.today
    [ "Arena", "Caliza" ].each_with_index do |name, index|
      material = PmmMaterial.create!(nombre: name)
      PmmTruck.create!(pmm_material: material, fecha: date, tipo: "Plano", patente: "FILTRO#{index}",
        llegada: "08:00", salida: "09:00", wait: 60, finished: true, motive: "Observación")
    end

    visit "/auth/google_oauth2/callback"
    page.current_window.resize_to(390, 900)
    visit arrivals_pmm_trucks_path
    assert_no_button "Aplicar filtros"
    assert_no_button "Actualizar consulta"
    assert_selector "table[aria-label='Comentarios de camiones'] tbody tr", count: 2
    columns = page.evaluate_script("Array.from(document.querySelectorAll('.row-cols-3 > section.col'), element => element.getBoundingClientRect().top)")
    assert_equal 3, columns.size
    assert_equal 1, columns.uniq.size
    page.execute_script("window.arrivalFilterPage = true")

    click_link "Arena", exact: true, class: "btn-outline-primary"
    assert_selector "table[aria-label='Comentarios de camiones'] tbody tr", count: 1, text: /FILTRO0/
    assert_selector "a.btn-primary[aria-current='true']", text: "Arena", exact_text: true
    assert page.evaluate_script("window.arrivalFilterPage === true")

    click_link "Caliza", exact: true, class: "btn-outline-primary"
    assert_selector "table[aria-label='Comentarios de camiones'] tbody tr", count: 2
    assert_selector "a.btn-primary[aria-current='true'][id^='arrival_material_ids_']", count: 2

    click_link "Plano", exact: true, class: "btn-outline-primary"
    assert_selector "a.btn-primary[aria-current='true'][id^='arrival_types_']", text: "Plano"
    click_link "Arena", exact: true, class: "btn-primary"
    assert_selector "table[aria-label='Comentarios de camiones'] tbody tr", count: 1, text: /FILTRO1/

    select "30 min", from: "Ancho de banda"
    assert_current_path(/band=30/, ignore_query: false)
    assert_selector "a.btn-primary[aria-current='true'][id^='arrival_material_ids_']", text: "Caliza", count: 1
    assert_selector "a.btn-primary[aria-current='true'][id^='arrival_types_']", text: "Plano"
  end
end
