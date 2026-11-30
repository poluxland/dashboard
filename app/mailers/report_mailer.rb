class ReportMailer < ApplicationMailer
  layout "report_mailer"
  before_action :attach_impromaq_logo

  private

  def attach_impromaq_logo
    attachments.inline["impromaq-logo.png"] = {
      mime_type: "image/png",
      content: File.binread(Rails.root.join("app/assets/images/impromaq-logo.png"))
    }
  end
end
