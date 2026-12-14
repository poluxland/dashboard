class PmmTruck < ApplicationRecord
  CHILE = Time.find_zone!("America/Santiago")
  TYPES = [ "Plano", "BRU", "Batea 20", "Batea 40", "Silo", "Otro" ].freeze
  CAUSES = [ "Normal", "Masivo", "Paisas colación", "Paisas cambio turno", "sin BRU", "BRU sin caídas",
            "Falla Cargador frontal", "Exceso puntos de atención", "Sobrestock", "Otros" ].freeze
  INPUTS = %i[fecha pmm_material_id tipo llegada llamada salida next_day_departure patente cause motive number other].freeze

  self.skip_time_zone_conversion_for_attributes = %i[llegada llamada salida]
  attribute :next_day_departure, :boolean, default: false

  belongs_to :pmm_material
  validates :patente, :fecha, :llegada, :tipo, presence: true, on: :capture
  validates :llegada, :salida, presence: true, on: :departure
  normalizes :patente, with: ->(value) { value.strip.upcase }

  before_validation :set_wait, on: %i[capture departure], if: :update_wait?
  validate :confirm_next_day_departure, on: %i[capture departure], if: :update_wait?

  scope :measured, -> { where(finished: true).or(where(finished: nil, wait: 1..)) }
  scope :on_site, ->(today) { where(finished: false).or(where(finished: nil, wait: ..1, fecha: today)) }
  scope :dispatched, -> { where(finished: true).or(where(finished: nil, wait: 2..).where.not(salida: nil)) }
  scope :by_recent_departure, -> {
    order(Arel.sql("fecha + salida + CASE WHEN salida < llegada THEN INTERVAL '1 day' ELSE INTERVAL '0 days' END DESC NULLS LAST"), id: :desc)
  }

  def pending?
    finished.nil? ? salida.nil? || wait.to_i <= 1 : !finished
  end

  def on_site?(today)
    finished == false || (finished.nil? && fecha == today && wait && wait <= 1)
  end

  private

  def update_wait?
    validation_context == :departure || new_record? || will_save_change_to_llegada? || will_save_change_to_salida?
  end

  def confirm_next_day_departure
    return unless llegada && salida && salida < llegada && !next_day_departure

    errors.add(:base, "La salida es anterior a la llegada. Corrige la hora o confirma que el camión salió al día siguiente.")
  end

  def set_wait
    self.finished = salida.present?
    self.wait = ((salida - llegada) % 1.day.to_i / 60).to_i if salida && llegada
    self.wait = nil if salida.nil?
  end
end
