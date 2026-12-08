# Especificación complementaria P120–P135

Estas decisiones se incorporan como línea base de desarrollo. La contratación, la configuración de cuentas reales y las aprobaciones jurídicas se verifican por separado.

| Decisión | Requisitos e historias relacionados | Estado y criterio pendiente |
| --- | --- | --- |
| P120 · Brevo REST | HU-RF-004, HU-RF-005, HU-RF-006 | Adaptador HTTPS v3 en ES/EN e invitaciones auditadas de Técnico a Pastoral y de Pastoral a Operador. Incluye reenvío y recuperación. Prueba integral con Mailpit y contrato REST simulado. Falta entrega real desde remitente y dominio verificados. |
| P121 · Vigencia de enlaces | HU-RF-004 | Invitaciones de 48 h y recuperación de 30 min. Hash en PostgreSQL, consumo atómico, invalidez de enlaces anteriores del mismo propósito, respuesta de recuperación uniforme y revocación de sesiones. |
| P122 · Turnstile Managed | RNF-001, HU-RF-013, HU-RF-023, HU-RF-048 | Widget en autorregistro y validación Siteverify de éxito, hostname y acción. El recorrido con PostgreSQL usa CAPTCHA simulado en pruebas. Pendientes la autoinscripción, la consulta propia y la verificación del dominio definitivo. |
| P123 · Colombia | HU-RF-057, RNF-003 | CO, COP, America/Bogota y español como referencias. Zona y moneda por instancia configurables desde el menú técnico. Mayoría de edad configurable, con valor inicial de 18. |
| P124 · Evidencia presencial | HU-RF-012, HU-RF-060 | Alta y corrección de una solicitud sin adjuntos. Pastoral u Operador revisa la evidencia y registra su constancia y la escucha. El rechazo exige motivo y conserva la solicitud pendiente. Producción requiere aprobación jurídica. |
| P125 · Retención | HU-RF-062, RNF-005 | Vista previa a los 30 días calendario desde la creación de la solicitud pendiente o el último rechazo. Advierte referencias financieras. La purga queda deshabilitada. |
| P126 · Fecha conocida, hora desconocida | HU-RF-042, HU-RF-047, RN-FH-01–04 y RN-FH-10 | Esquema con fecha, precisión y zona. La vista de caja registra el importe por conciliar sin aplicarlo al compromiso. La migración rechaza fechas futuras y conserva la recepción exacta existente. |
| P127 · Revisión excepcional | HU-RF-038, HU-RF-039, HU-RF-046, RN-FH-05–09 | Esquema para evidencia pastoral y versión de precio sin modificar el movimiento. Faltan clasificación automática, reconstrucción de compromisos e interfaz de revisión. |
| P128 · Hostinger KVM 2 | HU-RF-058 | Topología de referencia para Ubuntu 24.04 en EE. UU. Falta confirmar ciudad, IP y capacidad al aprovisionar. |
| P129 · Cloudflare y HTTPS | HU-RF-058, RNF-001 | Plantilla Nginx para HTTPS, redirección y TLS 1.2/1.3. Configurar Cloudflare Full (strict), emitir el certificado y comprobar renovación en el dominio definitivo. |
| P130 · k6 y Playwright | RNF-002, RNF-004, RNF-006 | Pruebas de navegador, escenario k6 del portal y flujo GitHub Actions. Faltan los recorridos de carga completos y las mediciones representativas en QA. |
| P131 · Backblaze B2, age y rclone | HU-RF-059, RNF-005 | Respaldo cifrado con manifiesto SHA-256 y verificación del objeto transferido. Probado con remoto local de rclone. Falta el bucket privado real, su configuración regional y Object Lock. |
| P132 · Custodia | HU-RF-059 | El respaldo usa la clave pública. La identidad privada se utiliza solo en el entorno de recuperación autorizado. |
| P133 · Diario y martes | HU-RF-059 | Timers a las 02:00 y 03:00 del martes, hora de Colombia. Se verifica la nueva copia antes de rotar por cantidad con credencial separada. |
| P134 · Restauración mensual | HU-RF-059, RNF-005 | Restauración técnica comprobada en PostgreSQL sin red. La recurrencia mensual, las verificaciones funcionales y la reaplicación de restricciones corresponden a operación y QA. |
| P135 · Consulta financiera cerrada | HU-RF-048, HU-RF-049, RNF-001 | La configuración está cerrada por defecto y exige CAPTCHA y aprobación explícita. La consulta pública de menores permanece deshabilitada. Los endpoints de consulta propia siguen pendientes. |

## Abonos históricos

| Regla | Criterio |
| --- | --- |
| RN-FH-01 | La fecha real de recepción es obligatoria. |
| RN-FH-02 | Se admite precisión de día para registros históricos. |
| RN-FH-03 | Los instantes desconocidos se guardan vacíos. Fecha de registro, medianoche y mediodía no los sustituyen. |
| RN-FH-04 | Aplicar el abono cuando todos los precios y órdenes posibles produzcan el mismo resultado. |
| RN-FH-05 | Mantener pendiente si los cambios de precio, abonos, devoluciones o traslados intradía pueden variar el resultado. |
| RN-FH-06 | Solo Pastoral resuelve un abono ambiguo. Operador puede registrarlo y aportar información. |
| RN-FH-07 | Guardar motivo y evidencia textual. Si la evidencia permite determinar la versión de precio, registrarla con la justificación. |
| RN-FH-08 | Reconstruir historial y compromiso tras la resolución. |
| RN-FH-09 | La incertidumbre no confirma un cupo nuevo ni cancela o desplaza cupos confirmados. |
| RN-FH-10 | Rechazar fechas y horas de recepción futuras. |

La migración `008-fecha-recepcion.sql` prepara la persistencia, la evidencia y las vistas contables. Mientras falte el motor de reconstrucción, todos los abonos de fecha sola quedan visibles en caja y pendientes de aplicación al compromiso. El escenario con precio estable durante todo el día todavía requiere ejecución automática por el motor.

## Producción

El responsable de privacidad aprueba el procedimiento de representación y escucha del menor, la retención y la transferencia internacional. El contador y el responsable jurídico determinan el plazo financiero aplicable. La vista de retención es de lectura y requiere una política aprobada antes de desarrollar la ejecución sobre datos reales. La recuperación debe reaplicar las restricciones y supresiones posteriores a cada copia antes de volver a ofrecer acceso.

Las suites de desarrollo usan datos ficticios, Mailpit, respuestas simuladas de los proveedores y almacenamiento local. Los requisitos de rendimiento y continuidad solo se aceptan con las mediciones de QA o del entorno objetivo. [Guía de operación](operacion.md)
