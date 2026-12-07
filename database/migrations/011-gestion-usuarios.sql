BEGIN;
SELECT pg_advisory_xact_lock(87102);

CREATE OR REPLACE FUNCTION acceso.buscar_cuentas(p_sesion text, p_busqueda text, p_limite int, p_offset int)
RETURNS TABLE (id bigint, nombre text, correo text, rol text, estado text, cargo text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog
AS $$
    SELECT u.id, concat_ws(' ', p.nombres, p.apellidos), u.correo, u.rol, u.estado, u.cargo
    FROM iglesia.usuario u JOIN iglesia.persona p ON p.id = u.persona_id
    WHERE EXISTS (SELECT 1 FROM acceso.sesion_activa(p_sesion) s WHERE s.rol = 'pastoral')
      AND (p_busqueda = '' OR strpos(lower(concat_ws(' ', p.nombres, p.apellidos, p.documento, u.correo, u.cargo)), lower(p_busqueda)) > 0)
    ORDER BY u.id DESC LIMIT p_limite OFFSET p_offset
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
    siguiente := coalesce(p_estado, anterior.estado);
    IF anterior.estado = 'desactivado' AND siguiente <> 'desactivado'
       OR anterior.estado = 'pendiente' AND siguiente NOT IN ('pendiente', 'desactivado')
       OR siguiente = 'activo' AND anterior.hash_clave IS NULL
       OR siguiente IS DISTINCT FROM anterior.estado AND nullif(btrim(p_motivo), '') IS NULL THEN
        RETURN 'estado_no_permitido';
    END IF;
    IF anterior.rol = 'pastoral' AND anterior.estado = 'activo'
       AND (p_rol <> 'pastoral' OR siguiente <> 'activo')
       AND NOT EXISTS (SELECT 1 FROM iglesia.usuario WHERE rol = 'pastoral' AND estado = 'activo' AND id <> p_cuenta) THEN
        RETURN 'ultimo_pastoral';
    END IF;
    IF (anterior.correo, anterior.cargo, anterior.rol, anterior.estado) IS NOT DISTINCT FROM
       (p_correo, p_cargo, p_rol, siguiente) THEN RETURN 'ok'; END IF;
    BEGIN
        UPDATE iglesia.usuario SET correo = p_correo, cargo = p_cargo, rol = p_rol, estado = siguiente WHERE id = p_cuenta;
    EXCEPTION WHEN unique_violation THEN RETURN 'cuenta_existente';
    END;
    IF (anterior.correo, anterior.rol) IS DISTINCT FROM (p_correo, p_rol) THEN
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

CREATE OR REPLACE FUNCTION acceso.consumir_token_cuenta(p_hash text, p_finalidad text, p_clave text)
RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog
AS $$
DECLARE
    cuenta iglesia.usuario%ROWTYPE;
    titular bigint;
BEGIN
    PERFORM pg_advisory_xact_lock(87106);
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

REVOKE ALL ON FUNCTION acceso.buscar_cuentas(text, text, int, int),
    acceso.modificar_cuenta(text, bigint, text, text, text, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION acceso.buscar_cuentas(text, text, int, int),
    acceso.modificar_cuenta(text, bigint, text, text, text, text, text) TO abonos_app;
COMMIT;
