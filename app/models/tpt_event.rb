class TptEvent < ApplicationRecord
  belongs_to :tpt_import
  validates :impact, :production_state, :reason, :started_at, :source_fingerprint, presence: true
  validates :duration_seconds, numericality: true

  # Match whole placeholders only, so a specific diagnosis is never dropped by substring.
  MISSING_REASON = "^(0|missin(g)?reason|noreason(provided)?|unknownreason|" \
                   "(fallas?|parada|detencion)?(sin(causa|razon|motivo)(registrad[oa]|especificad[oa]|definid[oa]|identificad[oa])?|" \
                   "(causa|razon|motivo)(desconocid[oa]|no(registrad[oa]|especificad[oa]|definid[oa]|identificad[oa]))))$"

  def missing_reason?
    reason.downcase.tr("ó", "o").gsub(/[^[:alnum:]]/, "").match?(MISSING_REASON)
  end

  scope :with_reason, -> {
    where("regexp_replace(translate(lower(reason), 'óÓ', 'oo'), '[^[:alnum:]]', '', 'g') !~ ?", MISSING_REASON)
  }
  scope :nonnegative, -> { where("duration_seconds >= 0") }
end
