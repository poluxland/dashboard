require "csv"

class SopladosController < ApplicationController
  PERIODS = { "7" => "7 días", "30" => "30 días", "90" => "90 días", "year" => "12 meses" }.freeze

  skip_before_action :authenticate_user!, only: %i[new create]
  around_action :use_chilean_time
  before_action :set_soplado, only: %i[show edit update destroy]
  before_action :require_soplado_admin!, only: :destroy

  rate_limit to: 8, within: 1.minute, only: :create

  def index
    @filters = params.permit(:desde, :hasta, :supervisor)
    scope = Soplado.order(fecha: :desc, id: :desc)
    scope = scope.where(fecha: local_midnight(@filters[:desde])..) if @filters[:desde].present?
    scope = scope.where(fecha: ...local_midnight(@filters[:hasta], next_day: true)) if @filters[:hasta].present?
    if @filters[:supervisor].present?
      pattern = "%#{Soplado.sanitize_sql_like(@filters[:supervisor].strip)}%"
      scope = scope.where("supervisor ILIKE ?", pattern)
    end
    respond_to do |format|
      format.html do
        if params[:vista] == "impresion"
          @soplados = scope
          render :imprimir
        else
          @pagy, @soplados = pagy(scope, limit: 30)
        end
      end
      format.csv do
        send_data soplados_csv(scope), filename: "soplado-tc.csv", type: "text/csv; charset=utf-8"
      end
      format.xlsx do
        @soplados = scope
        response.headers["Content-Disposition"] = 'attachment; filename="soplado-tc.xlsx"'
      end
    end
  rescue Date::Error
    redirect_to soplados_path, alert: "Indica fechas válidas para consultar el historial."
  end

  def show
  end

  def graficos
    filters = params.permit(:periodo, :desde, :hasta)
    today = Date.current
    @periods = PERIODS
    @period = filters[:periodo].presence_in(PERIODS.keys) || "year" unless filters[:desde].present? || filters[:hasta].present?
    @hasta = filters[:hasta].present? ? Date.iso8601(filters[:hasta]) : today
    @desde = if filters[:desde].present?
      Date.iso8601(filters[:desde])
    elsif @period && @period != "year"
      @hasta - (@period.to_i - 1)
    else
      @hasta.prev_year
    end
    raise Date::Error if @desde > @hasta

    @dashboard = SopladoDashboard.new(from: @desde, to: @hasta)
  rescue Date::Error
    redirect_to graficos_soplados_path, alert: "Indica un período válido. La fecha Desde debe ser anterior o igual a Hasta."
  end

  def new
    @soplado = Soplado.new(fecha: Time.current)
  end

  def create
    @soplado = Soplado.new(soplado_params)
    if @soplado.save
      SopladoMailer.report(@soplado).deliver_later
      destination = signed_in? ? @soplado : new_soplado_path
      redirect_to destination, notice: "Registro de soplado TC guardado.", status: :see_other
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit
  end

  def update
    if @soplado.update(soplado_params)
      redirect_to @soplado, notice: "Registro actualizado.", status: :see_other
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    @soplado.destroy!
    redirect_to soplados_path, notice: "Registro eliminado.", status: :see_other
  end

  private

  def soplados_csv(scope)
    CSV.generate(+"\uFEFF", col_sep: ";") do |csv|
      csv << [ "N.º Dashboard", "N.º ERP", *Soplado::LABELS.values, *helpers.record_author_labels ]
      scope.each do |record|
        cells = [ *helpers.soplado_export_values(record), *helpers.record_author_values(record) ].map do |value|
          value.is_a?(String) && value.match?(/\A(?:[\t\r\n]|[[:space:]]*[=+\-@])/) ? "'#{value}" : value
        end
        csv << cells
      end
    end
  end

  def use_chilean_time(&action)
    Time.use_zone(Soplado::ZONE, &action)
  end

  def local_midnight(value, next_day: false)
    date = Date.iso8601(value)
    date = date.next_day if next_day
    Time.zone.local(date.year, date.month, date.day)
  end

  def set_soplado
    @soplado = Soplado.find(params.expect(:id))
  end

  def require_soplado_admin!
    head :forbidden unless task_admin?
  end

  def soplado_params
    attributes = params.expect(soplado: Soplado::LABELS.keys)
    Soplado::MEASUREMENTS.each_key do |field|
      attributes[field] = attributes[field].tr(",", ".") if attributes[field].is_a?(String)
    end
    attributes
  end
end
