BEGIN;
SELECT pg_advisory_xact_lock(87102);

CREATE OR REPLACE FUNCTION acceso.listar_codigos(p_sesion text, p_limite int, p_offset int)
RETURNS TABLE (id bigint, evento_id bigint, evento text, inicio timestamptz, fin timestamptz, limite int, usos int, revocado timestamptz)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog
AS $$
    SELECT c.id, e.id, e.nombre, c.inicio, c.fin, c.limite, c.usos, c.revocado
    FROM iglesia.codigo c LEFT JOIN iglesia.evento e ON e.id = c.evento_id
    WHERE EXISTS (SELECT 1 FROM acceso.sesion_activa(p_sesion) s WHERE s.rol = 'pastoral')
    ORDER BY c.id DESC LIMIT p_limite OFFSET p_offset
$$;

CREATE OR REPLACE FUNCTION acceso.eventos_para_codigos(p_sesion text)
RETURNS TABLE (id bigint, nombre text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog
AS $$
    SELECT e.id, e.nombre FROM iglesia.evento e
    WHERE e.estado IN ('borrador','activo') AND e.fin > statement_timestamp()
      AND EXISTS (SELECT 1 FROM acceso.sesion_activa(p_sesion) s WHERE s.rol = 'pastoral')
    ORDER BY e.inicio, e.id
$$;

CREATE OR REPLACE FUNCTION acceso.crear_codigo(
    p_sesion text, p_evento bigint, p_hash text, p_inicio timestamptz, p_fin timestamptz, p_limite int
)
RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog
AS $$
DECLARE
    actor record;
    codigo_id bigint;
BEGIN
    SELECT * INTO actor FROM acceso.actor_operativo(p_sesion, ARRAY['pastoral']);
    IF NOT FOUND THEN RETURN NULL; END IF;
    IF p_inicio >= p_fin OR p_fin <= clock_timestamp() THEN RETURN -1; END IF;
    IF p_evento IS NOT NULL THEN
        PERFORM 1 FROM iglesia.evento WHERE id = p_evento AND estado IN ('borrador','activo') AND fin > clock_timestamp() FOR UPDATE;
        IF NOT FOUND THEN RETURN -2; END IF;
    END IF;
    INSERT INTO iglesia.codigo(evento_id, hash_codigo, inicio, fin, limite, creador_id)
    VALUES (p_evento, p_hash, p_inicio, p_fin, p_limite, actor.id) RETURNING id INTO codigo_id;
    INSERT INTO iglesia.auditoria(actor_id, rol, modulo, accion, entidad, entidad_id, despues, origen, resultado, correlacion)
    VALUES (actor.id, actor.rol, 'codigos', 'crear_codigo', 'codigo', codigo_id::text,
        jsonb_build_object('evento_id', p_evento, 'inicio', p_inicio, 'fin', p_fin, 'limite', p_limite),
        'web', 'exito', gen_random_uuid());
    RETURN codigo_id;
END
$$;

CREATE OR REPLACE FUNCTION acceso.revocar_codigo(p_sesion text, p_id bigint, p_motivo text)
RETURNS text
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog
AS $$
DECLARE
    actor record;
    revocacion timestamptz;
BEGIN
    SELECT * INTO actor FROM acceso.actor_operativo(p_sesion, ARRAY['pastoral']);
    IF NOT FOUND THEN RETURN 'denegado'; END IF;
    SELECT revocado INTO revocacion FROM iglesia.codigo WHERE id = p_id FOR UPDATE;
    IF NOT FOUND THEN RETURN 'no_encontrado'; END IF;
    IF revocacion IS NOT NULL THEN RETURN 'ok'; END IF;

    UPDATE iglesia.codigo SET revocado = clock_timestamp() WHERE id = p_id;
    INSERT INTO iglesia.auditoria(actor_id, rol, modulo, accion, entidad, entidad_id, motivo, origen, resultado, correlacion)
    VALUES (actor.id, actor.rol, 'codigos', 'revocar_codigo', 'codigo', p_id::text, p_motivo,
        'web', 'exito', gen_random_uuid());
    RETURN 'ok';
END
$$;

REVOKE ALL ON FUNCTION acceso.listar_codigos(text, int, int), acceso.eventos_para_codigos(text),
    acceso.crear_codigo(text, bigint, text, timestamptz, timestamptz, int), acceso.revocar_codigo(text, bigint, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION acceso.listar_codigos(text, int, int), acceso.eventos_para_codigos(text),
    acceso.crear_codigo(text, bigint, text, timestamptz, timestamptz, int), acceso.revocar_codigo(text, bigint, text) TO abonos_app;
COMMIT;
