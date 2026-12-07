BEGIN;
SELECT pg_advisory_xact_lock(87102);

CREATE OR REPLACE FUNCTION acceso.listar_publicaciones(p_hash_token text, p_tipo text, p_limite int, p_offset int)
RETURNS TABLE (id bigint, nombre text, estado text, publico boolean, publicado boolean)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog
AS $$
    SELECT b.id, b.nombre, b.estado, b.publico, b.publicado
    FROM (
        SELECT e.id, e.nombre, e.estado, e.publico, e.publicado
        FROM iglesia.evento e WHERE p_tipo = 'eventos'
        UNION ALL
        SELECT r.id, r.nombre, r.estado, r.publico, r.publicado
        FROM iglesia.recaudo r WHERE p_tipo = 'recaudos'
    ) b
    WHERE EXISTS (SELECT 1 FROM acceso.sesion_activa(p_hash_token) s WHERE s.rol = 'pastoral')
    ORDER BY b.id DESC
    LIMIT p_limite OFFSET p_offset
$$;

CREATE OR REPLACE FUNCTION acceso.cambiar_publicacion(
    p_hash_token text, p_tipo text, p_id bigint, p_publico boolean, p_publicado boolean
)
RETURNS text
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog
AS $$
DECLARE
    actor bigint;
    registro record;
    anterior jsonb;
    nuevo jsonb;
BEGIN
    SELECT u.id INTO actor FROM iglesia.usuario u
    JOIN iglesia.sesion s ON s.usuario_id = u.id
    WHERE s.hash_token = p_hash_token AND s.revocada IS NULL AND s.vence > clock_timestamp()
      AND u.rol = 'pastoral' AND u.estado = 'activo'
    FOR SHARE OF u, s;
    IF NOT FOUND THEN
        RETURN 'denegado';
    END IF;

    IF p_tipo = 'eventos' THEN
        SELECT estado, publico, publicado INTO registro FROM iglesia.evento WHERE id = p_id FOR UPDATE;
    ELSIF p_tipo = 'recaudos' THEN
        SELECT estado, publico, publicado INTO registro FROM iglesia.recaudo WHERE id = p_id FOR UPDATE;
    ELSE
        RETURN 'inexistente';
    END IF;
    IF NOT FOUND THEN
        RETURN 'inexistente';
    END IF;
    IF p_publicado AND (NOT p_publico OR registro.estado <> 'activo') THEN
        RETURN 'no_publicable';
    END IF;
    IF registro.publico = p_publico AND registro.publicado = p_publicado THEN
        RETURN 'ok';
    END IF;

    anterior := jsonb_build_object('publico', registro.publico, 'publicado', registro.publicado);
    nuevo := jsonb_build_object('publico', p_publico, 'publicado', p_publicado);
    IF p_tipo = 'eventos' THEN
        UPDATE iglesia.evento SET publico = p_publico, publicado = p_publicado WHERE id = p_id;
    ELSE
        UPDATE iglesia.recaudo SET publico = p_publico, publicado = p_publicado WHERE id = p_id;
    END IF;
    INSERT INTO iglesia.auditoria(actor_id, rol, modulo, accion, entidad, entidad_id, antes, despues, origen, resultado, correlacion)
    VALUES (actor, 'pastoral', 'portal', 'cambiar_publicacion', p_tipo, p_id::text, anterior, nuevo, 'web', 'exito', gen_random_uuid());
    RETURN 'ok';
END
$$;

CREATE OR REPLACE FUNCTION acceso.consultar_auditoria(p_hash_token text, p_limite int, p_offset int)
RETURNS SETOF iglesia.auditoria
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog
AS $$
    SELECT a.* FROM iglesia.auditoria a
    WHERE EXISTS (SELECT 1 FROM acceso.sesion_activa(p_hash_token) s WHERE s.rol = 'pastoral')
    ORDER BY a.fecha DESC, a.id DESC
    LIMIT p_limite OFFSET p_offset
$$;

REVOKE ALL ON FUNCTION acceso.listar_publicaciones(text, text, int, int),
    acceso.cambiar_publicacion(text, text, bigint, boolean, boolean),
    acceso.consultar_auditoria(text, int, int) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION acceso.listar_publicaciones(text, text, int, int),
    acceso.cambiar_publicacion(text, text, bigint, boolean, boolean),
    acceso.consultar_auditoria(text, int, int) TO abonos_app;
COMMIT;
