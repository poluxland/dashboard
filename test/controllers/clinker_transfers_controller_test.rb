require "test_helper"

class ClinkerTransfersControllerTest < ActionDispatch::IntegrationTest
  test "requires login" do
    get clinker_transfers_path
    assert_redirected_to login_path
  end

  test "custom dates include both endpoints and take precedence over a preset" do
    sign_in_with_google
    ClinkerTransfer.create!(date: "2026-01-31", tons: 100, observations: "Primer día", author_email: "operaciones@msindustrial.cl")
    ClinkerTransfer.create!(date: "2026-02-01", tons: 200, observations: "Último día", author_email: "operaciones@msindustrial.cl")
    ClinkerTransfer.create!(date: "2026-02-02", tons: 300, observations: "Día posterior", author_email: "operaciones@msindustrial.cl")

    get clinker_transfers_path, params: { period: "7", from: "2026-01-31", to: "2026-02-01" }
    assert_response :success
    assert_select "input[type=date][name=from][value='2026-01-31']"
    assert_select "input[type=date][name=to][value='2026-02-01']"
    assert_select "td", text: "Primer día"
    assert_select "td", text: "Último día"
    assert_select "td", text: "Día posterior", count: 0
    assert_select "#linksDropdown", text: "Links"
    assert_select "[aria-labelledby=linksDropdown] a", text: "HE PTM" do |links|
      assert_equal "https://docs.google.com/spreadsheets/d/1hGM09azLLb75NZxc7GA_oh8Y3Yfl5K5XUnJs4eRuUUg/edit?gid=1678879327#gid=1678879327", links.first["href"]
    end

    get clinker_transfers_path, params: { from: "2026-02-01", to: "2026-01-31" }
    assert_response :success
    assert_select "[role=alert]", text: /La fecha Desde debe ser anterior/
    assert_select "canvas", count: 0
  end

  test "registers daily tons rejects duplicates and protects another author" do
    sign_in_with_google
    get clinker_transfers_path
    assert_response :success
    assert_select "h1", "Traslado de clínker · PTM"
    assert_select "canvas", count: 3
    get new_clinker_transfer_path
    assert_response :success
    assert_difference "ClinkerTransfer.count" do
      post clinker_transfers_path, params: { clinker_transfer: { date: Date.current, tons: "1291.5", observations: "Prueba" } }
    end
    record = ClinkerTransfer.last
    assert_equal BigDecimal("1291.5"), record.tons
    assert_redirected_to clinker_transfers_path
    get edit_clinker_transfer_path(record)
    assert_response :success
    patch clinker_transfer_path(record), params: { clinker_transfer: { tons: "1300" } }
    assert_equal 1300, record.reload.tons
    assert_no_difference "ClinkerTransfer.count" do
      post clinker_transfers_path, params: { clinker_transfer: { date: Date.current, tons: "5" } }
    end
    assert_response :unprocessable_entity
    record.update!(author_email: "other@example.com")
    patch clinker_transfer_path(record), params: { clinker_transfer: { tons: "1" } }
    assert_redirected_to clinker_transfers_path
    assert_equal 1300, record.reload.tons
  end
end
