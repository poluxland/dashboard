class PtmContingencyMailer < ReportMailer
  helper PtmContingencyReportsHelper

  def created(report:, recipients:, test: false)
    @report = report
    @report_url = ptm_contingency_report_url(report)
    @preview_filenames = report.photos.each_with_index.filter_map do |photo, index|
      image = PtmContingencyPhoto.preview(photo)
      next unless image

      filename = "contingencia-foto-#{index + 1}.jpg"
      attachments.inline[filename] = { mime_type: "image/jpeg", content: image }
      filename
    end
    subject = "Contingencia PTM #{report.folio} · #{report.equipment}"
    mail(to: recipients, subject: test ? "[PRUEBA] #{subject}" : subject)
  end

  def weekly(week_start:, recipients:)
    @week_start = week_start
    @week_end = week_start + 6.days
    @reports = PtmContingencyReport.where(occurred_on: @week_start..@week_end).order(:occurred_on, :id).to_a
    mail(to: recipients, subject: "Resumen semanal de contingencias PTM · #{I18n.l(@week_start)}")
  end
end
