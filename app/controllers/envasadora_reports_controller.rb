class EnvasadoraReportsController < ApplicationController
  rescue_from ActionController::InvalidAuthenticityToken do |error|
    raise error unless %w[create update].include?(action_name)

    redirect_to login_return_path, status: :see_other, alert: "La sesión cambió. Revisa los datos y vuelve a enviar."
  end

  before_action :set_report, only: [ :show, :edit, :update, :send_email ]
  before_action :protect_historical_report, only: [ :edit, :update, :send_email ]

  def index
    scope = EnvasadoraReport.all
    scope = scope.where("date >= ?", Date.iso8601(params[:from])) if params[:from].present? && params[:to].blank?
    if params[:from].present? && params[:to].present?
      scope = scope.where(date: Date.iso8601(params[:from])..Date.iso8601(params[:to]))
    elsif params[:to].present?
      scope = scope.where("date <= ?", Date.iso8601(params[:to]))
    end
    scope = scope.where(turno: params[:turno]) if EnvasadoraReport::SHIFTS.key?(params[:turno])
    @pagy, @reports = pagy(scope.order(date: :desc, created_at: :desc, id: :desc), limit: 50)
  rescue Date::Error
    redirect_to envasadora_reports_path, alert: "Usa fechas válidas para consultar el histórico."
  end

  def new
    @report = EnvasadoraReport.new(new_report_attributes.merge(date: Time.current.in_time_zone("America/Santiago").to_date))
  end

  def create
    @report = EnvasadoraReport.new(new_report_attributes.merge(params.require(:envasadora_report).permit(*EnvasadoraReport::INPUT_FIELDS).to_h))
    @report.author_email = current_user[:email]
    token = params[:submission_id].to_s
    @report.submission_id = token.match?(/\A[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}\z/i) ? token : SecureRandom.uuid
    return show_existing if existing_submission

    if params[:displayed_cements].present? && params[:displayed_cements] != @report.values_at(*EnvasadoraReport::SILO_CEMENT_FIELDS).join("|")
      @report.errors.add(:base, "Cambió la configuración de silos. Revisa los cementos actualizados y vuelve a guardar.")
      return render :new, status: :unprocessable_entity
    end

    begin
      saved = @report.save
    rescue ActiveRecord::RecordNotUnique
      raise unless existing_submission

      return show_existing
    end

    if saved
      deliver_report
    else
      render :new, status: :unprocessable_entity
    end
  end

  def show; end

  def edit
    return redirect_to @report, alert: "Solo el autor puede editar un reporte pendiente de envío." unless editable?

    render :new
  end

  def update
    saved = @report.with_lock do
      return redirect_to @report, alert: "Solo el autor puede editar un reporte pendiente de envío." unless editable?

      @report.update(params.require(:envasadora_report).permit(*EnvasadoraReport::INPUT_FIELDS))
    end
    return render :new, status: :unprocessable_entity unless saved

    flash[:saved_edit] = @report.id
    deliver_report
  end

  def send_email
    return redirect_to @report, alert: "Solo el autor puede enviar este reporte." unless @report.author_email == current_user[:email]

    if params.key?(:audience) && params[:audience] != "normal"
      return redirect_to @report, alert: "Solo se permite enviar a la lista completa. Actualiza la página antes de enviar."
    end

    deliver_report
  end

  private

  def login_return_path
    case action_name
    when "create" then new_envasadora_report_path
    when "update" then edit_envasadora_report_path(params[:id])
    else super
    end
  end

  def existing_submission
    @existing_submission ||= EnvasadoraReport.find_by(author_email: current_user[:email], submission_id: @report.submission_id)
  end

  def show_existing
    redirect_to existing_submission, notice: "Este reporte ya se guardó. Revisa el estado del correo antes de reintentar."
  end

  def deliver_report
    @report.with_lock do
      unless @report.sent_at?
        EnvasadoraReportMailer.report(@report).deliver_now
        @report.update!(sent_at: Time.current)
      end
    end
    redirect_to @report, notice: "Reporte envasadora enviado a la lista completa."
  rescue StandardError => error
    Rails.logger.error("Envasadora report delivery failed: #{error.class}")
    redirect_to @report, alert: "No se pudo confirmar el envío. El reporte sigue guardado; verifica la recepción antes de reintentar."
  end

  def new_report_attributes
    EnvasadoraReport::REQUIRED_NUMERIC_FIELDS.index_with(nil)
      .merge(EnvasadoraReport::HAVER_QUALITY_FIELDS.keys.index_with(0), SiloDefault.for_user(current_user[:email]))
  end

  def protect_historical_report
    return unless @report.historical?

    redirect_to @report, alert: "Este reporte es un histórico importado. Se conserva el original y no se edita ni se envía por correo."
  end

  def editable?
    @report.author_email == current_user[:email] && !@report.sent_at?
  end

  def set_report
    @report = EnvasadoraReport.find(params[:id])
  end
end
