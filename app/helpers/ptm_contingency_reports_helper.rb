module PtmContingencyReportsHelper
  FORM_SECTIONS = {
    "Datos generales" => {
      occurred_on: [ "Fecha de la contingencia", :date, true ],
      equipment: [ "Tag / Equipo", :text, true ],
      area: [ "Área", :text, true ],
      requester: [ "Solicitante", :text ],
      work_order: [ "N.º OT / Aviso", :text ],
      call_time: [ "Hora del llamado", :time ],
      arrival_time: [ "Hora de llegada", :time ],
      departure_time: [ "Hora de salida", :time ],
      team: [ "Contratista y personal a cargo", :text ]
    },
    "Seguridad" => {
      supervisor_contacted: [ "Contacto con supervisor", :boolean, true ],
      risk_assessment_done: [ "AST / ART realizada", :boolean, true ],
      lockout: [ "Bloqueo y etiquetado (LOTO)", PtmContingencyReport::LOCKOUT_STATES, true ],
      special_permits: [ "Permisos especiales", :text ]
    },
    "Contingencia e intervención" => {
      symptoms: [ "Motivo del llamado o síntoma", :textarea, true ],
      probable_cause: [ "Causa probable", :textarea ],
      corrective_action: [ "Acción correctiva realizada", :textarea ],
      failure_type: [ "Clasificación de la falla", PtmContingencyReport::FAILURE_TYPES, true ],
      equipment_stopped: [ "Equipo o área detenida", :boolean, true ],
      downtime_minutes: [ "Minutos de detención", :minutes ]
    },
    "Cierre y seguimiento" => {
      resolution: [ "Tipo de solución", PtmContingencyReport::RESOLUTIONS, true ],
      returned_to_service: [ "Equipo entregado en servicio", :boolean, true ],
      final_condition: [ "Condición final y mediciones relevantes", :textarea ],
      materials: [ "Repuestos y materiales utilizados", :textarea ],
      follow_up: [ "Trabajo pendiente o recomendaciones", :textarea ],
      follow_up_priority: [ "Prioridad del trabajo pendiente", PtmContingencyReport::PRIORITIES ],
      received_by: [ "Recibido por", :text ]
    }
  }.freeze

  def contingency_field_value(report, field, type)
    value = report.public_send(field)
    case type
    when :boolean then value ? "Sí" : "No"
    when :date then l(value)
    when :time then value&.strftime("%H:%M")
    else value
    end
  end
end
