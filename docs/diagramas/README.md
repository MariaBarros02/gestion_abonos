# Diagramas de diseño v1

Estas fuentes Graphviz y sus SVG proceden del diseño de la iglesia y acompañan la Etapa 1. El alcance implementado y los hallazgos de la revisión están en [la revisión de diseño](../revision-diseno.md).

- Modelo entidad–relación. [Vista general](ER_general.svg) y vistas de [identidad](ER_Identidad.svg), [eventos](ER_Eventos.svg), [finanzas](ER_Finanzas.svg) y [operación](ER_Operaci%C3%B3n.svg).
- Casos de uso por módulo. Archivos `casos_00` a `casos_13`. El [portal público](casos_00.svg) distingue la consulta abierta de la publicación pastoral.
- Flujos. Archivos `flujo_00` a `flujo_19`. El [flujo de publicación institucional](flujo_12.svg) describe la visibilidad del contenido público y la auditoría correspondiente.

Para regenerar un SVG desde la raíz del proyecto con Graphviz instalado:

```bash
dot -Tsvg docs/diagramas/ER_general.dot -o /tmp/gestion-abonos-ER.svg
```
