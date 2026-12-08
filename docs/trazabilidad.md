# Revisión por requisito e historia

Las [decisiones complementarias P120–P135](especificacion-complementaria.md) amplían las condiciones de aceptación.

Contrasté las 73 filas del inventario con las historias, las reglas de negocio, la matriz de permisos y la trazabilidad del ZIP de diseño. Cada fila distingue el estado del código del alcance descrito en los documentos. Las 65 operaciones funcionales aparecen en la matriz. Los ocho requisitos no funcionales siguen su propia evidencia.

Los actores se muestran en orden Pastoral, Operador, Técnico, Integrante y Público. S significa permitido, N denegado, C condicionado y P pendiente. La columna de alcance identifica la evidencia actual o el criterio específico que falta implementar y probar. Las decisiones de reconciliación P91–P119 siguen siendo aplicables a los permisos automáticos, cancelaciones y retención.

## Dependencias para completar y liberar el sistema

- Verificar dominio y remitente de Brevo y comprobar entrega real en QA con URL HTTPS.
- Configurar credenciales y hosts de Turnstile fuera del repositorio. Autorregistro usa Turnstile. Queda integrarlo en autoinscripción y consulta propia. La evaluación de privacidad y seguridad es un requisito para habilitar la consulta pública de integrantes.
- Confirmar con el responsable jurídico el procedimiento de autorización de menores y la política de retiro y retención. El catálogo deja esa validación abierta.
- Implementar la reconstrucción financiera para fecha sola con las reglas RN-FH de P126–P127.
- Contar con el VPS, destino de copias cifradas, clave de recuperación y perfil de red o carga para probar HTTPS, restauración, RPO/RTO y rendimiento.

El cálculo de cupos y precios es automático cuando una operación autorizada lo dispara. Los enlaces de Operador que aparecen en los casos RF-024, RF-027, RF-035, RF-038 y RF-039 no conceden permiso para ajustar directamente el resultado. La migración `005-integridad-inscripciones.sql` corrige las dos brechas encontradas en el esquema inicial, código ↔ evento y participante ↔ inscripción ↔ recaudo. La suite prueba el rechazo de vínculos inválidos.

## Orden de implementación

1. Aplicar ES/EN a toda pantalla y conservar moneda y zona de la instancia. Establecer sesiones administrativas, publicación y auditoría.
2. Completar invitaciones, gestión de usuarios, configuración institucional/técnica y políticas de privacidad.
3. Implementar integrantes, consentimiento y códigos; después eventos, inscripciones y reservas bajo transacciones.
4. Implementar recaudos, precios versionados, movimientos, importaciones, reportes y consulta propia.
5. Validar seguridad, privacidad, carga, accesibilidad, HTTPS y respaldos en el destino de operación.

## Alcance y evidencia por módulo

### Portal público

[Casos de uso](diagramas/casos_00.svg)

| Requisito e historia | Operación | Reglas | Matriz | Estado | Evidencia o criterio pendiente |
| --- | --- | --- | --- | --- | --- |
| RF-001 · HU-RF-001 | Consultar portal institucional | RN-001 | S/S/S/S/S | Verificado | Portal y API con identidad, contacto, horarios y publicaciones vigentes; campos públicos verificados en PostgreSQL y HTTP. |
| RF-002 · HU-RF-002 | Publicar contenido | RN-002 | S/N/N/N/N | Verificado | Pastoral puede publicar y retirar; Operador y Técnico reciben 403; cambio auditado y visible en el portal. |

### Usuarios y autenticación

Visión y alcance asigna el alta del primer Técnico al comando de despliegue, la creación de Pastoral al Técnico y la creación de Operadores a Pastoral. La persona invitada establece su contraseña desde el correo de activación.

[Casos de uso](diagramas/casos_01.svg)

| Requisito e historia | Operación | Reglas | Matriz | Estado | Evidencia o criterio pendiente |
| --- | --- | --- | --- | --- | --- |
| RF-003 · HU-RF-003 | Iniciar y cerrar sesión | RN-003 | S/S/S/N/N | Verificado | Acceso para cuentas activas, cookie HttpOnly, revocación al salir y al suspender. Consola de aprovisionamiento para el primer Técnico. |
| RF-004 · HU-RF-004 | Activar y recuperar cuenta | RN-004 | S/S/S/N/N | Parcial | Invitación, reenvío, restablecimiento y cambio autenticado verificados. Entrega comprobada con Mailpit. Falta verificación real con Brevo. |
| RF-005 · HU-RF-005 | Gestionar usuarios | RN-005 | S/N/N/N/N | Verificado | Pastoral crea y reenvía invitaciones de Operador, con búsqueda, edición, suspensión, reactivación, desactivación y exportación CSV. La asignación de rol se fija al dar de alta la cuenta. El último Pastoral activo requiere la operación técnica. |
| RF-006 · HU-RF-006 | Dar de alta y recuperar acceso pastoral | RN-006 | N/N/S/N/N | Verificado localmente | El Técnico crea Pastoral desde la interfaz con persona nueva o existente, invitación y auditoría. Incluye reenvío, recuperación con enlace de un uso, revocación de credenciales y desactivación justificada. Pruebas desde una instalación limpia con Mailpit. |

### Integrantes

[Casos de uso](diagramas/casos_02.svg)

| Requisito e historia | Operación | Reglas | Matriz | Estado | Evidencia o criterio pendiente |
| --- | --- | --- | --- | --- | --- |
| RF-007 · HU-RF-007 | Registrar integrante manualmente | RN-007 | S/S/N/N/N | Verificado | Alta manual de adultos con política vigente y documento textual único. Los menores usan la solicitud de autorización y la validación presencial. |
| RF-008 · HU-RF-008 | Editar y consultar integrantes | RN-008 | S/S/N/N/N | Verificado | Consulta y edición administrativa de datos, texto de documento, contacto e ingreso opcionales. El registro se establece automáticamente. |
| RF-009 · HU-RF-009 | Buscar y filtrar integrantes | RN-009 | S/S/N/N/N | Verificado | Filtros combinados por nombre/documento, edad derivada, mes, género, estado y ministerio. |
| RF-010 · HU-RF-010 | Cambiar estado y archivar | RN-010 | S/C/N/N/N | Verificado | Baja lógica y revocación de sesión. Reactivación solo Pastoral. El alta de menores pendientes exige la validación específica. |
| RF-011 · HU-RF-011 | Exportar integrantes | RN-011 | S/N/N/N/N | Verificado | XLSX de integrantes con filtros y columnas seleccionables. Pastoral exclusivo. Omite solicitudes pendientes, registros restringidos y datos de representantes. Exporta documentos como texto. |
| RF-012 · HU-RF-012 | Registrar consentimiento | RN-012 | S/S/N/N/N | Parcial | Consentimiento de adultos y solicitud de menores vinculados a versión, fecha y medio. El tramo presencial registra al responsable. La ejecución de la retención requiere aprobación jurídica. |
| RF-013 · HU-RF-013 | Autorregistrarse | RN-013 | N/N/N/N/C | Verificado localmente | Autorregistro con política y validación de código atómicas. CAPTCHA simulado en la prueba integral; adultos activos, menores pendientes y prueba concurrente por el último uso. Falta verificar Turnstile en el dominio real. |
| RF-014 · HU-RF-014 | Seleccionar ministerios | RN-014 | S/S/N/C/C | Verificado | Selección múltiple de ministerios activos en autorregistro y mantenimiento por el personal autorizado. Los ministerios no conceden permisos. |
| RF-060 · HU-RF-060 | Validar autorización de menor | RN-012, RN-013 | S/S/N/N/N | Parcial | Corrección, rechazo justificado y activación presencial probados con datos ficticios. Habilitación en producción sujeta a aprobación jurídica. |
| RF-062 · HU-RF-062 | Gestionar retiro de consentimiento | RN-012 | S/N/N/N/N | Parcial | Pastoral registra el retiro, restringe el acceso al integrante y revoca sus sesiones. La eliminación o anonimización según plazos requiere aprobación jurídica. |

### Códigos

[Casos de uso](diagramas/casos_03.svg)

| Requisito e historia | Operación | Reglas | Matriz | Estado | Evidencia o criterio pendiente |
| --- | --- | --- | --- | --- | --- |
| RF-015 · HU-RF-015 | Generar códigos de autorregistro | RN-015 | S/N/N/N/N | Verificado | Pastoral emite códigos reutilizables, ventanas independientes y límite de uso opcional. Se consume un uso al confirmar el autorregistro correctamente. |
| RF-016 · HU-RF-016 | Generar códigos de evento | RN-016 | S/N/N/N/N | Parcial | Pastoral puede emitir varios códigos vinculados a eventos existentes. La autoinscripción de eventos sigue pendiente. |
| RF-017 · HU-RF-017 | Compartir y desactivar códigos | RN-017 | S/N/N/N/N | Parcial | Revocación auditada y código original solo al crearlo. Enlace y QR de autorregistro. Quedan el enlace y el QR de autoinscripción de eventos. |

### Eventos

[Casos de uso](diagramas/casos_04.svg)

| Requisito e historia | Operación | Reglas | Matriz | Estado | Evidencia o criterio pendiente |
| --- | --- | --- | --- | --- | --- |
| RF-018 · HU-RF-018 | Crear y editar eventos | RN-018 | S/N/N/N/N | Pendiente | CRUD de eventos gratuitos y de pago, vínculo 0..1 a recaudo único y guardas de conversión con inscripciones previas. |
| RF-019 · HU-RF-019 | Configurar inscripciones | RN-019 | S/N/N/N/N | Pendiente | Periodo de inscripción independiente, selección individual y restricciones de edad, género y estado aplicadas en servidor. |
| RF-020 · HU-RF-020 | Configurar capacidad | RN-020 | S/N/N/N/N | Pendiente | Capacidad opcional y rechazo de reducción bajo la ocupación; probar concurrencia entre reducción y nueva inscripción. |
| RF-021 · HU-RF-021 | Configurar reserva | RN-021 | S/N/N/N/N | Pendiente | Políticas versionadas e inmediata para gratuitos; mínimo efectivo acotado al compromiso y cambio solo prospectivo. |
| RF-022 · HU-RF-022 | Inscribir manualmente | RN-022 | S/N/N/N/N | Pendiente | Alta manual pastoral con motivo fuera de plazo y las mismas restricciones de elegibilidad y capacidad. |
| RF-023 · HU-RF-023 | Autoinscribirse | RN-023 | N/N/N/C/N | Pendiente | Autoinscripción con tipo y documento, código, CAPTCHA y elegibilidad; confirmación de condiciones, sin correo. |
| RF-024 · HU-RF-024 | Asignar cupo | RN-024 | S/N/N/N/N | Pendiente | Asignación automática en orden real de confirmación bajo bloqueo del evento; un pago mínimo puede dejar inscrito sin cupo. |
| RF-025 · HU-RF-025 | Vencer reserva | RN-025 | S/N/N/N/N | Pendiente | Trabajo periódico de liberación, sin desplazar inscritos ni recuperar automáticamente cupo tras abono tardío. |
| RF-026 · HU-RF-026 | Cancelar o reinscribir | RN-026 | S/N/N/C/N | Pendiente | Cancelación pastoral y reinscripción al precio vigente; tratar abonos anteriores manualmente. |
| RF-027 · HU-RF-027 | Reevaluar cupo | RN-027 | S/N/N/N/N | Pendiente | Reevaluación automática ante reversión que deja de cubrir mínimo; conservar el historial y liberar cupo. |
| RF-063 · HU-RF-063 | Finalizar evento | RN-018 | S/N/N/N/N | Pendiente | Finalizar manualmente un evento e impedir inscripciones posteriores, manteniendo independiente el recaudo. |
| RF-064 · HU-RF-064 | Cancelar evento | RN-018, RN-026 | S/N/N/N/N | Pendiente | Cancelar evento en una transacción que invalide códigos, cancele inscripciones/compromisos, libere cupos y preserve importes e historial. |
| RF-065 · HU-RF-065 | Ampliar reserva individual | RN-021, RN-025 | S/N/N/N/N | Pendiente | Ampliar la reserva individual antes del vencimiento con motivo y auditoría; no desplazar otra reserva. |

### Recaudos

[Casos de uso](diagramas/casos_05.svg)

| Requisito e historia | Operación | Reglas | Matriz | Estado | Evidencia o criterio pendiente |
| --- | --- | --- | --- | --- | --- |
| RF-028 · HU-RF-028 | Crear recaudo | RN-028 | S/N/N/N/N | Pendiente | Crear y editar recaudos con categoría, imagen, responsable, fechas, meta y visibilidad; publicación ya existe para recaudos cargados. |
| RF-029 · HU-RF-029 | Configurar modalidad | RN-029 | S/N/N/N/N | Pendiente | Validar los cuatro modelos y ausencia de deuda voluntaria; impedir descuentos individuales. |
| RF-030 · HU-RF-030 | Seleccionar destinatarios | RN-030 | S/N/N/N/N | Pendiente | Resolver filtros estáticos y selección explícita; pertenecer a destinatarios no crea obligaciones. |
| RF-031 · HU-RF-031 | Gestionar participantes | RN-031 | S/N/N/N/N | Pendiente | Alta de participantes y cancelación de compromisos sin borrar historial ni devolver dinero automáticamente. |
| RF-032 · HU-RF-032 | Gestionar ciclo de vida | RN-032 | S/N/N/N/N | Pendiente | Ciclo de vida, reapertura motivada y ajustes históricos permitidos con cierre; impedir abonos ordinarios. |
| RF-033 · HU-RF-033 | Cambiar precio único | RN-033 | S/N/N/N/N | Pendiente | Recalcular compromisos al cambiar precio fijo, incluso pagados, con motivo y preservación de los abonos. |
| RF-034 · HU-RF-034 | Configurar etapas | RN-034 | S/N/N/N/N | Pendiente | Etapas no solapadas con vigencia histórica y cambios justificados sin retroactividad; no eliminar una etapa que estuvo vigente. |
| RF-035 · HU-RF-035 | Asegurar precio escalonado | RN-035 | S/N/N/N/N | Pendiente | Asegurar precio al cubrirlo completamente con abonos válidos; conservar la adquisición frente a cambios posteriores. |
| RF-036 · HU-RF-036 | Aplicar reducción de precio | RN-036 | S/N/N/N/N | Pendiente | Al bajar precio, reconocer cobertura y excedente de forma automática y auditable. |
| RF-037 · HU-RF-037 | Gestionar intervalos y fin de etapas | RN-037 | S/N/N/N/N | Pendiente | Sin etapa vigente impedir altas y conservar el último precio para participantes existentes mientras el recaudo esté activo. |
| RF-038 · HU-RF-038 | Reconocer pago tardío | RN-038 | S/N/N/N/N | Pendiente | Reconstrucción temporal por recepción efectiva y orden estable de empates; no usar prioridad histórica para desplazar cupos. |
| RF-039 · HU-RF-039 | Reevaluar precio adquirido | RN-039 | S/N/N/N/N | Pendiente | Reevaluar adquisición tras devolución, anulación, corrección o traslado; conservar precio cuando queda cubierto. |
| RF-040 · HU-RF-040 | Gestionar diezmos | RN-040 | S/N/N/N/N | Pendiente | Configurar el recaudo permanente de diezmos y reporte mensual por recepción. |

### Abonos

[Casos de uso](diagramas/casos_06.svg)

| Requisito e historia | Operación | Reglas | Matriz | Estado | Evidencia o criterio pendiente |
| --- | --- | --- | --- | --- | --- |
| RF-041 · HU-RF-041 | Registrar abono | RN-041 | S/S/N/N/N | Pendiente | Registrar una asignación por movimiento, con pagador, beneficiario y registrador separados; donación general admitida. |
| RF-042 · HU-RF-042 | Capturar datos del movimiento | RN-042 | S/S/N/N/N | Pendiente | Validar monto decimal, moneda única, instantes, medio, referencia, notas, estado, origen, lote e ID; sin adjuntos. |
| RF-043 · HU-RF-043 | Corregir y anular | RN-043 | S/S/N/N/N | Pendiente | Corrección mediante anulación y reemplazo únicos en la misma transacción; original inmutable y motivo obligatorio. |
| RF-044 · HU-RF-044 | Devolver y trasladar | RN-044 | S/S/N/N/N | Pendiente | Devolución o traslado total/parcial con límite reversible y correlación; par atómico y fechas coherentes. |
| RF-045 · HU-RF-045 | Gestionar excedente | RN-045 | S/P/N/N/N | Pendiente | Excedente sin billetera ni devolución automática; distinguir conservar, devolver y trasladar manualmente. |
| RF-046 · HU-RF-046 | Registrar sin cupo | RN-046 | S/S/N/N/N | Pendiente | Excepción por dinero recibido sin cupo; mostrar advertencia, requerir motivo y evitar cupos ficticios. |
| RF-047 · HU-RF-047 | Registrar fechas históricas | RN-047 | S/S/N/N/N | Parcial | El esquema admite fecha sola sin instante inventado, rechaza fechas futuras y separa caja de compromiso. Faltan captura general de abonos y reconstrucción. |

### Portal de integrantes

[Casos de uso](diagramas/casos_07.svg)

| Requisito e historia | Operación | Reglas | Matriz | Estado | Evidencia o criterio pendiente |
| --- | --- | --- | --- | --- | --- |
| RF-048 · HU-RF-048 | Consultar abonos propios | RN-048 | S/S/N/C/N | Pendiente | Portal propio con CAPTCHA y sesión de diez minutos de inactividad; evitar datos ajenos y exigir evaluación antes de producción. |
| RF-049 · HU-RF-049 | Consultar aportes propios | RN-049 | S/S/N/C/N | Pendiente | Distinguir aportes entregados de beneficios recibidos y ocultar saldos de otras personas. |

### Importaciones

[Casos de uso](diagramas/casos_08.svg)

| Requisito e historia | Operación | Reglas | Matriz | Estado | Evidencia o criterio pendiente |
| --- | --- | --- | --- | --- | --- |
| RF-050 · HU-RF-050 | Importar integrantes | RN-050 | S/S/N/N/N | Pendiente | Plantilla Excel, vista previa, errores, confirmación e inserción atómica sin editar filas existentes. |
| RF-051 · HU-RF-051 | Importar abonos | RN-051 | S/S/N/N/N | Pendiente | Importación atómica con hash de archivo, orden confirmado, errores y advertencias revisables, excepciones justificadas y sin reversión de lote. |

### Reportes

[Casos de uso](diagramas/casos_09.svg)

| Requisito e historia | Operación | Reglas | Matriz | Estado | Evidencia o criterio pendiente |
| --- | --- | --- | --- | --- | --- |
| RF-052 · HU-RF-052 | Consultar dashboard | RN-052 | S/S/N/N/N | Pendiente | Dashboard financiero y de cupos con agregaciones comprobadas frente al libro de movimientos. |
| RF-053 · HU-RF-053 | Consultar reportes | RN-053 | S/S/N/N/N | Pendiente | Filtros para reportes financieros, integrantes y eventos; separar flujo de caja de asignaciones y conservar zona de instancia. |
| RF-054 · HU-RF-054 | Exportar reportes financieros | RN-054 | S/N/N/N/N | Pendiente | Excel financiero solo pastoral; probar que Operador puede consultar y recibe 403 al exportar. |

### Auditoría

[Casos de uso](diagramas/casos_10.svg)

| Requisito e historia | Operación | Reglas | Matriz | Estado | Evidencia o criterio pendiente |
| --- | --- | --- | --- | --- | --- |
| RF-055 · HU-RF-055 | Consultar auditoría | RN-055 | S/N/N/N/N | Parcial | Consulta pastoral, paginación e historial inmutable comprobados para acceso y publicación. Falta emitir auditoría para las operaciones futuras. |

### Configuración

[Casos de uso](diagramas/casos_11.svg)

| Requisito e historia | Operación | Reglas | Matriz | Estado | Evidencia o criterio pendiente |
| --- | --- | --- | --- | --- | --- |
| RF-056 · HU-RF-056 | Configurar institución | RN-056 | S/N/N/N/N | Verificado | Pastoral administra sede, contacto, horarios, logotipo, colores, ministerios, categorías, medios de pago y versiones de privacidad. Los cambios de marca se reflejan en el portal. |
| RF-061 · HU-RF-061 | Versionar política de privacidad | RN-056, RN-012 | S/N/N/N/N | Verificado | Pastoral publica versiones inmutables y consulta el historial; el portal expone la vigente. Las versiones anteriores permanecen referenciables. |

### Operación técnica transversal

[Casos de uso](diagramas/casos_12.svg)

| Requisito e historia | Operación | Reglas | Matriz | Estado | Evidencia o criterio pendiente |
| --- | --- | --- | --- | --- | --- |
| RF-057 · HU-RF-057 | Configurar instancia | RN-057 | N/N/S/N/N | Verificado localmente | Menú ES/EN y API técnica para país, moneda, zona horaria, formato y tipos de documento. Protecciones frente a cambios que afectarían datos financieros históricos. |
| RF-058 · HU-RF-058 | Operar infraestructura | RN-058 | N/N/S/N/N | Parcial | Estado de servicio y de configuración en el menú. Compose, Nginx, Vue PWA, FastAPI y PostgreSQL comprobados localmente. Falta verificar el VPS y su HTTPS efectivo. |
| RF-059 · HU-RF-059 | Respaldar y restaurar | RN-059 | N/N/S/N/N | Parcial | Historial de respaldos y registro de ensayos técnicos, automatización de copia cifrada y verificación aislada. Pendientes destino B2 real y mediciones de RPO/RTO mensuales. |

### Transversal

[Casos de uso](diagramas/casos_13.svg)

| Requisito e historia | Operación | Reglas | Matriz | Estado | Evidencia o criterio pendiente |
| --- | --- | --- | --- | --- | --- |
| RNF-001 · HU-RNF-001 | Seguridad y privacidad | SEG-01 | Transversal | Parcial | Permisos, cookies, CSRF y contratos de Siteverify probados. Autorregistro integrado con CAPTCHA. Quedan autoinscripción, sesión de consulta propia, HTTPS y comprobación en el dominio final. |
| RNF-002 · HU-RNF-002 | Concurrencia | Ver pendientes | Transversal | Pendiente | Probar carreras reales con PostgreSQL sobre códigos, cupos, duplicados y bloqueos por recursos en orden uniforme. |
| RNF-003 · HU-RNF-003 | Internacionalización | Ver pendientes | Transversal | Verificado en los módulos disponibles | Interfaz ES/EN, fecha y moneda por instancia, contenido institucional original y PWA localizada. La misma base es obligatoria para pantallas futuras. |
| RNF-004 · HU-RNF-004 | Usabilidad | Ver pendientes | Transversal | Parcial | Portal responsive, básico accesible y PWA; falta validar accesibilidad integral con usuarios del público objetivo. |
| RNF-005 · HU-RNF-005 | Continuidad | Ver pendientes | Transversal | Pendiente | Verificar calendario, cifrado, expiración, restauración mensual, RPO/RTO y disponibilidad en el VPS. |
| RNF-006 · HU-RNF-006 | Rendimiento | Ver pendientes | Transversal | Pendiente | Ejecutar pruebas con 800 integrantes, 100 públicos y 5 administrativos, p95 ≤2 s y carga inicial ≤3 s bajo perfil de red acordado. |
| RNF-007 · HU-RNF-007 | Integridad | Ver pendientes | Transversal | Parcial | Migraciones y auditoría existentes, cambios de publicación transaccionales; faltan los servicios financieros y sus pruebas de conservación de historial. |
| RNF-008 · HU-RNF-008 | Mantenibilidad | Ver pendientes | Transversal | Verificado en la arquitectura | Monolito modular, Compose, Vue, PostgreSQL, red privada y aislamiento por instalación. La evaluación de mantenibilidad continúa en cada módulo. |

## Pendientes consignados en el catálogo

- **SEG-01**. Evaluación efectiva de seguridad y privacidad antes de producción; CAPTCHA no autentica titular; sin bloqueo por intentos fallidos y nombre completo visible.
- **PRI-01**. Validación jurídica del procedimiento y evidencia de autorización de menores y retención de datos.
- **FIN-01**. Definir precisión temporal y tratamiento de hora histórica desconocida; no inventar hora de recepción.
- **FIN-02**. Pruebas de integridad de ajustes y permisos; reglas aprobadas.
- **EVE-01**. Pruebas de vencimiento, concurrencia y cambios de política.
- **TEC-01**. Medir p95 ≤2 s, carga inicial ≤3 s bajo condiciones de red por definir, 100 públicos + 5 administrativos, disponibilidad mensual objetivo 99,5 % sin SLA; probar restauración.
- **INT-01**. Probar unicidad global por instancia y validación de tipo; exportación solo pastoral.
- **EVE-02**. Probar cancelación, cierre independiente e importación atómica.
