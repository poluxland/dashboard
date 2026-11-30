class PtmContingencyReport < ApplicationRecord
  ZONE = "America/Santiago".freeze
  FAILURE_TYPES = %w[Mecánica Eléctrica Instrumentación Lubricación Operacional Otra].freeze
  RESOLUTIONS = %w[Definitiva Provisoria Pendiente].freeze
  LOCKOUT_STATES = [ "Sí", "No", "No aplica" ].freeze
  PRIORITIES = %w[Alta Media Baja].freeze
  PHOTO_TYPES = %w[image/jpeg image/png image/webp].freeze
  PHOTO_LIMIT = 6
  PHOTO_UPLOAD_LIMIT = 10.megabytes

  has_many_attached :photos
  normalizes :equipment, :area, with: ->(value) { value.squish }
  normalizes :symptoms, :requester, :work_order, :team, :special_permits,
    :probable_cause, :corrective_action, :final_condition, :materials, :follow_up, :received_by,
    with: ->(value) { value.strip }

  validates :occurred_on, :equipment, :area, :symptoms, presence: true
  validates :supervisor_contacted, :risk_assessment_done, :equipment_stopped, :returned_to_service, inclusion: { in: [ true, false ] }
  validates :failure_type, inclusion: { in: FAILURE_TYPES }
  validates :resolution, inclusion: { in: RESOLUTIONS }
  validates :lockout, inclusion: { in: LOCKOUT_STATES }
  validates :follow_up_priority, inclusion: { in: PRIORITIES }, allow_blank: true
  validates :downtime_minutes, numericality: { only_integer: true, greater_than: 0 }, allow_nil: true
  before_validation :clear_downtime, if: -> { equipment_stopped == false }
  validate :validate_photos

  def folio
    "PTM-#{id}"
  end

  private

  def clear_downtime
    self.downtime_minutes = nil
  end

  def validate_photos
    errors.add(:photos, "pueden ser hasta seis por reporte") if photos.size > PHOTO_LIMIT
    if photos.any? { |photo| !photo.content_type.in?(PHOTO_TYPES) || photo.byte_size > PHOTO_UPLOAD_LIMIT }
      errors.add(:photos, "deben ser JPG, PNG o WEBP y pesar hasta 10 MB cada una")
    end
  end
end
