class PtmInspectionFinding < ApplicationRecord
  PRIORITIES = [ "Alta", "Media", "Baja" ].freeze
  STATUSES = [ "Pendiente", "Programar", "En proceso", "Completado" ].freeze

  normalizes :equipment_tag, :area, :description, :corrective_action, :failure_type, with: ->(value) { value.strip }

  validates :inspection_date, :equipment_tag, :area, presence: true
  validates :finding_detected, inclusion: { in: [ true, false ] }
  with_options if: :finding_detected? do
    validates :description, :failure_type, presence: true
    validates :priority, inclusion: { in: PRIORITIES }
    validates :status, inclusion: { in: STATUSES }
  end

  before_validation :clear_finding_details, if: -> { finding_detected == false }

  private

  def clear_finding_details
    assign_attributes(description: nil, corrective_action: nil, failure_type: nil, priority: nil, status: nil)
  end
end
