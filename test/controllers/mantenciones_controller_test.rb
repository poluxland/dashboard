require "test_helper"

class MantencionesControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in_with_google
    @mantencion = mantenciones(:one)
  end

  test "download menu offers every specialty and defaults to the full date range" do
    get mantenciones_url
    assert_response :success
    assert_select "button#mantenciones-download-menu", text: "Descargar Excel"
    assert_select "form[action=?][method=get]", descargar_mantenciones_path(format: :xlsx) do
      assert_select "select[name=especialidad] option", count: 3
      assert_select "option[value=todas][selected]", text: "Todas"
      assert_select "option[value=mecanica]", text: "Mecánico"
      assert_select "option[value=electrica]", text: "Eléctrico"
      assert_select "input[name=desde][type=date][required][value='2026-09-02']"
      assert_select "input[name=hasta][type=date][required][value='2026-09-03']"
    end
    get mantenciones_url(especialidad: "mecanica")
    assert_select "#mantenciones_download_specialty option[value=mecanica][selected]"
  end

  test "download exports the complete inclusive date range for all or one specialty" do
    records = 30.times.map do |index|
      Mantencion.create!(fecha: Date.new(2026, 9, 2), especialidad: "Mecánico", actividad: "Actividad descargable #{index}", numero_ot: "000123", comentarios: "=Texto original")
    end
    Mantencion.create!(fecha: Date.new(2026, 9, 1), especialidad: "Mecánico", actividad: "Anterior al rango")
    Mantencion.create!(fecha: Date.new(2026, 9, 4), especialidad: "Eléctrico", actividad: "Posterior al rango")
    { "todas" => 32, "mecanica" => 31, "electrica" => 1 }.each do |specialty, count|
      get descargar_mantenciones_url(format: :xlsx, especialidad: specialty, desde: "2026-09-02", hasta: "2026-09-03", page: 2, q: "sin coincidencias")
      assert_response :success
      assert_equal "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet", response.media_type
      assert_includes response.headers["Content-Disposition"], "mantenciones_#{specialty}_2026-09-02_al_2026-09-03.xlsx"
      Tempfile.create([ "mantenciones-download", ".xlsx" ]) do |file|
        file.binmode
        file.write(response.body)
        file.flush
        sheet = Roo::Excelx.new(file.path).sheet(0)
        assert_equal count + 1, sheet.last_row
        assert_equal "Comentarios", sheet.cell(1, 12)
        dates = (2..sheet.last_row).map { |row| sheet.cell(row, 2) }
        assert dates.all? { |date| (Date.new(2026, 9, 2)..Date.new(2026, 9, 3)).cover?(date) }
        if specialty == "mecanica"
          assert_equal [ "Mecánico" ], (2..sheet.last_row).map { |row| sheet.cell(row, 3) }.uniq
          row = (2..sheet.last_row).find { |index| sheet.cell(index, 7) == records.last.actividad }
          assert_equal "000123", sheet.cell(row, 10)
          assert_equal "=Texto original", sheet.cell(row, 12)
          assert_nil sheet.formula(row, 12)
        end
      end
    end
  end

  test "download rejects missing invalid and inverted dates and unknown specialties" do
    [
      { desde: "", hasta: "2026-09-03" },
      { desde: "2026-09-02", hasta: "" },
      { desde: "2026-02-30", hasta: "2026-09-03" },
      { desde: "2026-09-04", hasta: "2026-09-03" },
      { desde: "2026-09-02", hasta: "2026-09-03", especialidad: "no-existe" }
    ].each do |filters|
      get descargar_mantenciones_url(**filters, format: :xlsx)
      assert_response :unprocessable_entity
      assert_equal "text/html", response.media_type
      assert_select ".alert-danger[role=alert]"
      assert_nil response.headers["Content-Disposition"]
    end
  end

  test "download requires the corporate session" do
    delete logout_path
    get descargar_mantenciones_url(format: :xlsx, desde: "2026-09-02", hasta: "2026-09-03")
    assert_redirected_to login_path
  end

  test "detalle por área requiere elegir un área y maneja selecciones vacías" do
    get area_mantenciones_url
    assert_response :success
    assert_select "select[name='area'] option[value='P416']"
    assert_select "canvas", count: 0
    assert_select "a.active[href=?]", area_mantenciones_path

    get area_mantenciones_url(area: "NO-EXISTE")
    assert_response :success
    assert_select ".alert-warning", text: /El área solicitada no existe/
    assert_select "tbody tr", count: 0

    get area_mantenciones_url(area: "P416", year: 2000)
    assert_response :success
    assert_select ".alert-info", text: /No hay mantenciones de esta área/
  end

  test "detalle por área aísla registros y separa semanas entre años" do
    previous = Mantencion.create!(fecha: Date.new(2025, 9, 3), semana: 36,
      especialidad: "Mecánico", area: "p416", codigo: "WT02",
      actividad: "Actividad anterior", planificacion: "Adicional", estado: 0)
    get area_mantenciones_url(area: " p416 ")
    assert_response :success
    assert_select "select[name='area'] option[selected][value='P416']"
    assert_select "#areaTotal .h2", text: "2"
    assert_select "#areaPending .h2", text: "1"
    assert_select "#areaCompleted .h2", text: "1"
    assert_select "#areaEquipment .h2", text: "2"
    assert_select "#mantencion_#{previous.id}"
    assert_select "#mantencion_#{mantenciones(:two).id}", count: 0
    assert_select "#areaAvanceChartCard .chart-data li", text: "2025 · S36: 0.0"
    assert_select "#areaAvanceChartCard .chart-data li", text: "2026 · S36: 100.0"
    assert_select "canvas", count: 7

    get area_mantenciones_url(area: "P416", year: 2026, semana: 36, especialidad: "electrica")
    assert_select "#areaTotal .h2", text: "1"
    assert_select "#mantencion_#{previous.id}", count: 0
    assert_select "#mantencion_#{@mantencion.id}"
    assert_select "a[href=?]", area_mantenciones_path(area: "P416"), text: "Limpiar"
  end

  test "detalle agrupa áreas por los primeros cuatro caracteres y filtra el grupo completo" do
    records = %w[P513 P5133 P513X P513-01 P514X P51].map.with_index do |area, index|
      Mantencion.create!(fecha: Date.new(2026, 9, 3), especialidad: "Eléctrico",
        area: area, actividad: "Actividad #{area}", estado: index.zero? ? 100 : 0)
    end
    get area_mantenciones_url(area: "P513")
    assert_response :success
    assert_select "select[name='area'] option[value='P513']", count: 1
    assert_select "select[name='area'] option[value='P5133']", count: 0
    assert_select "select[name='area'] option[value='P513X']", count: 0
    assert_select "select[name='area'] option[value='P514']", count: 1
    assert_select "select[name='area'] option[value='P51']", count: 1
    assert_select "#areaTotal .h2", text: "4"
    assert_select "#areaCompleted .h2", text: "1"
    assert_select "#areaPending .h2", text: "3"
    assert_select "#areaEstadoChartCard .chart-data li", text: "No iniciada (0%): 3"
    records.first(4).each { |record| assert_select "#mantencion_#{record.id}" }
    records.last(2).each { |record| assert_select "#mantencion_#{record.id}", count: 0 }

    get area_mantenciones_url(area: " p513x ", year: 2026, semana: 36, especialidad: "electrica")
    assert_select "select[name='area'] option[selected][value='P513']"
    assert_select "#areaTotal .h2", text: "4"

    get area_mantenciones_url(area: "P514")
    assert_select "#areaTotal .h2", text: "1"
    assert_select "#mantencion_#{records[4].id}"
  end

  test "detalle por área distingue estados y duraciones desconocidos" do
    Mantencion.create!(fecha: Date.new(2026, 9, 3), especialidad: "Eléctrico",
      area: "P513", actividad: "Inspección pendiente")
    get area_mantenciones_url(area: "P513")
    assert_response :success
    assert_select "#areaUnknown .h2", text: "1"
    assert_select "#areaPending .h2", text: "0"
    assert_select "#areaHours .h2", text: "—"
    assert_select "#areaAverage .h2", text: "—"
  end

  test "detalle por área pagina el historial conservando el resumen y filtros" do
    30.times do |index|
      Mantencion.create!(fecha: Date.new(2026, 9, 3), area: "P513",
        especialidad: "Eléctrico", actividad: "Actividad #{index}", estado: 0)
    end
    get area_mantenciones_url(area: "P513", year: 2026)
    assert_response :success
    assert_select "#areaTotal .h2", text: "30"
    next_page = css_select(".pagination a").filter_map { |link| link["href"] }.find { |href| href.include?("page=2") }
    assert next_page
    assert_includes next_page, "area=P513"
    assert_includes next_page, "year=2026"
    get next_page
    assert_response :success
    assert_select "#areaTotal .h2", text: "30"
    assert_select "#mantencion_#{@mantencion.id}", count: 0
  end

  test "exporta todo el historial del grupo con filtros y valores completos" do
    records = 30.times.map do |index|
      Mantencion.create!(fecha: Date.new(2026, 9, 3), area: index.even? ? "P513" : "P513X",
        especialidad: "Eléctrico", actividad: "Actividad #{index} " * 10,
        comentarios: "=Texto completo #{index}", numero_ot: "000123", estado: 50, duracion: 2.5)
    end
    Mantencion.create!(fecha: Date.new(2025, 9, 3), area: "P5133", especialidad: "Eléctrico", actividad: "Otro año")
    Mantencion.create!(fecha: Date.new(2026, 9, 3), area: "P513", especialidad: "Mecánico", actividad: "Otra especialidad")
    Mantencion.create!(fecha: Date.new(2026, 9, 10), area: "P513", especialidad: "Eléctrico", actividad: "Otra semana")
    filters = { area: "P513", year: 2026, semana: 36, especialidad: "electrica" }
    get area_mantenciones_url(**filters, page: 2)
    assert_select "a[href=?]", area_mantenciones_path(**filters, format: :xlsx), text: "Descargar Excel"

    get area_mantenciones_url(**filters, format: :xlsx, page: 2)
    assert_response :success
    assert_equal "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet", response.media_type
    assert_match(/attachment; filename=mantenciones_p513_\d{8}\.xlsx/, response.headers["Content-Disposition"])
    Tempfile.create([ "area-export", ".xlsx" ]) do |file|
      file.binmode
      file.write(response.body)
      file.flush
      sheet = Roo::Excelx.new(file.path).sheet(0)
      assert_equal 31, sheet.last_row
      assert_equal "Comentarios", sheet.cell(1, 12)
      assert_equal records.last.actividad, sheet.cell(2, 7)
      assert_equal records.last.comentarios, sheet.cell(2, 12)
      assert_equal "000123", sheet.cell(2, 10)
      assert_equal Date.new(2026, 9, 3), sheet.cell(2, 2)
      assert_equal 0.5, sheet.cell(2, 9)
      assert_equal 2.5, sheet.cell(2, 11)
      assert_nil sheet.formula(2, 12)
      assert_equal [ "P513", "P513X" ], (2..31).map { |row| sheet.cell(row, 4) }.uniq.sort
    end
  end

  test "no exporta sin un área válida" do
    [ nil, "NO-EXISTE" ].each do |area|
      get area_mantenciones_url(area: area, format: :xlsx)
      assert_response :unprocessable_entity
    end
  end

  test "muestra el listado y el acceso desde Informe" do
    get mantenciones_url

    assert_response :success
    assert_select "h1", text: "Mantenciones"
    assert_select "tbody tr[id^='mantencion_']", count: 2
    assert_select "a[href=?]", mantenciones_path, text: "Mantenciones"
    assert_select "a[href=?]", mantenciones_path(especialidad: "electrica"), text: "M. Eléctrica"
    assert_select "a[href=?]", mantenciones_path(especialidad: "mecanica"), text: "M. Mecánica"
    assert_select "a[href=?]", graficos_mantenciones_path, text: "Gráficos de mantenciones"
    assert_select "a[href=?]", pendientes_mantenciones_path, text: "Pendientes"
    assert_select "a[href=?]", graficos_mantenciones_path, text: "Ver gráficos"
    assert_select "th", text: "Duración del trabajo"
  end

  test "desglose cuenta los tipos solo dentro del Plan y conserva otras planificaciones" do
    Mantencion.create!(fecha: Date.new(2026, 9, 9), especialidad: "Eléctrico",
                       actividad: "Reprogramada", planificacion: "Reprogramado")
    Mantencion.create!(fecha: Date.new(2026, 9, 9), especialidad: "Eléctrico",
                       actividad: "Correctivo del plan", planificacion: "Plan",
                       tipo_mantencion: "Correctivo No programado")
    get desglose_mantenciones_url
    assert_response :success
    assert_select "a.active[href=?]", desglose_mantenciones_path, text: "Desglose"
    assert_select "#breakdown-total .breakdown-count", text: "4"
    assert_select "[data-planning='Plan']", text: /50% del total/
    assert_select "[data-planning='Adicional'] .breakdown-count", text: "1"
    assert_select "[data-planning='Reprogramado'] .breakdown-count", text: "1"
    assert_select "[data-maintenance-type='Preventiva']", text: /50% del Plan.*25% del total/m
    assert_select "[data-maintenance-type='Correctivo Programado'] .breakdown-count", text: "0"
    assert_select "[data-maintenance-type='Correctivo No programado'] .breakdown-count", text: "1"
  end

  test "desglose filtra y maneja un Plan vacío o un total vacío" do
    get desglose_mantenciones_url(especialidad: "mecanica", year: 2026, semana: 36)
    assert_response :success
    assert_select "#breakdown-total .breakdown-count", text: "1"
    assert_select "[data-planning='Plan'] .breakdown-count", text: "0"
    assert_select "[data-maintenance-type] span", text: "0% del Plan", count: 3
    assert_select "select[name='especialidad'] option[selected][value='mecanica']"
    assert_select "form[action=?]", desglose_mantenciones_path

    get desglose_mantenciones_url(year: 2000)
    assert_response :success
    assert_select "#breakdown-total .breakdown-count", text: "0"
    assert_select ".alert-info", text: "No hay tareas para los filtros seleccionados."
  end

  test "desglose incluye los extremos del tramo entre años y recalcula porcentajes" do
    [
      [ 2025, 1, "Plan", "Preventiva", "Eléctrico" ],
      [ 2025, 2, "Plan", "Preventiva", "Eléctrico" ],
      [ 2025, 30, "Plan", "Correctivo Programado", "Eléctrico" ],
      [ 2026, 10, "Adicional", "Correctivo No programado", "Mecánico" ],
      [ 2026, 11, "Plan", "Preventiva", "Eléctrico" ]
    ].each do |year, week, planning, type, specialty|
      Mantencion.create!(fecha: Date.commercial(year, week, 3), semana: week,
                         actividad: "Tarea del tramo", especialidad: specialty,
                         planificacion: planning, tipo_mantencion: type)
    end
    filters = { desde_year: 2025, desde_semana: 2, hasta_year: 2026, hasta_semana: 10 }
    get desglose_mantenciones_url(**filters)
    assert_response :success
    assert_select "#breakdown-total .breakdown-count", text: "3"
    assert_select "[data-planning='Plan'] .breakdown-count", text: "2"
    assert_select "[data-planning='Plan']", text: /66[,.]7% del total/
    assert_select "[data-planning='Adicional'] .breakdown-count", text: "1"
    assert_select "[data-maintenance-type='Preventiva']", text: /50% del Plan.*33[,.]3% del total/m
    filters.each do |key, value|
      assert_select "select[name='#{key}'] option[selected][value='#{value}']"
    end

    get desglose_mantenciones_url(**filters, especialidad: "electrica")
    assert_select "#breakdown-total .breakdown-count", text: "2"
    assert_select "[data-planning='Plan']", text: /100% del total/

    get desglose_mantenciones_url(desde_year: 2026, desde_semana: 10, hasta_year: 2026, hasta_semana: 10)
    assert_select "#breakdown-total .breakdown-count", text: "1"
    assert_select "[data-planning='Plan'] .breakdown-count", text: "0"
  end

  test "desglose valida rangos incompletos invertidos e inválidos" do
    [
      { desde_year: 2025 },
      { desde_year: 2026, desde_semana: 11, hasta_year: 2026, hasta_semana: 10 },
      { desde_year: 2026, desde_semana: 54, hasta_year: 2026, hasta_semana: 55 },
      { desde_year: "error", desde_semana: 1, hasta_year: 2026, hasta_semana: 10 }
    ].each do |filters|
      get desglose_mantenciones_url(**filters)
      assert_response :success
      assert_select ".alert-warning", count: 1
      assert_select "#breakdown-total", count: 0
    end

    get desglose_mantenciones_url(desde_year: "", desde_semana: "", hasta_year: "", hasta_semana: "")
    assert_select ".alert-warning", count: 0
    assert_select "#breakdown-total .breakdown-count", text: "2"
  end

  test "muestra solamente las mantenciones pendientes" do
    without_state = Mantencion.create!(
      fecha: Date.new(2026, 9, 4),
      especialidad: "Eléctrico",
      actividad: "Tarea sin estado"
    )

    get pendientes_mantenciones_url

    assert_response :success
    assert_select "h1", text: "Mantenciones pendientes"
    assert_select "#mantencion_#{mantenciones(:one).id}", count: 0
    assert_select "#mantencion_#{mantenciones(:two).id}", count: 1
    assert_select "#mantencion_#{without_state.id}", count: 1
    assert_select "a[href=?].active", pendientes_mantenciones_path, text: "Pendientes"
  end

  test "muestra los gráficos y agrupa categorías normalizadas" do
    @mantencion.update!(planificacion: " plan ")
    Mantencion.create!(
      semana: 37,
      fecha: Date.new(2026, 9, 9),
      especialidad: "ELÉCTRICA",
      area: "p416",
      codigo: "wt02",
      tipo_mantencion: "preventivo",
      actividad: "Prueba semanal",
      planificacion: "PLAN",
      estado: 100,
      duracion: 2
    )

    get graficos_mantenciones_url

    assert_response :success
    assert_select "h1", text: "Gráficos de mantenciones"
    assert_select "canvas", count: 8
    assert_select "#mantencionesPlanificacionBarrasChartCard .chart-data li", text: "Plan: 66.7"
    assert_select "#mantencionesPlanificacionBarrasChartCard .chart-data li", text: "Adicional: 33.3"
    assert_select "#mantencionesPlanificacionChartCard .chart-data li", text: "Plan: 2"
    assert_select "#mantencionesEspecialidadChartCard .chart-data li", text: "Eléctrico: 2"
    assert_select "#mantencionesAreaChartCard .chart-data li", text: "P416: 2"
    assert_select "#mantencionesWithOtCard .h2", text: "2"
    assert_select "#mantencionesWithOtCard", text: /66[,.]7% del total/
    assert_select "#mantencionesProgrammedCard .h2", text: /66[,.]7%/
    assert_select "#mantencionesUnprogrammedCard .h2", text: /33[,.]3%/
    assert_select "#mantencionesSemanaChart", count: 0
    assert_select "#mantencionesDuracionChart", count: 0
    assert_select "div", text: "Duración total", count: 0
  end

  test "filtra los gráficos por especialidad, año y semana" do
    get graficos_mantenciones_url(especialidad: "mecanica", year: 2026, semana: 36)

    assert_response :success
    assert_select "select[name='especialidad'] option[selected][value='mecanica']"
    assert_select "select[name='year'] option[selected][value='2026']"
    assert_select "select[name='semana'] option[selected][value='36']", text: "Semana 36"
    assert_select "#mantencionesEspecialidadChartCard .chart-data li", text: "Mecánico: 1"
  end

  test "muestra las cinco últimas por planificación y enlaza cada listado completo" do
    categories = { "Plan" => "Planificadas", "Adicional" => "Adicionales", "Reprogramado" => "Reprogramadas" }
    categories.each_key do |planning|
      6.times do |index|
        Mantencion.create!(fecha: Date.new(2026, 11, 1) + index, especialidad: "Eléctrico",
          actividad: "#{planning} #{index}", planificacion: planning)
      end
    end
    Mantencion.create!(fecha: "2026-11-07", especialidad: "Mecánico", actividad: "Otra especialidad", planificacion: "Plan")

    get graficos_mantenciones_url, params: { especialidad: "electrica", from: "2026-11-01", to: "2026-11-10" }
    assert_response :success
    categories.each do |planning, label|
      assert_select "section[aria-label=?]", label do
        assert_select "tbody tr", count: 5
        assert_select "tbody a" do |links|
          assert_equal 5.downto(1).map { |index| "#{planning} #{index}" }, links.map(&:text)
        end
        assert_select "a[href=?]", mantenciones_path(planificacion: planning), text: "Ver todas las #{label.downcase}"
      end
    end

    get mantenciones_path(planificacion: "Reprogramado")
    assert_response :success
    assert_select "tbody tr", count: 6

    delete logout_path
    get graficos_mantenciones_url
    assert_response :success
    assert_select "#recent-maintenance-title", count: 0
  end

  test "mantiene el período elegido al pasar de gráficos al historial y su Excel" do
    included = Mantencion.create!(fecha: "2026-12-31", area: "P513", especialidad: "Eléctrico", actividad: "Dentro del período")
    excluded = Mantencion.create!(fecha: "2027-01-03", area: "P513", especialidad: "Eléctrico", actividad: "Fuera del período")
    dates = { from: "2026-12-31", to: "2027-01-02", especialidad: "electrica" }

    get graficos_mantenciones_url(**dates, year: 2025, semana: 1)
    assert_response :success
    assert_select "#mantencionesTotalCard .h2", text: "1"
    assert_select "a[href=?]", area_mantenciones_path(**dates), text: "Detalle por área"

    get area_mantenciones_url(**dates, area: "P513")
    assert_response :success
    assert_select "#mantencion_#{included.id}"
    assert_select "#mantencion_#{excluded.id}", count: 0
    assert_select "a[href=?]", area_mantenciones_path(**dates, area: "P513", format: :xlsx), text: "Descargar Excel"
  end

  test "filtra las mantenciones eléctricas" do
    get mantenciones_url(especialidad: "electrica")

    assert_response :success
    assert_select "h1", text: "Mantención eléctrica"
    assert_select "#mantencion_#{mantenciones(:one).id}", count: 1
    assert_select "#mantencion_#{mantenciones(:two).id}", count: 0
  end

  test "filtra las mantenciones mecánicas" do
    get mantenciones_url(especialidad: "mecanica")

    assert_response :success
    assert_select "h1", text: "Mantención mecánica"
    assert_select "#mantencion_#{mantenciones(:one).id}", count: 0
    assert_select "#mantencion_#{mantenciones(:two).id}", count: 1
  end

  test "busca mantenciones por texto y conserva el filtro de especialidad" do
    get mantenciones_url(especialidad: "mecanica", q: "motor")

    assert_response :success
    assert_select "input[name='q'][value='motor']"
    assert_select "#mantencion_#{mantenciones(:one).id}", count: 0
    assert_select "#mantencion_#{mantenciones(:two).id}", count: 1
    assert_select "input[name='especialidad'][value='mecanica'][type='hidden']"
  end

  test "busca mantenciones por número de OT" do
    get mantenciones_url(q: mantenciones(:one).numero_ot)

    assert_response :success
    assert_select "#mantencion_#{mantenciones(:one).id}", count: 1
    assert_select "#mantencion_#{mantenciones(:two).id}", count: 0
  end

  test "muestra el formulario con todas las columnas del informe" do
    get new_mantencion_url

    assert_response :success
    assert_select "input[name='mantencion[fecha]'][value=?]", Time.find_zone!("America/Santiago").today.iso8601
    %w[
      semana fecha especialidad area codigo tipo_mantencion actividad
      planificacion estado numero_ot duracion comentarios
    ].each do |field|
      assert_select "[name='mantencion[#{field}]']", count: 1
    end

    assert_select "select[name='mantencion[planificacion]'] option", text: "Plan"
    assert_select "select[name='mantencion[planificacion]'] option", text: "Adicional"
    assert_select "select[name='mantencion[planificacion]'] option", text: "Reprogramado"
    assert_select "input[name='mantencion[planificacion]']", count: 0
    assert_select "select[name='mantencion[tipo_mantencion]'] option", text: "Preventiva"
    assert_select "select[name='mantencion[tipo_mantencion]'] option", text: "Correctivo Programado"
    assert_select "select[name='mantencion[tipo_mantencion]'] option", text: "Correctivo No programado"
    assert_select "select[name='mantencion[tipo_mantencion]'] option", text: "Reprogramar"
    assert_select "input[name='mantencion[tipo_mantencion]']", count: 0
    assert_select "label[for='mantencion_duracion']", text: "Duración del trabajo"
  end

  test "preselecciona especialidad mecánica desde su filtro" do
    get new_mantencion_url(especialidad: "mecanica")

    assert_response :success
    assert_select "input[name='mantencion[especialidad]'][value='Mecánico']", count: 1
  end

  test "crea una mantención" do
    assert_difference("Mantencion.count") do
      post mantenciones_url, params: {
        mantencion: {
          semana: 37,
          fecha: "2026-09-09",
          especialidad: "Eléctrico",
          area: "P513",
          codigo: "PM01",
          tipo_mantencion: "Preventivo",
          actividad: "Mantención de equipo",
          planificacion: "Plan",
          estado: 75,
          numero_ot: "55390000",
          duracion: 2.5,
          comentarios: "Pendiente de prueba final"
        }
      }
    end

    mantencion = Mantencion.order(:created_at).last
    assert_redirected_to mantenciones_url
    assert_equal "55390000", mantencion.numero_ot
    assert_equal "P513", mantencion.area
    assert_equal 75, mantencion.estado
  end

  test "rechaza una mantención inválida" do
    assert_no_difference("Mantencion.count") do
      post mantenciones_url, params: {
        mantencion: { fecha: "", especialidad: "", actividad: "" }
      }
    end

    assert_response :unprocessable_entity
  end

  test "muestra una mantención" do
    get mantencion_url(@mantencion)

    assert_response :success
    assert_select "h1", text: "Detalle de mantención"
    assert_select "div.text-body-secondary.small", text: "Duración del trabajo"
  end

  test "muestra el formulario de edición" do
    get edit_mantencion_url(@mantencion)

    assert_response :success
  end

  test "actualiza una mantención" do
    patch mantencion_url(@mantencion), params: {
      mantencion: { estado: 80, comentarios: "Trabajo avanzado" }
    }

    assert_redirected_to mantenciones_url
    assert_equal 80, @mantencion.reload.estado
    assert_equal "Trabajo avanzado", @mantencion.comentarios
  end

  test "elimina una mantención" do
    assert_difference("Mantencion.count", -1) do
      delete mantencion_url(@mantencion)
    end

    assert_redirected_to mantenciones_url
  end
  test "planning shortcuts filter independently of completion and preserve search" do
    record = Mantencion.create!(fecha: Date.new(2026, 9, 9), especialidad: "Eléctrico", actividad: "Revisión especial", planificacion: "Reprogramado", estado: 100)
    get reprogramado_mantenciones_url(q: "especial")
    assert_response :success
    assert_select "#mantencion_#{record.id}", count: 1
    assert_select "#mantencion_#{@mantencion.id}", count: 0
    assert_select "input[name='planificacion'][value='Reprogramado']"
    assert_select "a.active[href=?]", reprogramado_mantenciones_path
    assert_select "a.active[href=?]", mantenciones_path, count: 0
    get adicional_mantenciones_url
    assert_response :success
    assert_select "#mantencion_#{mantenciones(:two).id}", count: 1
    assert_select "#mantencion_#{record.id}", count: 0
    assert_select "#mantenimientoDropdown + ul li a", text: "Reprogramado"
    assert_select "#mantenimientoDropdown + ul li a", text: "Adicional"
  end

  test "weekly planning chart only displays the latest 38 weeks" do
    Mantencion.create!(fecha: Date.new(2026, 1, 1), semana: 1, especialidad: "Eléctrico", actividad: "Inicio de año", planificacion: "Plan")
    Mantencion.create!(fecha: Date.new(2026, 10, 28), semana: 44, especialidad: "Eléctrico", actividad: "Semana reciente", planificacion: "Reprogramado")
    get graficos_mantenciones_url(year: 2026)
    assert_response :success
    selector = "#mantencionesPlanificacionSemanalChartCard .chart-data li"
    assert_select selector, count: 38 * 3
    assert_select selector, text: "2026 · S6 · Plan: 0", count: 0
    assert_select selector, text: "2026 · S7 · Plan: 0"
    assert_select selector, text: "2026 · S44 · Reprogramado: 1"
  end

  test "weekly planning counts include zeros and distinguish years" do
    Mantencion.create!(fecha: Date.new(2025, 9, 3), semana: 36, especialidad: "Eléctrico", actividad: "Anterior", planificacion: "Reprogramado")
    Mantencion.create!(fecha: Date.new(2026, 9, 16), semana: 38, especialidad: "Eléctrico", actividad: "Nueva", planificacion: "Reprogramado")
    get graficos_mantenciones_url
    assert_response :success
    selector = "#mantencionesPlanificacionSemanalChartCard .chart-data li"
    assert_select selector, text: "2025 · S36 · Reprogramado: 1"
    assert_select selector, text: "2026 · S36 · Plan: 1"
    assert_select selector, text: "2026 · S36 · Adicional: 1"
    assert_select selector, text: "2026 · S36 · Reprogramado: 0"
    assert_select selector, text: "2026 · S37 · Plan: 0"
    assert_select selector, text: "2026 · S38 · Reprogramado: 1"
    get graficos_mantenciones_url(year: 2026, especialidad: "mecanica", semana: 36)
    assert_select selector, count: 3
    assert_select selector, text: "2026 · S36 · Plan: 0"
    assert_select selector, text: "2026 · S36 · Adicional: 1"
    get graficos_mantenciones_url(year: 2000)
    assert_response :success
    assert_select "canvas", count: 0
  end
end
