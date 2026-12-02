class PtmContingencyReportsController < ApplicationController
  before_action :set_report, only: %i[show edit update]

  def index
    @date_range = date_range_filter
    scope = @date_range.apply(PtmContingencyReport.all, :occurred_on)
    @pagy, @reports = pagy(scope.order(occurred_on: :desc, id: :desc), limit: 30, overflow: :last_page)
  end

  def show
  end

  def new
    @report = PtmContingencyReport.new(occurred_on: Time.find_zone!(PtmContingencyReport::ZONE).today)
    render :form
  end

  def create
    @report = PtmContingencyReport.new
    save_report("Contingencia registrada.")
  end

  def edit
    render :form
  end

  def update
    @report.with_lock { save_report("Contingencia actualizada.") }
  end

  private

  def set_report
    @report = PtmContingencyReport.with_attached_photos.find(params.expect(:id))
  end

  def report_params
    params.expect(ptm_contingency_report: [
      :occurred_on, :call_time, :arrival_time, :departure_time, :equipment, :area, :requester, :work_order, :team,
      :supervisor_contacted, :risk_assessment_done, :lockout, :special_permits,
      :symptoms, :probable_cause, :corrective_action, :failure_type, :equipment_stopped, :downtime_minutes,
      :resolution, :returned_to_service, :final_condition, :materials, :follow_up, :follow_up_priority, :received_by,
      { photos: [] }
    ])
  end

  def save_report(message)
    attributes = report_params
    uploads = Array(attributes.delete(:photos)).reject(&:blank?)
    @report.assign_attributes(attributes)
    if uploads.any?
      previous_photos = @report.photos.blobs.to_a
      if previous_photos.size + uploads.size > PtmContingencyReport::PHOTO_LIMIT
        raise PtmContingencyPhoto::InvalidUpload, "pueden ser hasta seis por reporte"
      end

      @report.photos = previous_photos + uploads.map { |upload| PtmContingencyPhoto.prepare(upload) }
    end

    if @report.save
      redirect_to @report, notice: message, status: :see_other
    else
      render :form, status: :unprocessable_entity
    end
  rescue PtmContingencyPhoto::InvalidUpload => error
    @report.errors.add(:photos, error.message)
    render :form, status: :unprocessable_entity
  end
end
