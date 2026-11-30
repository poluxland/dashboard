class PtmContingencyNotifications
  def self.recipients
    ENV.fetch("PTM_CONTINGENCY_REPORT_RECIPIENTS", "").downcase.split(/[\s,;]+/)
      .select { |email| email.match?(URI::MailTo::EMAIL_REGEXP) }.uniq
  end

  def self.dispatch_pending(recipients: self.recipients)
    return if recipients.empty?

    PtmContingencyReport.where(notice_sent_at: nil).find_each do |report|
      report.with_lock do
        next if report.notice_sent_at?

        PtmContingencyMailer.created(report: report, recipients: recipients).deliver_now
        report.update_columns(notice_sent_at: Time.current)
      end
    rescue StandardError => error
      Rails.logger.error("PTM contingency #{report.id} notice failed: #{error.class}")
    end
  end
end
