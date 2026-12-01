class Soplado < ApplicationRecord
  ZONE = "America/Santiago"
  MEASUREMENTS = {
    presion1: [ "Ducto ascendente P1", "24", -50..50 ],
    presion2: [ "Ducto ascendente P2", "2,5", -30..30 ],
    presion3: [ "CC54 P1", "25", -50..50 ],
    presion4: [ "CC54 P2", "6", -50..50 ],
    presion5: [ "CC54 Temp", "850", 0..1200 ],
    presion6: [ "Quench P1", "3,5", -25..25 ],
    horno: [ "Alimentación horno (t/h)", "120,0", 0..180 ],
    carbon_horno: [ "Carbón horno (t/h)", nil, 0..15 ],
    carbon_precalcinador: [ "Carbón precalcinador (t/h)", nil, 0..15 ],
    so3: [ "SO3", nil, 0..10 ]
  }.freeze

  LABELS = {
    fecha: "Fecha y hora",
    supervisor: "Supervisor",
    **MEASUREMENTS.transform_values(&:first),
    jetin: "Jetin",
    mirillas: "Estado de mirillas",
    tiempo: "Tiempo de la tarea (min)",
    operadores: "Número de operadores",
    observaciones: "Observaciones"
  }.freeze

  validates :fecha, presence: true
  validates :supervisor, presence: true, on: :create
  validates :supervisor, :mirillas, length: { maximum: 255 }
  validates :observaciones, length: { maximum: 5000 }
  validates(*MEASUREMENTS.keys, numericality: true, allow_nil: true)
  validate :validate_measurement_ranges
  validates :tiempo, :operadores, numericality: { only_integer: true, in: (0...2**31) }, allow_nil: true

  def local_fecha
    fecha&.in_time_zone(ZONE)
  end

  private

  def validate_measurement_ranges
    MEASUREMENTS.each do |field, (_, _, range)|
      next unless new_record? || will_save_change_to_attribute?(field)
      next if self[field].nil? || errors[field].any? || range.cover?(self[field])

      errors.add(field, "debe estar entre #{range.begin} y #{range.end}")
    end
  end
end
