class PtmInspectionFindingsController < ApplicationController
  before_action :set_finding, only: %i[edit update]

  def index
    @date_range = date_range_filter
    scope = @date_range.apply(PtmInspectionFinding.all, :inspection_date)
    counts = scope.group(:finding_detected, :priority, :status).count
    @total_inspections = counts.values.sum
    @total_findings = 0
    @high_priority = 0
    @pending = 0
    @completed = 0
    counts.each do |(finding_detected, priority, status), count|
      next unless finding_detected

      @total_findings += count
      @high_priority += count if priority == "Alta"
      @pending += count if status == "Pendiente"
      @completed += count if status == "Completado"
    end
    @completion = 100.0 * @completed / @total_findings if @total_findings.positive?

    @query = params.expect(:q).to_s.strip if params[:q].present?
    @result = params[:result].presence_in(%w[with_finding no_finding])
    @priority = params[:priority].presence_in(PtmInspectionFinding::PRIORITIES)
    @status = params[:status].presence_in(PtmInspectionFinding::STATUSES)
    @pagy, @findings = pagy(filtered_findings(scope).order(inspection_date: :desc, id: :desc), limit: 30, overflow: :last_page)
  end

  def new
    @finding = PtmInspectionFinding.new(inspection_date: Time.find_zone!("America/Santiago").today, finding_detected: nil)
    render :form
  end

  def create
    @finding = PtmInspectionFinding.new(finding_params)
    if @finding.save
      redirect_to ptm_inspection_findings_path, notice: "Inspección registrada.", status: :see_other
    else
      render :form, status: :unprocessable_entity
    end
  end

  def edit
    render :form
  end

  def update
    if @finding.update(finding_params)
      redirect_to ptm_inspection_findings_path, notice: "Inspección actualizada.", status: :see_other
    else
      render :form, status: :unprocessable_entity
    end
  end

  private

  def filtered_findings(scope)
    scope = scope.where(finding_detected: @result == "with_finding") if @result
    scope = scope.where(priority: @priority) if @priority
    scope = scope.where(status: @status) if @status
    if @query.present?
      pattern = "%#{PtmInspectionFinding.sanitize_sql_like(@query)}%"
      scope = scope.where("equipment_tag ILIKE :pattern OR area ILIKE :pattern OR description ILIKE :pattern", pattern:)
    end
    scope
  end

  def set_finding
    @finding = PtmInspectionFinding.find(params.expect(:id))
  end

  def finding_params
    params.expect(ptm_inspection_finding: %i[
      inspection_date equipment_tag area finding_detected description corrective_action failure_type priority status
    ])
  end
end
