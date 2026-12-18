require "test_helper"
require "minitest/mock"

class EnvasadoraReportsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @attributes = EnvasadoraReport::REQUIRED_NUMERIC_FIELDS.index_with(0).merge(EnvasadoraReport::SILOS.values.flat_map { |s| s[:readings] }.index_with { 10 }).merge(date: Date.current, turno: "TM", silo19_cement: "HPM")
  end

  test "historic snapshots retain source values and cannot be edited or emailed" do
    sign_in_with_google
    report = EnvasadoraReport.create!(@attributes.merge(author_email: "usuario@msindustrial.cl", source_filename: "history.xlsx", source_row: 3, source_fingerprint: "history-controller", source_data: { sheet: "Sheet1", cells: { "Com. Haver" => "Dato histórico <script>bad()</script>" }, issues: [], present_fields: [], invalid_fields: [] }))
    get envasadora_report_path(report)
    assert_response :success
    assert_select "h1", "Reporte envasadora · Histórico"
    assert_select "button", text: "Enviar reporte por correo", count: 0
    assert_select "script", text: /bad\(\)/, count: 0
    assert_includes response.body, "Dato histórico &lt;script&gt;bad()&lt;/script&gt;"
    get edit_envasadora_report_path(report)
    assert_redirected_to envasadora_report_path(report)
    patch envasadora_report_path(report), params: { envasadora_report: { prodhaver: 999 } }
    assert_redirected_to envasadora_report_path(report)
    assert_equal 0, report.reload.prodhaver
    assert_no_difference("ActionMailer::Base.deliveries.size") do
      post send_email_envasadora_report_path(report)
      post send_email_envasadora_report_path(report), params: { audience: "internal" }
    end
    assert_redirected_to envasadora_report_path(report)
    assert_nil report.reload.sent_at
  end

  test "new form starts blank and rejects omitted numbers while preserving explicitly entered zeros" do
    sign_in_with_google
    get new_envasadora_report_path
    assert_response :success
    EnvasadoraReport::REQUIRED_NUMERIC_FIELDS.each do |field|
      assert_select "input[name='envasadora_report[#{field}]'][required]" do |inputs|
        assert inputs.first["value"].blank?, field
      end
    end
    assert_no_difference("EnvasadoraReport.count") do
      post envasadora_reports_path, params: { envasadora_report: @attributes.except("prodhaver") }
    end
    assert_response :unprocessable_entity
    assert_select ".alert-danger"
    assert_select "input[name='envasadora_report[prodhaver]']" do |inputs|
      assert inputs.first["value"].blank?
    end
    assert_select "input[name='envasadora_report[prodvento]'][value='0']"
    assert_no_difference("EnvasadoraReport.count") do
      post envasadora_reports_path, params: { envasadora_report: @attributes.merge(prodhaver: "") }
    end
    assert_response :unprocessable_entity
  end

  test "delivery failure leaves the report available for correction and retry" do
    sign_in_with_google
    EnvasadoraReportMailer.stub(:report, ->(*) { raise IOError }) do
      post envasadora_reports_path, params: { envasadora_report: @attributes }
    end
    report = EnvasadoraReport.last
    assert_redirected_to report
    assert_match /No se pudo confirmar/, flash[:alert]
    assert_nil report.sent_at
    assert_difference "ActionMailer::Base.deliveries.size", 1 do
      patch envasadora_report_path(report), params: { envasadora_report: { silo19a: 8 } }
    end
    assert report.reload.sent_at?
    assert_equal 8, report.silo19a
    assert_equal report.recipients.sort, ActionMailer::Base.deliveries.last.to.sort
  end

  test "duplicate submissions return the saved report without emailing twice" do
    sign_in_with_google
    payload = { submission_id: SecureRandom.uuid, envasadora_report: @attributes }
    assert_difference [ "EnvasadoraReport.count", "ActionMailer::Base.deliveries.size" ], 1 do
      post envasadora_reports_path, params: payload
      first_location = response.location
      post envasadora_reports_path, params: payload
      assert_redirected_to first_location
    end
  end

  test "expired sessions return to the new form after login without resubmitting" do
    sign_in_with_google
    travel 13.hours do
      assert_no_difference [ "EnvasadoraReport.count", "ActionMailer::Base.deliveries.size" ] do
        post envasadora_reports_path, params: { envasadora_report: @attributes }
        assert_redirected_to login_path
        sign_in_with_google
        assert_redirected_to new_envasadora_report_path
      end
    end
  end

  test "authentication required" do
    get envasadora_reports_path
    assert_redirected_to login_path
  end

  test "quality fields are optional whole counts and survive form submission and preview" do
    sign_in_with_google
    get new_envasadora_report_path
    assert_response :success
    EnvasadoraReport::HAVER_QUALITY_FIELDS.each_key do |field|
      assert_select "input[name='envasadora_report[#{field}]'][min='0'][step='1'][value='0']"
    end
    %w[sacos_rotos_vento sacos_no_reconocidos_vento sacos_descartados_vento bigbags_rotos].each do |field|
      assert_select "input[name='envasadora_report[#{field}]']" do |inputs|
        assert inputs.first["value"].blank?, field
      end
    end
    EnvasadoraReport::HAVER_QUALITY_FIELDS.each_key do |field|
      assert_no_difference("EnvasadoraReport.count") do
        post envasadora_reports_path, params: { envasadora_report: @attributes.merge(field => "1.5") }
      end
      assert_response :unprocessable_entity
    end
    post envasadora_reports_path, params: { envasadora_report: @attributes.merge(
      sacos_rotos_haver: 7, sacos_no_reconocidos_haver: 52, sacos_descartados_haver: 113,
      sacos_no_reconocidos_vento: 15, sacos_descartados_vento: 21
    ) }
    report = EnvasadoraReport.last
    assert_equal 7, report.sacos_rotos_haver
    assert_equal 52, report.sacos_no_reconocidos_haver
    assert_equal 113, report.sacos_descartados_haver
    assert_equal 15, report.sacos_no_reconocidos_vento
    assert_equal 21, report.sacos_descartados_vento
    follow_redirect!
    assert_select "th", text: "Sacos no reconocidos Haver"
    assert_select "th", text: "Sacos descartados Haver"
    assert_select "th", text: "Sacos no reconocidos Ventomatic"
    assert_select "th", text: "Sacos descartados Ventomatic"
  end

  test "saving immediately emails the full list with configured cement" do
    sign_in_with_google
    get new_envasadora_report_path
    assert_response :success
    assert_select 'td[data-field="silo19_cement"]', text: "Extra"
    assert_select 'td[data-field="silo20_cement"]', text: "Ultra"
    assert_difference "EnvasadoraReport.count" do
      assert_difference "ActionMailer::Base.deliveries.size", 1 do
        post envasadora_reports_path, params: { envasadora_report: @attributes.merge(author_email: "forged@example.com", sent_at: Time.current) }
      end
    end
    report = EnvasadoraReport.last
    assert_equal [ 0, 0, 0 ], report.values_at(*EnvasadoraReport::HAVER_QUALITY_FIELDS.keys)
    assert_equal "Ultra", report.silo20_cement
    assert_equal "usuario@msindustrial.cl", report.author_email
    assert report.sent_at?
    follow_redirect!
    assert_response :success
    assert_select "h1", "Reporte envasadora"
    mail = ActionMailer::Base.deliveries.last
    assert_equal "Reporte envasadora — #{report.date} — #{report.turno}", mail.subject
    assert_equal report.recipients.sort, mail.to.sort
    assert_includes mail.text_part.decoded, "19 (Extra)"
    assert_includes mail.html_part.decoded, "19 (Extra)"
    assert_includes mail.html_part.decoded, "2.000"
    assert_includes mail.text_part.decoded, "2.000"
    assert_not_includes mail.html_part.decoded, "2000,00"
    assert report.reload.sent_at
    assert_no_difference "ActionMailer::Base.deliveries.size" do
      post send_email_envasadora_report_path(report)
    end
    get envasadora_reports_path
    assert_response :success
  end

  test "pending reports can only be sent to the full list" do
    sign_in_with_google
    report = EnvasadoraReport.create!(@attributes.merge(author_email: "usuario@msindustrial.cl"))
    get envasadora_report_path(report)
    assert_select "button", text: "Enviar correo interno", count: 0
    assert_no_difference("ActionMailer::Base.deliveries.size") do
      post send_email_envasadora_report_path(report), params: { audience: "internal" }
    end
    assert_difference("ActionMailer::Base.deliveries.size", 1) do
      post send_email_envasadora_report_path(report)
    end
    assert_equal report.recipients.sort, ActionMailer::Base.deliveries.last.to.sort
    assert report.reload.sent_at?
  end

  test "unrecognized email audience does not send or close the report" do
    sign_in_with_google
    report = EnvasadoraReport.create!(@attributes.merge(author_email: "usuario@msindustrial.cl"))
    assert_no_difference("ActionMailer::Base.deliveries.size") do
      post send_email_envasadora_report_path(report), params: { audience: "someone@example.com" }
    end
    assert_nil report.reload.sent_at
  end

  test "invalid measurements rerender without saving or sending" do
    sign_in_with_google
    assert_no_difference [ "EnvasadoraReport.count", "ActionMailer::Base.deliveries.size" ] do
      post envasadora_reports_path, params: { envasadora_report: @attributes.merge(silo19a: "") }
    end
    assert_response :unprocessable_entity
  end

  test "form limits all production hours and server rejects overlong shifts" do
    sign_in_with_google
    get new_envasadora_report_path
    EnvasadoraReport::HOUR_FIELDS.each do |field|
      assert_select "input[name='envasadora_report[#{field}]'][min='0'][max='9'][step='0.01']", count: 1
    end
    assert_no_difference("EnvasadoraReport.count") do
      post envasadora_reports_path, params: { envasadora_report: @attributes.merge(date: "2026-10-26", horas_haver: "65") }
    end
    assert_response :unprocessable_entity
    assert_select ".alert-danger"
    assert_no_difference("EnvasadoraReport.count") do
      post envasadora_reports_path, params: { envasadora_report: @attributes.merge(date: "2026-10-31", turno: "TM", horas_vento: "6.5") }
    end
    assert_response :unprocessable_entity
    assert_select "input[name='envasadora_report[horas_vento]'][max='6']", count: 1
  end

  test "corrected historical hours recalculate the displayed hourly tonnage" do
    sign_in_with_google
    report = EnvasadoraReport.new(@attributes.merge(date: "2026-10-26", turno: "TT", author_email: "Histórico Excel", prodhaver: 14808, horas_haver: 65, source_fingerprint: "corrected-rate", source_data: { "present_fields" => %w[prodhaver horas_haver], "invalid_fields" => [ "horas_haver" ], "cells" => { "Horas Haver" => "65.0", "Haver Ton/h" => "5.7" } }))
    report.save!(validate: false)
    report.correct_historical_hours!("horas_haver", "6.5", reason: "Corrección solicitada")
    get envasadora_report_path(report)
    assert_response :success
    assert_select "tr", text: /Horas Haver.*6,5.*Original: 65.0/
    assert_select "tr", text: /Haver Ton\/h.*56,95.*Recalculado.*Original: 5.7/
  end

  test "author can correct a draft but sent reports and other authors are protected" do
    sign_in_with_google
    report = EnvasadoraReport.create!(@attributes.merge(author_email: "usuario@msindustrial.cl"))
    get edit_envasadora_report_path(report)
    assert_response :success
    patch envasadora_report_path(report), params: { envasadora_report: { silo19_cement: "Ultra", silo19a: 8 } }
    assert_equal "HPM", report.reload.silo19_cement
    assert_equal 8, report.silo19a
    assert report.sent_at?
    patch envasadora_report_path(report), params: { envasadora_report: { silo19_cement: "Extra", silo19a: 9 } }
    assert_equal "HPM", report.reload.silo19_cement
    assert_equal 8, report.silo19a
    report.update!(sent_at: nil, author_email: "other@msindustrial.cl")
    patch envasadora_report_path(report), params: { envasadora_report: { silo19_cement: "Extra", silo19a: 9 } }
    assert_equal "HPM", report.reload.silo19_cement
    assert_equal 8, report.silo19a
  end

  test "only author can send" do
    report = EnvasadoraReport.create!(@attributes.merge(author_email: "another@msindustrial.cl"))
    sign_in_with_google
    assert_no_difference "ActionMailer::Base.deliveries.size" do
      post send_email_envasadora_report_path(report)
      post send_email_envasadora_report_path(report), params: { audience: "internal" }
    end
    assert_nil report.reload.sent_at
  end
end
