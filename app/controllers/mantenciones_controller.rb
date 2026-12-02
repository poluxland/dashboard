class MantencionesController < ApplicationController
  SPECIALTY_FILTERS = {
    "electrica" => {
      title: "Mantención eléctrica",
      description: "Informe de ejecución de mantenimiento eléctrico",
      default: "Eléctrico",
      values: %w[eléctrico eléctrica]
    },
    "mecanica" => {
      title: "Mantención mecánica",
      description: "Informe de ejecución de mantenimiento mecánico",
      default: "Mecánico",
      values: %w[mecánico mecánica]
    }
  }.freeze

  before_action :set_mantencion, only: %i[show edit update destroy]
  skip_before_action :authenticate_user!, only: :graficos

  def index
    @date_range = date_range_filter
    scope = @date_range.apply(Mantencion.order(fecha: :desc, created_at: :desc), :fecha)
    filter = specialty_filter
    @search_query = params[:q].to_s.squish
    @planning_filter = params[:planificacion].presence_in(Mantencion::PLANNING_OPTIONS)
    scope = scope.where(planificacion: @planning_filter) if @planning_filter
    @pending_filter = params[:pendientes] == "1"
    scope = scope.where("estado IS NULL OR estado != ?", 100) if @pending_filter
    scope = scope.search(@search_query) if @search_query.present?

    if filter
      scope = scope.where("LOWER(especialidad) IN (?)", filter[:values])
      @especialidad_filter = params[:especialidad]
      @page_title = filter[:title]
      @page_description = filter[:description]
    elsif @pending_filter
      @page_title = "Mantenciones pendientes"
      @page_description = "Mantenciones cuyo estado de cumplimiento todavía no alcanza el 100%"
    else
      @page_title = "Mantenciones"
      @page_description = "Registro de mantenciones eléctricas y mecánicas"
    end

    if @planning_filter
      @page_title = "Mantenciones · #{@planning_filter}"
      @page_description = "Actividades con planificación #{@planning_filter.downcase}"
    end

    @pagy, @mantenciones = pagy(scope)
    first_date, last_date = Mantencion.pick(Arel.sql("MIN(fecha)"), Arel.sql("MAX(fecha)"))
    today = Time.find_zone!("America/Santiago").today
    @download_from = params[:desde].presence || @date_range.range&.begin || first_date || today
    @download_to = params[:hasta].presence || @date_range.range&.end || last_date || today
  end

  def descargar
    specialty = params[:especialidad].presence || "todas"
    unless specialty == "todas" || SPECIALTY_FILTERS.key?(specialty)
      @download_error = "Selecciona Todas, Mecánico o Eléctrico para descargar."
      return render_download_error
    end

    dates = %i[desde hasta].map { |field| params[field].to_s }
    unless dates.all? { |date| date.match?(/\A\d{4}-\d{2}-\d{2}\z/) }
      @download_error = "Selecciona una fecha Desde y una fecha Hasta válidas."
      return render_download_error
    end
    from, to = dates.map { |date| Date.iso8601(date) }
    if from > to
      @download_error = "La fecha Desde debe ser anterior o igual a la fecha Hasta."
      return render_download_error
    end

    scope = Mantencion.where(fecha: from..to)
    scope = scope.where("LOWER(especialidad) IN (?)", SPECIALTY_FILTERS.fetch(specialty)[:values]) unless specialty == "todas"
    @mantenciones_xlsx = scope.order(fecha: :desc, id: :desc)
    response.headers["Content-Disposition"] = "attachment; filename=mantenciones_#{specialty}_#{from.iso8601}_al_#{to.iso8601}.xlsx"
    render :area, formats: [ :xlsx ]
  rescue Date::Error
    @download_error = "Selecciona una fecha Desde y una fecha Hasta válidas."
    render_download_error
  end

  def graficos
    records = report_scope.to_a
    build_chart_data(records)
    if signed_in?
      @recent_by_planning = records.select(&:fecha)
        .sort_by { |record| [ record.fecha, record.created_at, record.id ] }
        .reverse.group_by(&:planificacion)
        .transform_values { |group| group.first(5) }
    end
  end

  def area
    area_variants = Mantencion.distinct.pluck(:area).group_by { |value| Mantencion.canonical_identifier(value)&.first(4) }
    @available_areas = area_variants.keys.compact.sort
    @selected_area = Mantencion.canonical_identifier(params[:area])&.first(4)
    @invalid_area = @selected_area.present? && !@available_areas.include?(@selected_area)
    scope = @selected_area.present? && !@invalid_area ? Mantencion.where(area: area_variants[@selected_area]) : Mantencion.none
    scope = report_scope(scope)
    if request.format.xlsx?
      return head :unprocessable_entity if @selected_area.blank? || @invalid_area

      @mantenciones_xlsx = scope.order(fecha: :desc, id: :desc)
      response.headers["Content-Disposition"] =
        "attachment; filename=mantenciones_#{@selected_area.parameterize}_#{Date.current.strftime('%Y%m%d')}.xlsx"
      return render :area
    end

    records = scope.to_a
    build_chart_data(records)
    @pending_count = records.count { |record| record.estado.present? && record.estado < 100 }
    @unknown_state_count = records.count { |record| record.estado.nil? }
    @recorded_durations = records.filter_map(&:duracion)
    @total_duration = @recorded_durations.sum
    @equipment_count = records.filter_map { |record| Mantencion.canonical_identifier(record.codigo) }.uniq.size
    @first_date, @last_date = records.filter_map(&:fecha).minmax
    equipment = grouped_counts(records, fallback: "Sin código") { |record| Mantencion.canonical_identifier(record.codigo) }
    @equipment_labels, @equipment_values = chart_arrays(equipment.first(12).to_h)
    # Keep each year's weeks separate when displaying the complete area history.
    weeks = records.select { |record| record.fecha.present? && record.semana.present? }
      .group_by { |record| [ record.fecha.year, record.semana ] }.sort.to_h
    @week_labels = weeks.keys.map { |year, week| "#{year} · S#{week}" }
    @weekly_average_state_values = weeks.values.map do |week_records|
      states = week_records.filter_map(&:estado).map(&:to_f)
      (states.sum / states.size).round(1) if states.any?
    end
    @pagy, @mantenciones = pagy(scope.order(fecha: :desc, id: :desc))
  end

  def desglose
    counts = report_scope.group(:planificacion, :tipo_mantencion).count
    @breakdown_total = counts.values.sum
    @planning_counts = { "Adicional" => 0, "Plan" => 0 }
    @plan_type_counts = Mantencion::MAINTENANCE_TYPE_OPTIONS.first(3).index_with { 0 }

    counts.each do |(planning, type), count|
      planning = planning.presence || "Sin planificación"
      @planning_counts[planning] = @planning_counts.fetch(planning, 0) + count
      next unless planning == "Plan"

      type = type.presence || "Sin tipo de mantención"
      @plan_type_counts[type] = @plan_type_counts.fetch(type, 0) + count
    end
  end

  def show
  end

  def new
    today = Time.find_zone!("America/Santiago").today
    filter = specialty_filter
    @especialidad_filter = params[:especialidad] if filter
    @mantencion = Mantencion.new(
      fecha: today,
      semana: today.cweek,
      especialidad: filter&.fetch(:default) || "Eléctrico"
    )
  end

  def edit
  end

  def create
    @especialidad_filter = params[:especialidad] if specialty_filter
    @mantencion = Mantencion.new(mantencion_params)

    if @mantencion.save
      redirect_to mantenciones_path(especialidad: @especialidad_filter), notice: "Mantención creada correctamente."
    else
      render :new, status: :unprocessable_entity
    end
  end

  def update
    if @mantencion.update(mantencion_params)
      redirect_to mantenciones_path, notice: "Mantención actualizada correctamente.", status: :see_other
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    @mantencion.destroy!
    redirect_to mantenciones_path, notice: "Mantención eliminada correctamente.", status: :see_other
  end

  private

  def render_download_error
    index
    render :index, formats: [ :html ], content_type: "text/html", status: :unprocessable_entity
  end

  def report_scope(scope = Mantencion.all)
    @date_range = date_range_filter
    @available_years = scope.where.not(fecha: nil).pluck(:fecha).map(&:year).uniq.sort.reverse
    @selected_year = params[:year].to_s if params[:year].to_s.match?(/\A\d{4}\z/)
    @selected_specialty = params[:especialidad].to_s if specialty_filter
    @selected_week = params[:semana].to_s if params[:semana].to_s.match?(/\A(?:[1-9]|[1-4]\d|5[0-3])\z/)

    week_range_requested = !@date_range.requested? && action_name == "desglose" &&
      %i[desde_year desde_semana hasta_year hasta_semana].any? { |key| params[key].present? }
    if @date_range.requested?
      @selected_year = @selected_week = nil
      scope = @date_range.apply(scope, :fecha)
    end

    if @selected_year.present? && !week_range_requested
      year = @selected_year.to_i
      scope = scope.where(fecha: Date.new(year, 1, 1)..Date.new(year, 12, 31))
    end

    if (filter = specialty_filter)
      scope = scope.where("LOWER(especialidad) IN (?)", filter[:values])
    end

    @available_weeks = scope.where.not(semana: nil).distinct.reorder(:semana).pluck(:semana)
    scope = scope.where(semana: @selected_week.to_i) if @selected_week.present? && !week_range_requested
    scope = apply_breakdown_range(scope) if week_range_requested

    scope.reorder(nil)
  end

  def apply_breakdown_range(scope)
    @range_values = params.permit(:desde_year, :desde_semana, :hasta_year, :hasta_semana).to_h
    valid = %w[desde hasta].all? do |endpoint|
      @range_values["#{endpoint}_year"].to_s.match?(/\A[1-9]\d{3}\z/) &&
        @range_values["#{endpoint}_semana"].to_s.match?(/\A(?:[1-9]|[1-4]\d|5[0-3])\z/)
    end
    unless valid
      @range_error = "Selecciona el año y la semana de inicio y de término del tramo."
      return scope.none
    end

    first = @range_values["desde_year"].to_i * 100 + @range_values["desde_semana"].to_i
    last = @range_values["hasta_year"].to_i * 100 + @range_values["hasta_semana"].to_i
    if first > last
      @range_error = "El inicio del tramo debe ser anterior o igual a su término."
      return scope.none
    end

    scope.where("EXTRACT(YEAR FROM fecha) * 100 + semana BETWEEN ? AND ?", first, last)
  end

  def set_mantencion
    @mantencion = Mantencion.find(params.expect(:id))
  end

  def specialty_filter
    SPECIALTY_FILTERS[params[:especialidad].to_s]
  end

  def mantencion_params
    params.expect(
      mantencion: [
        :semana,
        :fecha,
        :especialidad,
        :area,
        :codigo,
        :tipo_mantencion,
        :actividad,
        :planificacion,
        :estado,
        :numero_ot,
        :duracion,
        :comentarios
      ]
    )
  end

  def build_chart_data(records)
    states = records.filter_map(&:estado).map(&:to_f)

    @total_mantenciones = records.size
    @completed_mantenciones = states.count { |state| state >= 100 }
    @average_state = states.any? ? (states.sum / states.size).round(1) : nil
    @with_ot_count = records.count { |record| record.numero_ot.present? }
    programmed_count = records.count { |record| record.planificacion == "Plan" }
    @with_ot_percentage = percentage(@with_ot_count, @total_mantenciones)
    @programmed_percentage = percentage(programmed_count, @total_mantenciones)
    @unprogrammed_percentage = percentage(@total_mantenciones - programmed_count, @total_mantenciones)

    set_state_chart(records)
    set_category_chart(records, :planning, "Sin planificación") do |record|
      Mantencion.canonical_planning(record.planificacion)
    end
    set_category_chart(records, :specialty, "Sin especialidad") do |record|
      Mantencion.canonical_specialty(record.especialidad)
    end
    set_category_chart(records, :maintenance_type, "Sin tipo") do |record|
      Mantencion.canonical_maintenance_type(record.tipo_mantencion)
    end
    set_area_chart(records)
    set_weekly_state_chart(records)
    set_weekly_planning_chart(records)
  end

  def set_state_chart(records)
    counts = {
      "Completada (100%)" => 0,
      "En progreso (1–99%)" => 0,
      "No iniciada (0%)" => 0,
      "Sin estado" => 0
    }

    records.each do |record|
      label = if record.estado.nil?
        "Sin estado"
      elsif record.estado.zero?
        "No iniciada (0%)"
      elsif record.estado >= 100
        "Completada (100%)"
      else
        "En progreso (1–99%)"
      end
      counts[label] += 1
    end

    @state_labels, @state_values = chart_arrays(counts.reject { |_label, count| count.zero? })
  end

  def set_category_chart(records, name, fallback, &block)
    counts = grouped_counts(records, fallback:, &block)
    instance_variable_set("@#{name}_labels", counts.keys)
    instance_variable_set("@#{name}_values", counts.values)
  end

  def set_area_chart(records)
    counts = grouped_counts(records, fallback: "Sin área") do |record|
      Mantencion.canonical_identifier(record.area)
    end
    top_areas = counts.first(12)
    remaining_count = counts.drop(12).sum { |_label, count| count }
    top_areas << [ "Otras áreas", remaining_count ] if remaining_count.positive?
    @area_labels, @area_values = chart_arrays(top_areas.to_h)
  end

  def set_weekly_state_chart(records)
    records_with_week = records.select { |record| record.semana.present? }
    if @date_range.range
      by_week = records_with_week.group_by { |record| [ record.fecha.year, record.semana ] }.sort.to_h
      @week_labels = by_week.keys.map { |year, week| "#{year} · S#{week}" }
    else
      by_week = records_with_week.group_by(&:semana).sort.to_h
      @week_labels = by_week.keys.map { |week| "S#{week}" }
    end
    @weekly_average_state_values = by_week.values.map do |week_records|
      states = week_records.filter_map(&:estado).map(&:to_f)
      (states.sum / states.size).round(1) if states.any?
    end
  end

  def set_weekly_planning_chart(records)
    by_week = records.select { |record| record.fecha.present? && record.semana.present? }
      .group_by { |record| [ record.fecha.year, record.semana ] }
    weeks = by_week.keys.group_by(&:first).sort.flat_map do |year, keys|
      first_week, last_week = keys.map(&:last).minmax
      (first_week..last_week).map { |week| [ year, week ] }
    end
    weeks = weeks.last(38) unless @date_range.range
    @weekly_planning_labels = weeks.map { |year, week| "#{year} · S#{week}" }
    @weekly_planning_datasets = Mantencion::PLANNING_OPTIONS.map do |planning|
      { label: planning, data: weeks.map { |key| by_week.fetch(key, []).count { |record| record.planificacion == planning } } }
    end
  end

  def percentage(count, total)
    return if total.zero?

    ((count.to_f / total) * 100).round(1)
  end

  def grouped_counts(records, fallback:)
    records.each_with_object(Hash.new(0)) do |record, counts|
      label = yield(record).presence || fallback
      counts[label] += 1
    end.sort_by { |label, count| [ -count, label ] }.to_h
  end

  def chart_arrays(counts)
    [ counts.keys, counts.values ]
  end
end
