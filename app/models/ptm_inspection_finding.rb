class PtmInspectionFinding < ApplicationRecord
  PRIORITIES = [ "Alta", "Media", "Baja" ].freeze
  STATUSES = [ "Pendiente", "Programar", "En proceso", "Completado" ].freeze

  normalizes :equipment_tag, :area, :description, :corrective_action, :failure_type, with: ->(value) { value.strip }

  validates :inspection_date, :equipment_tag, :area, :description, :failure_type, presence: true
  validates :priority, inclusion: { in: PRIORITIES }
  validates :status, inclusion: { in: STATUSES }
end
