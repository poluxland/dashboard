require "test_helper"

class SiloDefaultsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @cements = EnvasadoraReport::SILO_CEMENT_FIELDS.index_with("Plus")
    @supervisor = "supervisor.envasadora@msindustrial.cl"
  end

  test "authorized accounts share defaults and reports ignore cement overrides" do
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
    assert_select "a[href=?][target=_blank]", silo_defaults_path, text: "Configurar silos"
    assert_select "select[name*='_cement']", count: 0
    @cements.each_key do |field|
      assert_select "td[data-field='#{field}']", text: "Plus"
    end
    attributes = EnvasadoraReport::REQUIRED_NUMERIC_FIELDS.index_with(0)
    post envasadora_reports_path, params: { envasadora_report: attributes.merge(date: Date.current, turno: "TM", silo19_cement: "HPM") }
    report = EnvasadoraReport.last
    assert_redirected_to report
    assert_equal "Plus", report.silo19_cement
    assert_equal "Plus", report.silo20_cement
    get new_envasadora_report_path
    assert_select "td[data-field=silo19_cement]", text: "Plus"

    patch silo_defaults_path, params: { silos: @cements.merge("silo19_cement" => "Extra") }
    assert_redirected_to envasadora_reports_path
    assert_equal "Plus", report.reload.silo19_cement
    get edit_envasadora_report_path(report)
    assert_redirected_to report
    pending = report.dup
    pending.update!(sent_at: nil, submission_id: nil)
    get edit_envasadora_report_path(pending)
    assert_select "td[data-field=silo19_cement]", text: "Plus"
    assert_select "select[name*='_cement']", count: 0
    sign_in_with_google(email: "fernando.gonzalez@msindustrial.cl")
    get silo_defaults_path
    assert_select "#silos_silo19_cement option[selected]", text: "Extra"
    assert_select "#silos_silo20_cement option[selected]", text: "Plus"
  end

  test "a change while entering measurements requires review before saving" do
    sign_in_with_google(email: @supervisor)
    get new_envasadora_report_path
    snapshot = css_select("#displayed_cements").first["value"]
    SiloDefault.save_shared(@cements)
    get silo_defaults_path(format: :json)
    assert_equal @cements, response.parsed_body
    attributes = EnvasadoraReport::REQUIRED_NUMERIC_FIELDS.index_with(0).merge(date: Date.current, turno: "TM", silo19a: 7)
    assert_no_difference("EnvasadoraReport.count") do
      post envasadora_reports_path, params: { displayed_cements: snapshot, envasadora_report: attributes }
    end
    assert_response :unprocessable_entity
    assert_select "td[data-field=silo19_cement]", text: "Plus"
    assert_select "#envasadora_report_silo19a[value='7']"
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
    assert_select "a[href=?]", silo_defaults_path, count: 0
    assert_select "td[data-field=silo19_cement]", text: "Extra"
    assert_select "td[data-field=silo20_cement]", text: "Ultra"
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
