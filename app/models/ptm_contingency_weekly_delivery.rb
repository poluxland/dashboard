class PtmContingencyWeeklyDelivery < ApplicationRecord
  SEND_HOUR = 11

  def self.dispatch_due(reference_time: Time.current, recipients: PtmContingencyNotifications.recipients,
    start_on: ENV["PTM_CONTINGENCY_WEEKLY_START_ON"])
    local_time = reference_time.in_time_zone(PtmContingencyReport::ZONE)
    return if recipients.empty? || !local_time.monday? || local_time.hour < SEND_HOUR
    return if start_on.present? && local_time.to_date < Date.iso8601(start_on)

    week_start = local_time.to_date - 7.days
    find_or_create_by!(week_start: week_start).deliver!(recipients)
  end

  def deliver!(recipients)
    with_lock do
      return if sent_at?

      PtmContingencyMailer.weekly(week_start: week_start, recipients: recipients).deliver_now
      update!(sent_at: Time.current)
    end
  end
end
