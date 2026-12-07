BEGIN;

CREATE SCHEMA portal;
REVOKE ALL ON SCHEMA portal FROM PUBLIC;

CREATE VIEW portal.iglesia AS
SELECT nombre, zona_horaria, locale,
       contacto ->> 'direccion' AS direccion,
       contacto ->> 'correo' AS correo,
       contacto ->> 'telefono' AS telefono,
       ARRAY(
           SELECT horario ->> 'texto'
           FROM jsonb_array_elements(
               CASE WHEN jsonb_typeof(horarios) = 'array' THEN horarios ELSE '[]'::jsonb END
           ) WITH ORDINALITY AS items(horario, posicion)
           WHERE jsonb_typeof(horario -> 'texto') = 'string'
           ORDER BY posicion
       ) AS horarios
FROM iglesia.instancia
WHERE id = 1;

CREATE VIEW portal.eventos AS
SELECT id, nombre, descripcion, inicio, fin, recaudo_id IS NOT NULL AS es_de_pago
FROM iglesia.evento
WHERE publico AND publicado AND estado = 'activo' AND fin > statement_timestamp();

CREATE VIEW portal.recaudos AS
SELECT r.id, r.nombre, r.descripcion
FROM iglesia.recaudo AS r
WHERE r.publico AND r.publicado AND r.estado = 'activo'
  AND (r.inicio IS NULL OR r.inicio <= statement_timestamp())
  AND (r.fin IS NULL OR r.fin > statement_timestamp())
  AND NOT EXISTS (SELECT 1 FROM iglesia.evento AS e WHERE e.recaudo_id = r.id);

REVOKE CONNECT, TEMP ON DATABASE postgres FROM PUBLIC;
GRANT USAGE ON SCHEMA portal TO abonos_app;
GRANT SELECT ON portal.iglesia, portal.eventos, portal.recaudos TO abonos_app;

COMMIT;
