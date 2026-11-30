class PtmContingencyReportsController < ApplicationController
  before_action :set_report, only: %i[show edit update]

  def index
    @pagy, @reports = pagy(PtmContingencyReport.order(occurred_on: :desc, id: :desc), limit: 30, overflow: :last_page)
  end

  def show
  end

  def new
    @report = PtmContingencyReport.new(occurred_on: Time.find_zone!(PtmContingencyReport::ZONE).today)
    render :form
  end

  def create
    @report = PtmContingencyReport.new
    if @report.update(report_params)
      redirect_to @report, notice: "Contingencia registrada.", status: :see_other
    else
      render :form, status: :unprocessable_entity
    end
  end

  def edit
    render :form
  end

  def update
    if @report.update(report_params)
      redirect_to @report, notice: "Contingencia actualizada.", status: :see_other
    else
      render :form, status: :unprocessable_entity
    end
  end

  private

  def set_report
    @report = PtmContingencyReport.with_attached_photos.find(params.expect(:id))
  end

  def report_params
    attributes = params.expect(ptm_contingency_report: [
      :occurred_on, :call_time, :arrival_time, :departure_time, :equipment, :area, :requester, :work_order, :team,
      :supervisor_contacted, :risk_assessment_done, :lockout, :special_permits,
      :symptoms, :probable_cause, :corrective_action, :failure_type, :equipment_stopped, :downtime_minutes,
      :resolution, :returned_to_service, :final_condition, :materials, :follow_up, :follow_up_priority, :received_by,
      { photos: [] }
    ])
    uploads = Array(attributes.delete(:photos)).reject(&:blank?)
    attributes[:photos] = @report.photos.blobs.to_a + uploads if uploads.any?
    attributes
  end
end
