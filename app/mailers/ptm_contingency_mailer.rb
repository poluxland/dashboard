class PtmContingencyMailer < ApplicationMailer
  helper PtmContingencyReportsHelper

  def created(report:, recipients:)
    @report = report
    mail(to: recipients, subject: "Contingencia PTM #{@report.folio} · #{@report.equipment}")
  end

  def weekly(week_start:, recipients:)
    @week_start = week_start
    @week_end = week_start + 6.days
    @reports = PtmContingencyReport.where(occurred_on: @week_start..@week_end).order(:occurred_on, :id).to_a
    mail(to: recipients, subject: "Resumen semanal de contingencias PTM · #{I18n.l(@week_start)}")
  end
end
