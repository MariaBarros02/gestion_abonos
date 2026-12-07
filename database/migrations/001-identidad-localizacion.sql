BEGIN;
SELECT pg_advisory_xact_lock(87102);

CREATE OR REPLACE VIEW portal.iglesia AS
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
       ) AS horarios,
       moneda::text AS moneda
FROM iglesia.instancia
WHERE id = 1;

CREATE SCHEMA IF NOT EXISTS acceso;
REVOKE ALL ON SCHEMA acceso FROM PUBLIC;
GRANT USAGE ON SCHEMA acceso TO abonos_app;

CREATE OR REPLACE FUNCTION acceso.credencial(p_correo text)
RETURNS TABLE (id bigint, hash_clave text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog
AS $$
    SELECT u.id, u.hash_clave FROM iglesia.usuario u
    WHERE lower(u.correo) = lower(p_correo) AND u.estado = 'activo'
$$;

CREATE OR REPLACE FUNCTION acceso.abrir_sesion(p_usuario bigint, p_hash_clave text, p_hash_token text)
RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog
AS $$
DECLARE
    cuenta iglesia.usuario%ROWTYPE;
BEGIN
    SELECT * INTO cuenta FROM iglesia.usuario WHERE id = p_usuario FOR UPDATE;
    IF NOT FOUND OR cuenta.estado <> 'activo' OR cuenta.hash_clave IS DISTINCT FROM p_hash_clave THEN
        RETURN false;
    END IF;
    INSERT INTO iglesia.sesion(usuario_id, hash_token, vence)
    VALUES (cuenta.id, p_hash_token, clock_timestamp() + interval '8 hours');
    INSERT INTO iglesia.auditoria(actor_id, rol, modulo, accion, entidad, entidad_id, origen, resultado, correlacion)
    VALUES (cuenta.id, cuenta.rol, 'usuarios', 'iniciar_sesion', 'usuario', cuenta.id::text, 'web', 'exito', gen_random_uuid());
    RETURN true;
END
$$;

CREATE OR REPLACE FUNCTION acceso.sesion_activa(p_hash_token text)
RETURNS TABLE (id bigint, rol text, nombre text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog
AS $$
    SELECT u.id, u.rol, concat_ws(' ', p.nombres, p.apellidos)
    FROM iglesia.sesion s
    JOIN iglesia.usuario u ON u.id = s.usuario_id
    JOIN iglesia.persona p ON p.id = u.persona_id
    WHERE s.hash_token = p_hash_token AND s.revocada IS NULL
      AND s.vence > statement_timestamp() AND u.estado = 'activo'
$$;

CREATE OR REPLACE FUNCTION acceso.cerrar_sesion(p_hash_token text)
RETURNS void
LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog
AS $$
    WITH revocada AS (
        UPDATE iglesia.sesion s
        SET revocada = clock_timestamp()
        WHERE s.hash_token = p_hash_token AND s.usuario_id IS NOT NULL
          AND s.revocada IS NULL AND s.vence > statement_timestamp()
        RETURNING s.usuario_id
    )
    INSERT INTO iglesia.auditoria(actor_id, rol, modulo, accion, entidad, entidad_id, origen, resultado, correlacion)
    SELECT u.id, u.rol, 'usuarios', 'cerrar_sesion', 'usuario', u.id::text, 'web', 'exito', gen_random_uuid()
    FROM revocada JOIN iglesia.usuario u ON u.id = revocada.usuario_id
$$;

REVOKE ALL ON FUNCTION acceso.credencial(text), acceso.abrir_sesion(bigint, text, text),
    acceso.sesion_activa(text), acceso.cerrar_sesion(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION acceso.credencial(text), acceso.abrir_sesion(bigint, text, text),
    acceso.sesion_activa(text), acceso.cerrar_sesion(text) TO abonos_app;
COMMIT;
