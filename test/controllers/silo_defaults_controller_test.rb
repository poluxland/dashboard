require "test_helper"

class SiloDefaultsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @cements = EnvasadoraReport::SILO_CEMENT_FIELDS.index_with("Plus")
    @supervisor = "supervisor.envasadora@msindustrial.cl"
  end

  test "authorized accounts share defaults but the supervisor can override them per report" do
    sign_in_with_google(email: "jose.jerez@msindustrial.cl")
    get envasadora_reports_path
    assert_select "a[href=?]", silo_defaults_path
    get silo_defaults_path
    assert_response :success
    assert_select "select", count: 6
    assert_select "#silos_silo20_cement option[selected]", text: "Ultra"
    patch silo_defaults_path, params: { silos: @cements }
    assert_redirected_to envasadora_reports_path

    sign_in_with_google(email: @supervisor)
    get new_envasadora_report_path
    @cements.each_key do |field|
      assert_select "#envasadora_report_#{field} option[selected]", text: "Plus"
    end
    attributes = EnvasadoraReport::REQUIRED_NUMERIC_FIELDS.index_with(0)
    post envasadora_reports_path, params: { envasadora_report: attributes.merge(date: Date.current, turno: "TM", silo19_cement: "HPM") }
    report = EnvasadoraReport.last
    assert_redirected_to report
    assert_equal "HPM", report.silo19_cement
    assert_equal "Plus", report.silo20_cement
    get new_envasadora_report_path
    assert_select "#envasadora_report_silo19_cement option[selected]", text: "Plus"

    patch silo_defaults_path, params: { silos: @cements.merge("silo19_cement" => "Extra") }
    assert_redirected_to envasadora_reports_path
    assert_equal "HPM", report.reload.silo19_cement
    sign_in_with_google(email: "fernando.gonzalez@msindustrial.cl")
    get silo_defaults_path
    assert_select "#silos_silo19_cement option[selected]", text: "Extra"
    assert_select "#silos_silo20_cement option[selected]", text: "Plus"
  end

  test "other users keep the original values and cannot read or change shared settings" do
    get silo_defaults_path
    assert_redirected_to login_path
    SiloDefault.save_shared(@cements)
    sign_in_with_google
    get envasadora_reports_path
    assert_select "a[href=?]", silo_defaults_path, count: 0
    get silo_defaults_path
    assert_redirected_to envasadora_reports_path
    patch silo_defaults_path, params: { silos: @cements.merge("silo19_cement" => "Ultra") }
    assert_redirected_to envasadora_reports_path
    assert_equal @cements, SiloDefault.for_user(@supervisor)
    get new_envasadora_report_path
    assert_select "#envasadora_report_silo19_cement option[selected]", text: "Extra"
    assert_select "#envasadora_report_silo20_cement option[selected]", text: "Ultra"
  end

  test "invalid or incomplete selections leave shared settings intact" do
    sign_in_with_google(email: @supervisor)
    SiloDefault.save_shared(@cements)
    [ @cements.except("silo19_cement"), @cements.merge("silo20_cement" => "Otro") ].each do |invalid|
      patch silo_defaults_path, params: { silos: invalid }
      assert_response :unprocessable_entity
      assert_equal @cements, SiloDefault.for_user(@supervisor)
    end
  end
end
