class SiloDefault < ApplicationRecord
  SHARED_ID = 1
  USER_EMAILS = %w[
    jose.jerez@msindustrial.cl
    supervisor.envasadora@msindustrial.cl
    fernando.gonzalez@msindustrial.cl
  ].freeze

  def self.available_to?(email)
    USER_EMAILS.include?(email.to_s.strip.downcase)
  end

  def self.for_user(email)
    fields = EnvasadoraReport::SILO_CEMENT_FIELDS
    defaults = EnvasadoraReport.column_defaults.slice(*fields).merge("silo20_cement" => "Ultra")
    return defaults unless available_to?(email)

    saved = where(id: SHARED_ID).pick(:cements)
    saved ? defaults.merge(saved.slice(*fields)) : defaults
  end

  def self.save_shared(cements)
    fields = EnvasadoraReport::SILO_CEMENT_FIELDS
    return false unless fields.all? { |field| EnvasadoraReport::CEMENTS.include?(cements[field]) }

    upsert({ id: SHARED_ID, cements: cements.slice(*fields) })
    true
  end
end
