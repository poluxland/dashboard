# Productividad y detenciones de la envasadora

Acceso: Reportes → Envasadora → Productividad y detenciones. También se puede
abrir desde VentoHaver TPT. Ruta: `/reporte-envasadora/productividad`.
Requiere sesión corporativa. Es un informe de consulta y usa las cargas existentes;
no incorpora otra carga de Excel ni modifica los reportes de origen.

## Fuentes y calendario

- Producción: `prodhaver` (sacos) y `horas_haver` del último reporte guardado por
  fecha y turno. Incluye borradores y enviados; no suma versiones del mismo turno.
  No usa inventarios, despachos, producción Vento ni Bigbag.
- Detenciones: eventos de `TptEvent`, solo en turnos que tienen reporte de envasadora.
  Si un evento abarca varios turnos, solo se cuentan los tramos con reporte,
  conservando el evento original. Excluye duraciones negativas y muestra su
  cantidad para el período, días y turnos consultados. Omite eventos de duración cero.
- Horarios por fecha de inicio:
  - Lunes: TM 06:00–14:00, TT 14:00–22:00, TN 22:00–06:00.
  - Martes y miércoles: TM 06:00–13:00, TT 13:00–22:00, TN 22:00–06:00.
  - Jueves y viernes: TM 06:00–13:00, TT 13:00–21:00, TN 21:00–06:00.
  - Sábado: solo TM 06:00–12:00; domingo sin programación.
  TN termina al día siguiente y se asigna a la fecha en que empieza.
  Los eventos se recortan a estas ventanas para su asignación, cobertura e indicadores.

## Presentación

Reproduce las visualizaciones del dashboard de referencia
<https://dashboard-envasadora-ptm.netlify.app/> con Bootstrap, tarjetas y navegación
de la aplicación: producción por día/semana/mes y turno, promedios por día de la
semana y turno, Pareto con porcentaje acumulado, detalle del Pareto y detalle por
turno con enlace al reporte de origen. Cada cuadro identifica su fuente. El detalle
por turno muestra solo fecha, día, turno, producción Haver y Vento (sacos),
producción Bigbag (unidades) y horas Haver del Reporte
de envasadora, sin columnas de detenciones, disponibilidad o cobertura TPT.
La tabla pagina en 60 filas; los totales y
gráficos siempre usan todo el período. Los gráficos se cargan mediante Stimulus
y Chart.js 4.4.3, la misma versión usada por otros gráficos de la aplicación.

Filtros: fechas, últimos 7/30 días, mes actual/anterior, todo, turnos, días de la
semana, agrupación del Pareto (razón, estado, impacto), primeras 5–25 causas e
inclusión del tiempo No programada. Los períodos rápidos se anclan en la última
fecha con datos. No seleccionar días/turnos equivale a seleccionar todos.
Los períodos rápidos están siempre visibles. Las fechas, opciones del Pareto,
turnos, días, casillas y botones Aplicar filtros y Restablecer permanecen cerrados al abrir el informe,
en **Turnos, días y filtros adicionales**, con el mismo estilo desplegable de
la sección de horarios y metodología. Los indicadores, gráficos y tablas siguen visibles. El aviso amarillo
de duraciones negativas no se muestra aquí; esos eventos siguen excluidos.

El histórico TPT, Envasadora, el Informe Haver y el correo diario excluyen los
eventos con razón “0” o sin causa registrada (“Missing Reason”, “Missin Reason”, “Falla sin causa”
y variantes). No aportan tiempo observado, detenciones ni fallas. Se conservan
los registros originales de Vorne y los conteos de carga.

TPT no proporciona una columna independiente de equipo y otra de diagnóstico de
falla. Por eso se conserva su clasificación real sin inventar esa separación.
Las causas restantes se agrupan en Otros para que el Pareto llegue al 100%.

## Informe Haver y correo diario de LCA

El enlace del correo fija el corte en hora de Chile y muestra los 30 días hasta
el día anterior. El Pareto web y el del correo muestran las diez primeras causas
sin agrupar el resto en «Otros». El acumulado y el resumen incluyen todas las causas.
Sin corte, la web abre los últimos 30 días con referencia a la última fecha disponible.

En el Informe Haver y su correo se aplican las mismas fórmulas que en PTM (−F −O).
Las horas efectivas son las programadas menos fallas y detenciones operacionales,
incluido el mantenimiento y el tiempo «No programada» dentro del turno.
Los intervalos superpuestos se descuentan una vez y se da prioridad a las fallas.
La disponibilidad divide las horas efectivas por las programadas y la confiabilidad
las divide por la suma de horas efectivas y fallas. Ambas se expresan en porcentaje.
El rendimiento divide los sacos × 0,025 por las horas efectivas de los mismos turnos.
Se usan los turnos con producción positiva. Cuando falta Vorne, se toman las horas
Haver declaradas y se estiman fallas por el 15 % de la operación. Si la declaración
falta, no es positiva o no deja espacio para las fallas, la operación se estima
dividiendo la duración del turno por 1,15. El resto corresponde a paradas operacionales.
Las estimaciones se identifican en el informe y el correo y se calculan al consultar,
sin crear eventos. Al cargar Vorne se usan los registros disponibles en cada turno.
El correo conserva su fecha de corte. Si la cobertura es parcial solo se restan
las detenciones registradas. Los acumulados se calculan con las sumas del período.

## Cálculos y límites de la vista estadística de Envasadora

- Producción total: sacos Haver reportados. El promedio por turno incluye ceros
  declarados; un turno sin reporte es un dato ausente y no entra al promedio.
- Producción/hora (Ton/h): sacos Haver × 0,025 / horas Haver declaradas
  (sacos de 25 kg); no usa una duración fija de turno.
  Si algún turno con producción positiva carece de horas declaradas no se calcula
  el cociente para no dividir toda la producción por una base parcial de horas.
- Detenido por turno: unión de intervalos detenidos seleccionados / turnos con TPT.
- Tiempo detenido: tiempo detenido / tiempo observado en TPT.
- Disponibilidad observada: tiempo registrado operativo / tiempo registrado de
  operación dentro del horario programado. Operación incluye Correr y paradas
  planificadas/no planificadas; excluye No programada. No se supone funcionamiento
  durante períodos sin datos. Cobertura TPT compara el tiempo observado con la
  duración programada del turno (6, 7, 8 o 9 horas según el día y turno).
- MTBF: horas operativas observadas / eventos de parada no planificada.
- MTTR: minutos detenidos no planificados / esos mismos eventos.
- Confiabilidad: `exp(-8 / MTBF)`, estimación para ocho horas bajo una hipótesis
  de tasa constante; no representa una garantía. Sin fallas observadas, MTBF,
  MTTR y confiabilidad se muestran sin dato.

Se recortan los eventos a los límites de fechas, días, turnos y programa; un
evento que cruza un límite reparte sus segundos y se cuenta una vez en el KPI
global. El detalle cuenta los eventos que tocan cada turno. Las uniones de
intervalos evitan duplicar segundos superpuestos en los KPI; el Pareto conserva
la suma de duraciones de los eventos, por lo que puede diferir si hay superposición.
Un turno sin producción o sin TPT muestra un guion en los campos ausentes.

Las horas TPT se interpretan literalmente, tal como se importan, sin convertir
zona horaria. Los horarios deben corresponder al reloj de la máquina.

Este informe calcula disponibilidad observada, no la disponibilidad teórica
del dashboard de referencia: la referencia supone tiempo programado cubierto,
mientras que aquí los vacíos de TPT se muestran como falta de cobertura.
