require "application_system_test_case"

class HaverDashboardSystemTest < ApplicationSystemTestCase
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
