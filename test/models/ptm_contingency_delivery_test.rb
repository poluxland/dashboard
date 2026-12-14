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

  test "the weekly email includes the previous week and goes out once on Monday at 11 in Chile" do
    monday = Date.new(2026, 11, 30)
    create_report(monday - 8.days, "Fuera de la semana anterior")
    start = create_report(monday - 7.days, "Equipo del lunes")
    create_report(monday, "Fuera de la semana actual")
    zone = Time.find_zone!(PtmContingencyReport::ZONE)

    assert_no_difference "ActionMailer::Base.deliveries.size" do
      PtmContingencyWeeklyDelivery.dispatch_due(reference_time: zone.local(2026, 11, 29, 12), recipients: RECIPIENTS)
      PtmContingencyWeeklyDelivery.dispatch_due(reference_time: zone.local(2026, 11, 30, 10, 59), recipients: RECIPIENTS)
      PtmContingencyWeeklyDelivery.dispatch_due(reference_time: zone.local(2026, 11, 30, 11),
        recipients: RECIPIENTS, start_on: "2026-12-07")
    end
    finish = travel_to(zone.local(2026, 11, 30, 9, 15)) do
      create_report(monday - 1.day, "Equipo del domingo")
    end
    assert_difference "ActionMailer::Base.deliveries.size", 1 do
      PtmContingencyWeeklyDelivery.dispatch_due(reference_time: zone.local(2026, 11, 30, 11), recipients: RECIPIENTS)
      PtmContingencyWeeklyDelivery.dispatch_due(reference_time: zone.local(2026, 11, 30, 12), recipients: RECIPIENTS)
    end
    mail = ActionMailer::Base.deliveries.last
    assert_equal RECIPIENTS, mail.to
    assert_includes mail.html_part.decoded, start.equipment
    assert_includes mail.text_part.decoded, finish.equipment
    assert_not_includes mail.text_part.decoded, "Fuera de la semana"
    assert PtmContingencyWeeklyDelivery.find_by!(week_start: monday - 7.days).sent_at?
  end

  test "the individual preview embeds the evidence photo and targets only its selected recipient" do
    report = create_report(Date.new(2026, 11, 30), "Molino de prueba")
    image = File.binread(Rails.root.join("app/assets/images/impromaq-logo.png"))
    report.photos.attach(io: StringIO.new(image), filename: "evidencia.png", content_type: "image/png")

    email = PtmContingencyMailer.created(report: report, recipients: [ RECIPIENTS.first ], test: true).message
    photo = email.attachments["contingencia-foto-1.jpg"]
    assert_equal [ RECIPIENTS.first ], email.to
    assert_match(/\A\[PRUEBA\]/, email.subject)
    assert photo.inline?
    assert_equal "image/jpeg", photo.mime_type
    assert_operator photo.body.decoded.bytesize, :<, image.bytesize
    html = Nokogiri::HTML(email.html_part.decoded)
    assert_equal photo.url, html.at_css("img[alt='Foto de la contingencia 1']")["src"]
    assert_includes email.text_part.decoded, "/contingencias-ptm/#{report.id}"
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
