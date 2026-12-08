BEGIN;
SELECT pg_advisory_xact_lock(87102);

CREATE OR REPLACE FUNCTION acceso.crear_cuenta(
    p_sesion text, p_documento text, p_correo text, p_rol text, p_cargo text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog
AS $$
DECLARE
    actor bigint;
    persona bigint;
    cuenta bigint;
BEGIN
    SELECT id INTO actor FROM acceso.actor_operativo(p_sesion, ARRAY['pastoral']);
    IF NOT FOUND OR p_rol IS DISTINCT FROM 'operador' THEN RETURN NULL; END IF;

    SELECT p.id INTO persona FROM iglesia.persona p WHERE p.documento = p_documento;
    IF NOT FOUND THEN RETURN -1; END IF;
    INSERT INTO iglesia.usuario(persona_id, correo, rol, cargo, estado)
    VALUES (persona, p_correo, 'operador', p_cargo, 'pendiente')
    ON CONFLICT DO NOTHING RETURNING id INTO cuenta;
    IF NOT FOUND THEN RETURN -2; END IF;

    INSERT INTO iglesia.auditoria(actor_id, rol, modulo, accion, entidad, entidad_id, despues, origen, resultado, correlacion)
    VALUES (actor, 'pastoral', 'usuarios', 'crear_cuenta', 'usuario', cuenta::text,
        jsonb_build_object('rol', 'operador', 'estado', 'pendiente'), 'web', 'exito', gen_random_uuid());
    RETURN cuenta;
END
$$;

CREATE OR REPLACE FUNCTION acceso.crear_pastoral(
    p_sesion text, p_documento text, p_correo text, p_cargo text, p_persona jsonb, p_zona_default text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog
AS $$
DECLARE
    actor bigint;
    persona bigint;
    cuenta bigint;
    tipo bigint := (p_persona->>'tipo_documento_id')::bigint;
    nacimiento date := (p_persona->>'nacimiento')::date;
    zona text;
BEGIN
    PERFORM pg_advisory_xact_lock(87106);
    SELECT id INTO actor FROM acceso.actor_operativo(p_sesion, ARRAY['tecnico']);
    IF NOT FOUND THEN RETURN NULL; END IF;

    IF p_persona IS NULL THEN
        SELECT p.id INTO persona FROM iglesia.persona p WHERE p.documento = p_documento;
        IF NOT FOUND THEN RETURN -1; END IF;
        IF EXISTS (SELECT 1 FROM iglesia.integrante i WHERE i.id = persona AND i.tratamiento_restringido)
        THEN RETURN -6; END IF;
    ELSE
        SELECT i.zona_horaria INTO zona FROM iglesia.instancia i WHERE i.id = 1;
        IF nacimiento > (clock_timestamp() AT TIME ZONE coalesce(zona, p_zona_default))::date THEN RETURN -3; END IF;
        PERFORM 1 FROM iglesia.tipo_documento WHERE id = tipo AND activo FOR SHARE;
        IF NOT FOUND THEN RETURN -4; END IF;
        INSERT INTO iglesia.persona(tipo_documento_id, documento, nombres, apellidos, nacimiento, genero)
        VALUES (tipo, p_documento, p_persona->>'nombres', p_persona->>'apellidos', nacimiento, p_persona->>'genero')
        ON CONFLICT (documento) DO NOTHING RETURNING id INTO persona;
        IF NOT FOUND THEN RETURN -5; END IF;
    END IF;

    INSERT INTO iglesia.usuario(persona_id, correo, cargo, rol, estado)
    VALUES (persona, p_correo, p_cargo, 'pastoral', 'pendiente') RETURNING id INTO cuenta;
    INSERT INTO iglesia.auditoria(actor_id, rol, modulo, accion, entidad, entidad_id, despues, origen, resultado, correlacion)
    VALUES (actor, 'tecnico', 'usuarios', 'crear_cuenta', 'usuario', cuenta::text,
        jsonb_build_object('rol', 'pastoral', 'estado', 'pendiente'), 'web', 'exito', gen_random_uuid());
    RETURN cuenta;
EXCEPTION WHEN unique_violation THEN RETURN -2;
END
$$;

CREATE OR REPLACE FUNCTION acceso.invitaciones_pastorales(p_sesion text, p_limite int, p_offset int)
RETURNS TABLE (id bigint, correo text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog
AS $$
    SELECT u.id, u.correo FROM iglesia.usuario u
    WHERE u.rol = 'pastoral' AND u.estado = 'pendiente'
      AND EXISTS (SELECT 1 FROM acceso.sesion_activa(p_sesion) s WHERE s.rol = 'tecnico')
    ORDER BY u.id DESC LIMIT p_limite OFFSET p_offset
$$;

CREATE OR REPLACE FUNCTION acceso.emitir_token_cuenta(
    p_sesion text, p_id bigint, p_correo text, p_finalidad text, p_hash text, p_segundos int
)
RETURNS TABLE (correo text, institucion text)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog
AS $$
DECLARE
    cuenta iglesia.usuario%ROWTYPE;
    actor record;
BEGIN
    IF p_segundos NOT BETWEEN 1 AND 604800 THEN RETURN; END IF;
    IF p_finalidad = 'activar' THEN
        SELECT * INTO actor FROM acceso.actor_operativo(p_sesion, ARRAY['pastoral', 'tecnico']);
        IF NOT FOUND THEN RETURN; END IF;
        SELECT * INTO cuenta FROM iglesia.usuario u
        WHERE u.id = p_id AND u.estado = 'pendiente'
          AND ((actor.rol = 'pastoral' AND u.rol = 'operador') OR (actor.rol = 'tecnico' AND u.rol = 'pastoral'))
        FOR UPDATE;
    ELSIF p_finalidad = 'recuperar' THEN
        SELECT * INTO cuenta FROM iglesia.usuario u
        WHERE lower(u.correo) = lower(p_correo) AND u.estado = 'activo' FOR UPDATE;
    ELSE
        RETURN;
    END IF;
    IF NOT FOUND THEN RETURN; END IF;

    UPDATE iglesia.token_cuenta SET revocado = clock_timestamp()
    WHERE usuario_id = cuenta.id AND finalidad = p_finalidad AND usado IS NULL AND revocado IS NULL;
    INSERT INTO iglesia.token_cuenta(usuario_id, hash_token, finalidad, vence)
    VALUES (cuenta.id, p_hash, p_finalidad, clock_timestamp() + make_interval(secs => p_segundos));
    IF p_finalidad = 'activar' THEN
        INSERT INTO iglesia.auditoria(actor_id, rol, modulo, accion, entidad, entidad_id, origen, resultado, correlacion)
        VALUES (actor.id, actor.rol, 'usuarios', 'emitir_invitacion', 'usuario', cuenta.id::text, 'web', 'exito', gen_random_uuid());
    END IF;
    RETURN QUERY SELECT cuenta.correo, (SELECT i.nombre FROM iglesia.instancia i WHERE i.id = 1);
END
$$;

CREATE OR REPLACE FUNCTION acceso.modificar_cuenta(
    p_sesion text, p_cuenta bigint, p_correo text, p_cargo text, p_rol text, p_estado text, p_motivo text
)
RETURNS text
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog
AS $$
DECLARE
    actor record;
    anterior iglesia.usuario%ROWTYPE;
    siguiente text;
BEGIN
    PERFORM pg_advisory_xact_lock(87106);
    SELECT * INTO actor FROM acceso.actor_operativo(p_sesion, ARRAY['pastoral']);
    IF NOT FOUND THEN RETURN 'denegado'; END IF;
    SELECT * INTO anterior FROM iglesia.usuario WHERE id = p_cuenta FOR UPDATE;
    IF NOT FOUND THEN RETURN 'cuenta_inexistente'; END IF;
    IF anterior.rol = 'tecnico' OR (anterior.rol = 'pastoral' AND actor.id <> anterior.id
        AND p_correo IS DISTINCT FROM anterior.correo) THEN RETURN 'denegado'; END IF;
    IF p_rol IS DISTINCT FROM anterior.rol THEN RETURN 'rol_inmutable'; END IF;
    siguiente := coalesce(p_estado, anterior.estado);
    IF anterior.estado = 'desactivado' AND siguiente <> 'desactivado'
       OR anterior.estado = 'pendiente' AND siguiente NOT IN ('pendiente', 'desactivado')
       OR siguiente = 'activo' AND anterior.hash_clave IS NULL
       OR siguiente IS DISTINCT FROM anterior.estado AND nullif(btrim(p_motivo), '') IS NULL THEN
        RETURN 'estado_no_permitido';
    END IF;
    IF anterior.rol = 'pastoral' AND anterior.estado = 'activo'
       AND siguiente <> 'activo'
       AND NOT EXISTS (SELECT 1 FROM iglesia.usuario WHERE rol = 'pastoral' AND estado = 'activo' AND id <> p_cuenta) THEN
        RETURN 'ultimo_pastoral';
    END IF;
    IF (anterior.correo, anterior.cargo, anterior.estado) IS NOT DISTINCT FROM
       (p_correo, p_cargo, siguiente) THEN RETURN 'ok'; END IF;
    BEGIN
        UPDATE iglesia.usuario SET correo = p_correo, cargo = p_cargo, estado = siguiente WHERE id = p_cuenta;
    EXCEPTION WHEN unique_violation THEN RETURN 'cuenta_existente';
    END;
    IF anterior.correo IS DISTINCT FROM p_correo THEN
        UPDATE iglesia.sesion SET revocada = clock_timestamp() WHERE usuario_id = p_cuenta AND revocada IS NULL;
        UPDATE iglesia.token_cuenta SET revocado = clock_timestamp()
        WHERE usuario_id = p_cuenta AND usado IS NULL AND revocado IS NULL;
    END IF;
    INSERT INTO iglesia.auditoria(actor_id, rol, modulo, accion, entidad, entidad_id, antes, despues, motivo, origen, resultado, correlacion)
    VALUES (actor.id, actor.rol, 'usuarios', 'modificar_cuenta', 'usuario', p_cuenta::text,
        jsonb_build_object('rol', anterior.rol, 'estado', anterior.estado, 'cargo', anterior.cargo),
        jsonb_build_object('rol', p_rol, 'estado', siguiente, 'cargo', p_cargo,
            'correo_modificado', anterior.correo IS DISTINCT FROM p_correo),
        p_motivo, 'web', 'exito', gen_random_uuid());
    RETURN 'ok';
END
$$;

REVOKE ALL ON FUNCTION acceso.crear_pastoral(text, text, text, text, jsonb, text),
    acceso.invitaciones_pastorales(text, int, int) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION acceso.crear_pastoral(text, text, text, text, jsonb, text),
    acceso.invitaciones_pastorales(text, int, int) TO abonos_app;
COMMIT;
