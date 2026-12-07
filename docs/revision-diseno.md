# Revisión de diseño y alcance inicial

La [matriz de seguimiento](trazabilidad.md) actualiza el alcance inicial documentado aquí con los módulos y pruebas posteriores. Las relaciones de integridad identificadas se refuerzan mediante la migración `005-integridad-inscripciones.sql`.

## Documentos contrastados

- `Catalogo_requerimientos_y_plantilla_HU_v1_1.xlsx` y `Historias_usuario_por_modulo_v1.xlsx`. Los 65 RF y 8 RNF se corresponden con 73 identificadores HU únicos. El mockup indexa esos 73 identificadores.
- `Catalogo_reglas_negocio_v1_1.docx` y `Matriz_modulos_permisos_v1_1.xlsx`. El catálogo contiene 63 reglas y la matriz 65 operaciones. La consulta institucional admite los cinco actores. Solo pastoral puede publicar.
- `Diseno_sistema_iglesia_v1.zip`. Los 14 diagramas de casos de uso incluyen los 73 identificadores del inventario. Graphviz procesó los 20 diagramas de flujo, los 14 de casos y las 5 vistas del modelo entidad–relación. Los SVG son XML válido. El diagrama entidad–relación general contiene las 31 tablas del SQL.
- El JavaScript de `mockups.html` superó la comprobación de sintaxis. En Chromium se verificó la navegación del prototipo al portal público y a la pantalla de autorregistro. Se revisaron la bienvenida, los horarios, los eventos y las campañas como referencia de la primera pantalla.
- `esquema.sql` se ejecutó en PostgreSQL 17. Se conserva idéntico en `database/20-schema-v1.sql`. La capa pública se implementa en `database/30-public-portal.sql`.

La comprobación de referencias y diagramas mide cobertura documental. La verificación ejecutable se concentra en el portal público y en la inicialización del esquema completo.

## Portal público

| Trazabilidad | Implementación |
| --- | --- |
| RF-001 / RN-001, consulta abierta | Vue obtiene identidad institucional, contacto, horarios, eventos y campañas del API. La interfaz contempla carga, resultados vacíos, fallo y reintento. |
| RF-002 / RN-002, visibilidad y publicación | El lado de lectura requiere que el objeto sea público, publicado, activo y vigente. La escritura pastoral y la auditoría de publicación quedan para la etapa de identidad. |
| Flujo 13 del diseño | La proyección pública entrega una lista explícita de campos. Omite participantes, responsables, metas, pagos, saldos y cualquier otro dato interno. |

El contrato inicial proyecta `contacto.direccion`, `contacto.correo` y `contacto.telefono` de `iglesia.instancia`. Para horarios, espera un arreglo de objetos con `texto` en el orden de presentación. Los eventos activos siguen visibles hasta `fin`. Las campañas se interpretan como recaudos vigentes independientes de eventos. Esto evita que un recaudo revele un evento privado. Los eventos de pago muestran su modalidad general. El precio público requiere un contrato para precios fijos y escalonados. Marca configurable, publicación y enlaces a autorregistro, inscripción y consulta de abonos se incorporan con sus módulos.

## Hallazgos y condiciones para habilitar módulos

- **Integridad de eventos.** Una prueba SQL con datos ficticios, revertida al terminar, confirmó que el esquema v1 admite una inscripción cuyo código pertenece a otro evento y un participante cuyo recaudo difiere del evento de su inscripción. Los servicios de códigos e inscripciones deben validar ambas relaciones dentro de la transacción. Los módulos de escritura siguen pendientes.
- **Permisos de operaciones automáticas.** Los diagramas vinculan a Operador con RF-024, RF-027, RF-035, RF-038 y RF-039, mientras la matriz marca esas operaciones como denegadas para ese rol. La reconciliación del diseño indica que el sistema ejecuta los cálculos como consecuencia de operaciones autorizadas, como registrar un abono. Antes de implementar, documentar esa distinción en los diagramas y limitar los permisos de las rutas según la matriz.
- **Transacciones financieras.** El diseño requiere validar límites de devolución, atomicidad del par de traslado, reconstrucción temporal del precio y moneda. Las tablas, vistas y disparadores del SQL original son la base para esas validaciones. Antes de habilitar escrituras faltan pruebas con devoluciones parciales, corrección y reintento concurrente.
- **Identidad y privacidad.** El diseño mantiene pendiente la evaluación jurídica de menores y retención, así como el riesgo de enumeración del futuro portal de consulta por documento y CAPTCHA. El corte actual sirve contenido institucional. Los endpoints de consulta personal, registro y publicación privada aún están pendientes.
- **Liberación.** Los objetivos de rendimiento con 100 usuarios públicos y 5 administrativos, respaldo restaurable, disponibilidad, accesibilidad completa y ES/EN requieren pruebas adicionales. La suite actual verifica el arranque, consulta, visibilidad, permisos y recuperación del servicio de base de datos.

En el corte entregado pasó la suite de integración en Compose. Chromium verificó la presentación móvil y de escritorio, los requisitos de instalación PWA y la pantalla sin conexión al detener Nginx. `npm audit --package-lock-only` informó cero vulnerabilidades conocidas del conjunto de dependencias del frontend al momento de la revisión.
