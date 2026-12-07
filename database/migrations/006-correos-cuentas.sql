BEGIN;
SELECT pg_advisory_xact_lock(87102);

CREATE INDEX IF NOT EXISTS token_cuenta_usuario_finalidad ON iglesia.token_cuenta (usuario_id, finalidad)
    WHERE usado IS NULL AND revocado IS NULL;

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
    SELECT u.id INTO actor FROM iglesia.usuario u
    JOIN iglesia.sesion s ON s.usuario_id = u.id
    WHERE s.hash_token = p_sesion AND s.revocada IS NULL AND s.vence > clock_timestamp()
      AND u.rol = 'pastoral' AND u.estado = 'activo'
    FOR SHARE OF u, s;
    IF NOT FOUND THEN RETURN NULL; END IF;

    SELECT p.id INTO persona FROM iglesia.persona p WHERE p.documento = p_documento;
    IF NOT FOUND THEN RETURN -1; END IF;
    INSERT INTO iglesia.usuario(persona_id, correo, rol, cargo, estado)
    VALUES (persona, p_correo, p_rol, p_cargo, 'pendiente')
    ON CONFLICT DO NOTHING RETURNING id INTO cuenta;
    IF NOT FOUND THEN RETURN -2; END IF;

    INSERT INTO iglesia.auditoria(actor_id, rol, modulo, accion, entidad, entidad_id, origen, resultado, correlacion)
    VALUES (actor, 'pastoral', 'usuarios', 'crear_cuenta', 'usuario', cuenta::text, 'web', 'exito', gen_random_uuid());
    RETURN cuenta;
END
$$;

CREATE OR REPLACE FUNCTION acceso.listar_cuentas(p_sesion text, p_limite int, p_offset int)
RETURNS TABLE (id bigint, nombre text, correo text, rol text, estado text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog
AS $$
    SELECT u.id, concat_ws(' ', p.nombres, p.apellidos), u.correo, u.rol, u.estado
    FROM iglesia.usuario u
    JOIN iglesia.persona p ON p.id = u.persona_id
    WHERE EXISTS (SELECT 1 FROM acceso.sesion_activa(p_sesion) s WHERE s.rol = 'pastoral')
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
    actor bigint;
BEGIN
    IF p_segundos NOT BETWEEN 1 AND 604800 THEN RETURN; END IF;
    IF p_finalidad = 'activar' THEN
        SELECT u.id INTO actor FROM iglesia.usuario u
        JOIN iglesia.sesion s ON s.usuario_id = u.id
        WHERE s.hash_token = p_sesion AND s.revocada IS NULL AND s.vence > clock_timestamp()
          AND u.rol = 'pastoral' AND u.estado = 'activo'
        FOR SHARE OF u, s;
        IF NOT FOUND THEN RETURN; END IF;
        SELECT * INTO cuenta FROM iglesia.usuario u WHERE u.id = p_id AND u.estado = 'pendiente' FOR UPDATE;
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
        VALUES (actor, 'pastoral', 'usuarios', 'emitir_invitacion', 'usuario', cuenta.id::text, 'web', 'exito', gen_random_uuid());
    END IF;
    RETURN QUERY SELECT cuenta.correo, (SELECT i.nombre FROM iglesia.instancia i WHERE i.id = 1);
END
$$;

CREATE OR REPLACE FUNCTION acceso.token_cuenta_vigente(p_hash text, p_finalidad text)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog
AS $$
    SELECT EXISTS (
        SELECT 1 FROM iglesia.token_cuenta t
        JOIN iglesia.usuario u ON u.id = t.usuario_id
        WHERE t.hash_token = p_hash AND t.finalidad = p_finalidad AND t.usado IS NULL
          AND t.revocado IS NULL AND t.vence > statement_timestamp()
          AND ((p_finalidad = 'activar' AND u.estado = 'pendiente') OR
               (p_finalidad = 'recuperar' AND u.estado = 'activo'))
    )
$$;

CREATE OR REPLACE FUNCTION acceso.consumir_token_cuenta(p_hash text, p_finalidad text, p_clave text)
RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog
AS $$
DECLARE
    cuenta iglesia.usuario%ROWTYPE;
    titular bigint;
BEGIN
    SELECT t.usuario_id INTO titular FROM iglesia.token_cuenta t WHERE t.hash_token = p_hash AND t.finalidad = p_finalidad;
    IF NOT FOUND THEN RETURN false; END IF;
    SELECT * INTO cuenta FROM iglesia.usuario u WHERE u.id = titular FOR UPDATE;
    IF NOT FOUND
       OR NOT ((p_finalidad = 'activar' AND cuenta.estado = 'pendiente') OR
               (p_finalidad = 'recuperar' AND cuenta.estado = 'activo')) THEN
       RETURN false;
    END IF;
    UPDATE iglesia.token_cuenta SET usado = clock_timestamp()
    WHERE hash_token = p_hash AND finalidad = p_finalidad AND usado IS NULL
      AND revocado IS NULL AND vence > clock_timestamp();
    IF NOT FOUND THEN RETURN false; END IF;
    UPDATE iglesia.usuario SET hash_clave = p_clave, estado = 'activo' WHERE id = titular;
    INSERT INTO iglesia.auditoria(actor_id, rol, modulo, accion, entidad, entidad_id, origen, resultado, correlacion)
    VALUES (titular, cuenta.rol, 'usuarios', p_finalidad || '_cuenta', 'usuario', titular::text, 'web', 'exito', gen_random_uuid());
    RETURN true;
END
$$;

CREATE OR REPLACE FUNCTION acceso.credencial_sesion(p_hash_sesion text)
RETURNS text
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog
AS $$
    SELECT u.hash_clave FROM acceso.sesion_activa(p_hash_sesion) s
    JOIN iglesia.usuario u ON u.id = s.id
$$;

CREATE OR REPLACE FUNCTION acceso.cambiar_clave(p_sesion text, p_hash_anterior text, p_hash_nuevo text)
RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog
AS $$
DECLARE
    cuenta iglesia.usuario%ROWTYPE;
    titular bigint;
BEGIN
    SELECT s.usuario_id INTO titular FROM iglesia.sesion s WHERE s.hash_token = p_sesion;
    IF NOT FOUND OR titular IS NULL THEN RETURN false; END IF;
    SELECT * INTO cuenta FROM iglesia.usuario u WHERE u.id = titular FOR UPDATE;
    IF NOT FOUND OR cuenta.estado <> 'activo' OR cuenta.hash_clave IS DISTINCT FROM p_hash_anterior THEN
        RETURN false;
    END IF;
    PERFORM 1 FROM iglesia.sesion s
    WHERE s.hash_token = p_sesion AND s.usuario_id = titular AND s.revocada IS NULL AND s.vence > clock_timestamp()
    FOR SHARE;
    IF NOT FOUND THEN RETURN false; END IF;

    UPDATE iglesia.usuario SET hash_clave = p_hash_nuevo WHERE id = titular;
    INSERT INTO iglesia.auditoria(actor_id, rol, modulo, accion, entidad, entidad_id, origen, resultado, correlacion)
    VALUES (titular, cuenta.rol, 'usuarios', 'cambiar_clave', 'usuario', titular::text, 'web', 'exito', gen_random_uuid());
    RETURN true;
END
$$;

REVOKE ALL ON FUNCTION acceso.crear_cuenta(text, text, text, text, text),
    acceso.listar_cuentas(text, int, int), acceso.emitir_token_cuenta(text, bigint, text, text, text, int),
    acceso.token_cuenta_vigente(text, text), acceso.consumir_token_cuenta(text, text, text),
    acceso.credencial_sesion(text), acceso.cambiar_clave(text, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION acceso.crear_cuenta(text, text, text, text, text),
    acceso.listar_cuentas(text, int, int), acceso.emitir_token_cuenta(text, bigint, text, text, text, int),
    acceso.token_cuenta_vigente(text, text), acceso.consumir_token_cuenta(text, text, text),
    acceso.credencial_sesion(text), acceso.cambiar_clave(text, text, text) TO abonos_app;
COMMIT;
