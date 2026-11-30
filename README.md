# README

This README would normally document whatever steps are necessary to get the
application up and running.

Things you may want to cover:

* Ruby version

* System dependencies

* Configuration

* Database creation

* Database initialization

* How to run the test suite

* Services (job queues, cache servers, search engines, etc.)

* Deployment instructions

* ...

## Autenticación con Google Workspace

El dashboard usa Google OAuth y permite únicamente cuentas cuyo claim de dominio
Workspace (`hd`) sea `msindustrial.cl`. Las sesiones expiran después de 12 horas
y no se guardan tokens de acceso de Google.

Configura un cliente OAuth 2.0 de tipo **Web application** en Google Cloud y
registra estas URI de redirección autorizadas:

- Desarrollo: `http://localhost:3000/auth/google_oauth2/callback`
- Producción: `https://impromaq-dashboard-e00010b0db83.herokuapp.com/auth/google_oauth2/callback`

Variables requeridas:

```text
GOOGLE_CLIENT_ID=...
GOOGLE_CLIENT_SECRET=...
GOOGLE_WORKSPACE_DOMAIN=msindustrial.cl
```

En Heroku se pueden cargar con:

```sh
heroku config:set GOOGLE_CLIENT_ID="..." GOOGLE_CLIENT_SECRET="..." GOOGLE_WORKSPACE_DOMAIN="msindustrial.cl" --app impromaq-dashboard
```

No publiques ni guardes `GOOGLE_CLIENT_SECRET` en el repositorio.

## Reporte de contingencia PTM

El proceso `task_notifications` envía un aviso por cada contingencia nueva y el
resumen de la semana anterior los lunes desde las 08:00 en America/Santiago.
Configura `PTM_CONTINGENCY_REPORT_RECIPIENTS` con los destinatarios de ambos
correos, separados por comas. En la puesta en marcha, la fecha del primer
lunes se puede fijar con `PTM_CONTINGENCY_WEEKLY_START_ON` en formato AAAA-MM-DD.

## Registro de actividades APR

El cierre diario envía el resumen al APR que lo cierra. Para agregar destinatarios
por planta, configura `APR_ACTIVITY_REPORT_RECIPIENTS_PTM`,
`APR_ACTIVITY_REPORT_RECIPIENTS_LCA`, `APR_ACTIVITY_REPORT_RECIPIENTS_VTS` o
`APR_ACTIVITY_REPORT_RECIPIENTS_CALBUCO` con correos separados por comas.
El correo del APR se utiliza para las respuestas.

El proceso `task_notifications` envía el resumen semanal los lunes, desde las
08:00 en America/Santiago. Incluye las actividades de la semana anterior del
registro diario, aunque el APR todavía tenga el día abierto, y del Histórico.
Configura `APR_WEEKLY_REPORT_RECIPIENTS` con los correos separados por comas.

**Histórico** conserva las actividades y los comentarios de Seguridad PTM
en una vista de consulta. Los administradores del Dashboard tienen acceso y se
pueden autorizar cuentas corporativas adicionales con
`APR_ACTIVITY_HISTORY_READERS`. Para validar el archivo, ejecuta
`APR_HISTORY_FILE=/ruta/al/archivo.xlsx bin/rails apr:import_history`.
Agrega `APR_HISTORY_APPLY=1` para guardar las filas validadas.

## Inspecciones en Works

Los trabajos nuevos usan la fecha actual de Chile, editable, y ofrecen Puerto Montt,
La Calera, Ventanas u Otro como planta. Al editar se conserva cualquier planta histórica.
Los correos nuevos incluyen un enlace firmado de solo lectura para consultar ese
reporte sin sesión. Quien recibe el enlace puede abrirlo y reenviarlo; no habilita
edición ni acceso al resto del sistema. Los enlaces dejan de servir si se elimina
el reporte. Los correos anteriores conservan sus enlaces originales y deben reenviarse
desde la aplicación para incluir el nuevo enlace compartido.

Ejecuta `bin/rails db:migrate` antes de iniciar la aplicación con esta versión.
Un trabajo admite una sola inspección, elegida en un desplegable, o un informe libre, sin inspección.
Las siete plantillas y sus preguntas están en `config/work_inspections.json`;
las preguntas se guardan junto con las respuestas para conservar su texto.
Cambiar de inspección la oculta del informe sin eliminar sus respuestas ni fotos;
al volver a elegirla se recuperan. El servidor rechaza más de una inspección activa por trabajo.

El listado `/works` permite filtrar por inspección, estado, planta, área y equipo.
El cumplimiento excluye pendientes y respuestas «No aplica»; se identifica como
provisional mientras queden preguntas sin responder. El informe y el correo
incluyen las respuestas y las fotos de cada ítem seleccionado.

Las fotos nuevas se optimizan en el navegador antes del envío: lado mayor de
1600 píxeles como máximo y JPEG al 72%, conservando el original si ya pesa menos.
La carga espera a que termine la optimización. Las fotos existentes se conservan.

## Tareas y avisos

Admin permite asignar tareas por correo, con clase, planta y checklist con fechas.
Solo José y Fernando pueden editar las tareas y marcar sus pasos; los responsables pueden consultarlos y comentar; cada paso pesa igual en el porcentaje.
Completar todos los pasos cierra la tarea automáticamente. Desmarcar un paso o agregar uno pendiente vuelve a dejarla En curso.

Los correos pendientes se guardan en `task_notifications`, dentro de la transacción
que guarda la tarea. El proceso `task_notifications` del Procfile los revisa cada
minuto y reintenta fallos de entrega. Debe mantenerse con una instancia activa en
Heroku. También se puede ejecutar `bin/rails tasks:notify` manualmente.
Los recordatorios se generan desde las 08:00 de America/Santiago, para tareas abiertas
que vencen ese día, una vez por tarea, fecha y destinatario. Cambiar el responsable
genera un aviso nuevo y cancela los avisos pendientes del responsable anterior.
Como SMTP no ofrece una transacción conjunta con la base de datos, una interrupción
justo después de enviar y antes de registrar el envío podría producir un duplicado.
Las tareas anteriores conservan clase Otro y planta N/A hasta que se editen.
