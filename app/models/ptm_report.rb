class PtmReport < ApplicationRecord
  TONS_PER_SACK = 0.025
  BAG_FIELDS = { broken_bags: "Sacos rotos", discarded_bags: "Sacos descartados", unrecognized_bags: "Sacos no reconocidos" }.freeze
  SHIFT_HOURS = 8
  SHIFT_MINUTES = SHIFT_HOURS * 60
  SHIFTS = { "TN" => "Noche", "TM" => "Mañana", "TT" => "Tarde" }.freeze
  has_many :ptm_events, dependent: :destroy, inverse_of: :ptm_report
  accepts_nested_attributes_for :ptm_events, allow_destroy: true, reject_if: :all_blank
  validates :date, :author_email, presence: true
  validates :shift, inclusion: { in: SHIFTS.keys }, uniqueness: { scope: :date }
  validates :production, *BAG_FIELDS.keys, numericality: { only_integer: true, greater_than_or_equal_to: 0 }, allow_nil: true
  validate :event_minutes_fit_shift, unless: -> { source_key.present? }

  def stopped_minutes
    ptm_events.reject(&:marked_for_destruction?).sum { |event| event.minutes.to_d }
  end

  def usable_times?
    review_notes.blank? && ptm_events.all? { |event| event.minutes.present? } && stopped_minutes <= SHIFT_MINUTES
  end

  private

  def event_minutes_fit_shift
    errors.add(:base, "Las detenciones no pueden superar los 480 minutos del turno.") if stopped_minutes > SHIFT_MINUTES
  end
end
