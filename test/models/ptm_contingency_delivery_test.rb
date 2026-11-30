require "test_helper"

class PtmContingencyDeliveryTest < ActiveSupport::TestCase
  RECIPIENTS = %w[ptm@example.com supervisor@example.com].freeze

  test "a new report is delivered once across worker passes and subsequent edits" do
    report = create_report(Date.new(2026, 11, 29), "Cinta 423")

    assert_difference "ActionMailer::Base.deliveries.size", 1 do
      PtmContingencyNotifications.dispatch_pending(recipients: RECIPIENTS)
      report.reload.update!(resolution: "Definitiva")
      PtmContingencyNotifications.dispatch_pending(recipients: RECIPIENTS)
    end
    assert report.reload.notice_sent_at?
    mail = ActionMailer::Base.deliveries.last
    assert_equal RECIPIENTS, mail.to
    assert_includes mail.subject, report.folio
    assert_includes mail.text_part.decoded, "AST / ART realizada — Sí"
    assert_includes mail.html_part.decoded, "/contingencias-ptm/#{report.id}"
  end

  test "the weekly email includes only the previous week and goes out once on Monday in Chile" do
    monday = Date.new(2026, 11, 30)
    create_report(monday - 8.days, "Fuera de la semana anterior")
    start = create_report(monday - 7.days, "Equipo del lunes")
    finish = create_report(monday - 1.day, "Equipo del domingo")
    create_report(monday, "Fuera de la semana actual")
    zone = Time.find_zone!(PtmContingencyReport::ZONE)

    assert_no_difference "ActionMailer::Base.deliveries.size" do
      PtmContingencyWeeklyDelivery.dispatch_due(reference_time: zone.local(2026, 11, 29, 12), recipients: RECIPIENTS)
      PtmContingencyWeeklyDelivery.dispatch_due(reference_time: zone.local(2026, 11, 30, 7, 59), recipients: RECIPIENTS)
      PtmContingencyWeeklyDelivery.dispatch_due(reference_time: zone.local(2026, 11, 30, 8),
        recipients: RECIPIENTS, start_on: "2026-12-07")
    end
    assert_difference "ActionMailer::Base.deliveries.size", 1 do
      PtmContingencyWeeklyDelivery.dispatch_due(reference_time: zone.local(2026, 11, 30, 8), recipients: RECIPIENTS)
      PtmContingencyWeeklyDelivery.dispatch_due(reference_time: zone.local(2026, 11, 30, 9), recipients: RECIPIENTS)
    end
    mail = ActionMailer::Base.deliveries.last
    assert_equal RECIPIENTS, mail.to
    assert_includes mail.html_part.decoded, start.equipment
    assert_includes mail.text_part.decoded, finish.equipment
    assert_not_includes mail.text_part.decoded, "Fuera de la semana"
    assert PtmContingencyWeeklyDelivery.find_by!(week_start: monday - 7.days).sent_at?
  end

  private

  def create_report(date, equipment)
    PtmContingencyReport.create!(
      occurred_on: date, equipment: equipment, area: "Molino", symptoms: "Falla en puesta en marcha",
      supervisor_contacted: true, risk_assessment_done: true, lockout: "Sí", failure_type: "Eléctrica",
      equipment_stopped: false, resolution: "Pendiente", returned_to_service: false
    )
  end
end
