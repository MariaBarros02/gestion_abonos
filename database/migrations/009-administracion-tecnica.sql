BEGIN;
SELECT pg_advisory_xact_lock(87102);

ALTER TABLE iglesia.respaldo ADD COLUMN IF NOT EXISTS bytes bigint CHECK (bytes >= 0);

CREATE OR REPLACE FUNCTION acceso.configuracion_tecnica(p_sesion text)
RETURNS TABLE (pais text, moneda text, zona_horaria text, locale text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog
AS $$
    SELECT i.pais::text, i.moneda::text, i.zona_horaria, i.locale
    FROM iglesia.instancia i WHERE i.id = 1
      AND EXISTS (SELECT 1 FROM acceso.sesion_activa(p_sesion) s WHERE s.rol = 'tecnico')
$$;

CREATE OR REPLACE FUNCTION acceso.guardar_instancia(p_sesion text, p_pais text, p_moneda text, p_zona text, p_locale text)
RETURNS text
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog
AS $$
DECLARE
    actor record;
    actual iglesia.instancia%ROWTYPE;
    anterior jsonb;
    siguiente jsonb := jsonb_build_object('pais', p_pais, 'moneda', p_moneda, 'zona_horaria', p_zona, 'locale', p_locale);
BEGIN
    SELECT * INTO actor FROM acceso.actor_operativo(p_sesion, ARRAY['tecnico']);
    IF NOT FOUND THEN RETURN 'denegado'; END IF;
    IF p_pais !~ '^[A-Z]{2}$' OR p_moneda !~ '^[A-Z]{3}$'
       OR p_locale !~ '^(es|en)(-[A-Z]{2})?$'
       OR NOT EXISTS (SELECT 1 FROM pg_timezone_names WHERE name = p_zona) THEN
        RETURN 'configuracion_invalida';
    END IF;

    PERFORM pg_advisory_xact_lock(87104);
    SELECT * INTO actual FROM iglesia.instancia WHERE id = 1 FOR UPDATE;
    IF FOUND THEN
        IF actual.moneda <> p_moneda THEN
            LOCK TABLE iglesia.recaudo, iglesia.movimiento IN SHARE MODE;
            IF EXISTS (SELECT 1 FROM iglesia.movimiento) OR EXISTS (SELECT 1 FROM iglesia.recaudo)
            THEN RETURN 'moneda_en_uso'; END IF;
        END IF;
        IF actual.zona_horaria <> p_zona AND EXISTS (SELECT 1 FROM iglesia.movimiento WHERE fecha_recepcion IS NULL) THEN
            RETURN 'zona_en_uso';
        END IF;
        anterior := jsonb_build_object('pais', actual.pais, 'moneda', actual.moneda,
            'zona_horaria', actual.zona_horaria, 'locale', actual.locale);
    END IF;

    IF anterior IS DISTINCT FROM siguiente THEN
        INSERT INTO iglesia.instancia(id, nombre, pais, moneda, zona_horaria, locale)
        VALUES (1, '', p_pais, p_moneda, p_zona, p_locale)
        ON CONFLICT (id) DO UPDATE SET pais = p_pais, moneda = p_moneda, zona_horaria = p_zona, locale = p_locale;

        INSERT INTO iglesia.auditoria(actor_id, rol, modulo, accion, entidad, entidad_id, antes, despues, origen, resultado, correlacion)
        VALUES (actor.id, actor.rol, 'tecnico', 'configurar_instancia', 'instancia', '1',
            anterior, siguiente, 'web', 'exito', gen_random_uuid());
    END IF;
    RETURN 'ok';
END
$$;

CREATE OR REPLACE FUNCTION acceso.listar_catalogo(p_sesion text, p_tipo text)
RETURNS TABLE (id bigint, nombre text, activo boolean)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog
AS $$
DECLARE
    tabla text;
    rol_requerido text;
BEGIN
    CASE p_tipo
      WHEN 'tipos-documento' THEN tabla := 'tipo_documento'; rol_requerido := 'tecnico';
      WHEN 'ministerios' THEN tabla := 'ministerio'; rol_requerido := 'pastoral';
      WHEN 'categorias' THEN tabla := 'categoria'; rol_requerido := 'pastoral';
      WHEN 'medios-pago' THEN tabla := 'medio_pago'; rol_requerido := 'pastoral';
      ELSE RETURN;
    END CASE;
    IF NOT EXISTS (SELECT 1 FROM acceso.sesion_activa(p_sesion) s WHERE s.rol = rol_requerido) THEN RETURN; END IF;
    RETURN QUERY EXECUTE format('SELECT id, nombre, activo FROM iglesia.%I ORDER BY lower(nombre), id', tabla);
END
$$;

CREATE OR REPLACE FUNCTION acceso.guardar_catalogo(p_sesion text, p_tipo text, p_id bigint, p_nombre text, p_activo boolean)
RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog
AS $$
DECLARE
    tabla text;
    rol_requerido text;
    actor record;
    identificador bigint;
    anterior jsonb;
    siguiente jsonb := jsonb_build_object('nombre', p_nombre, 'activo', p_activo);
    duplicado boolean;
BEGIN
    CASE p_tipo
      WHEN 'tipos-documento' THEN tabla := 'tipo_documento'; rol_requerido := 'tecnico';
      WHEN 'ministerios' THEN tabla := 'ministerio'; rol_requerido := 'pastoral';
      WHEN 'categorias' THEN tabla := 'categoria'; rol_requerido := 'pastoral';
      WHEN 'medios-pago' THEN tabla := 'medio_pago'; rol_requerido := 'pastoral';
      ELSE RETURN NULL;
    END CASE;
    SELECT * INTO actor FROM acceso.actor_operativo(p_sesion, ARRAY[rol_requerido]);
    IF NOT FOUND THEN RETURN NULL; END IF;

    PERFORM pg_advisory_xact_lock(87105);
    EXECUTE format('SELECT EXISTS (SELECT 1 FROM iglesia.%I WHERE lower(nombre) = lower($1) AND id IS DISTINCT FROM $2)', tabla)
        INTO duplicado USING p_nombre, p_id;
    IF duplicado THEN RETURN -2; END IF;

    IF p_id IS NULL THEN
        EXECUTE format('INSERT INTO iglesia.%I(nombre, activo) VALUES ($1, $2) RETURNING id', tabla)
            INTO identificador USING p_nombre, p_activo;
    ELSE
        EXECUTE format('SELECT jsonb_build_object(''nombre'', nombre, ''activo'', activo) FROM iglesia.%I WHERE id = $1', tabla)
            INTO anterior USING p_id;
        IF anterior IS NULL THEN RETURN -1; END IF;
        identificador := p_id;
        IF anterior IS DISTINCT FROM siguiente THEN
            EXECUTE format('UPDATE iglesia.%I SET nombre = $2, activo = $3 WHERE id = $1', tabla)
                USING p_id, p_nombre, p_activo;
        END IF;
    END IF;

    IF anterior IS DISTINCT FROM siguiente THEN
        INSERT INTO iglesia.auditoria(actor_id, rol, modulo, accion, entidad, entidad_id, antes, despues, origen, resultado, correlacion)
        VALUES (actor.id, actor.rol, 'configuracion', 'guardar_catalogo', tabla, identificador::text,
            anterior, siguiente, 'web', 'exito', gen_random_uuid());
    END IF;
    RETURN identificador;
END
$$;

CREATE OR REPLACE FUNCTION acceso.pastoral_recuperable(p_sesion text)
RETURNS TABLE (id bigint, correo text, estado text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog
AS $$
    WITH disponibles AS (SELECT count(*) AS total FROM iglesia.usuario u WHERE u.rol = 'pastoral' AND u.estado = 'activo')
    SELECT u.id, u.correo, u.estado FROM iglesia.usuario u CROSS JOIN disponibles d
    WHERE u.rol = 'pastoral' AND ((d.total = 1 AND u.estado = 'activo') OR d.total = 0)
      AND EXISTS (SELECT 1 FROM acceso.sesion_activa(p_sesion) s WHERE s.rol = 'tecnico')
    ORDER BY u.id DESC LIMIT 1
$$;

CREATE OR REPLACE FUNCTION acceso.accion_pastoral_tecnica(
    p_sesion text, p_cuenta bigint, p_accion text, p_motivo text, p_hash_token text, p_ttl int, p_correo text
)
RETURNS text
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog
AS $$
DECLARE
    actor record;
    objetivo record;
    siguiente text;
BEGIN
    PERFORM pg_advisory_xact_lock(87106);
    SELECT * INTO actor FROM acceso.actor_operativo(p_sesion, ARRAY['tecnico']);
    IF NOT FOUND THEN RETURN 'denegado'; END IF;
    SELECT * INTO objetivo FROM acceso.pastoral_recuperable(p_sesion);
    IF NOT FOUND OR objetivo.id <> p_cuenta OR objetivo.correo IS DISTINCT FROM p_correo THEN RETURN 'pastoral_no_recuperable'; END IF;
    IF p_accion = 'recuperar' AND length(p_hash_token) = 64 AND p_ttl BETWEEN 1 AND 604800 THEN
        siguiente := 'pendiente';
        UPDATE iglesia.usuario SET estado = siguiente, hash_clave = NULL WHERE id = p_cuenta;
    ELSIF p_accion = 'desactivar' AND objetivo.estado <> 'desactivado' THEN
        siguiente := 'desactivado';
        UPDATE iglesia.usuario SET estado = siguiente WHERE id = p_cuenta;
    ELSE RETURN 'opcion_no_disponible';
    END IF;

    UPDATE iglesia.sesion SET revocada = clock_timestamp()
    WHERE usuario_id = p_cuenta AND revocada IS NULL;
    UPDATE iglesia.token_cuenta SET revocado = clock_timestamp()
    WHERE usuario_id = p_cuenta AND usado IS NULL AND revocado IS NULL;

    IF p_accion = 'recuperar' THEN
        INSERT INTO iglesia.token_cuenta(usuario_id, hash_token, finalidad, vence)
        VALUES (p_cuenta, p_hash_token, 'activar', clock_timestamp() + make_interval(secs => p_ttl));
    END IF;
    INSERT INTO iglesia.auditoria(actor_id, rol, modulo, accion, entidad, entidad_id, antes, despues, motivo, origen, resultado, correlacion)
    VALUES (actor.id, actor.rol, 'tecnico', p_accion || '_pastoral', 'usuario', p_cuenta::text,
        jsonb_build_object('estado', objetivo.estado), jsonb_build_object('estado', siguiente), p_motivo,
        'web', 'exito', gen_random_uuid());
    RETURN 'ok';
END
$$;

CREATE OR REPLACE FUNCTION acceso.listar_respaldos(p_sesion text, p_limite int, p_offset int)
RETURNS TABLE (id bigint, tipo text, inicio timestamptz, fin timestamptz, resultado text, bytes bigint)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog
AS $$
    SELECT r.id, r.tipo, r.inicio, r.fin, r.resultado, r.bytes FROM iglesia.respaldo r
    WHERE EXISTS (SELECT 1 FROM acceso.sesion_activa(p_sesion) s WHERE s.rol = 'tecnico')
    ORDER BY r.inicio DESC, r.id DESC LIMIT p_limite OFFSET p_offset
$$;

CREATE OR REPLACE FUNCTION acceso.registrar_ensayo(p_sesion text, p_inicio timestamptz, p_fin timestamptz, p_resultado text)
RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog
AS $$
DECLARE
    actor record;
    registro bigint;
BEGIN
    SELECT * INTO actor FROM acceso.actor_operativo(p_sesion, ARRAY['tecnico']);
    IF NOT FOUND THEN RETURN NULL; END IF;
    IF p_fin < p_inicio OR p_fin > clock_timestamp() OR p_resultado NOT IN ('exito', 'fallo') THEN RETURN -1; END IF;
    INSERT INTO iglesia.respaldo(tipo, inicio, fin, resultado)
    VALUES ('restauracion', p_inicio, p_fin, p_resultado) RETURNING id INTO registro;
    INSERT INTO iglesia.auditoria(actor_id, rol, modulo, accion, entidad, entidad_id, despues, origen, resultado, correlacion)
    VALUES (actor.id, actor.rol, 'tecnico', 'registrar_ensayo', 'respaldo', registro::text,
        jsonb_build_object('resultado', p_resultado), 'web', 'exito', gen_random_uuid());
    RETURN registro;
END
$$;

REVOKE ALL ON FUNCTION acceso.configuracion_tecnica(text), acceso.guardar_instancia(text, text, text, text, text),
    acceso.listar_catalogo(text, text), acceso.guardar_catalogo(text, text, bigint, text, boolean),
    acceso.pastoral_recuperable(text), acceso.accion_pastoral_tecnica(text, bigint, text, text, text, int, text),
    acceso.listar_respaldos(text, int, int), acceso.registrar_ensayo(text, timestamptz, timestamptz, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION acceso.configuracion_tecnica(text), acceso.guardar_instancia(text, text, text, text, text),
    acceso.listar_catalogo(text, text), acceso.guardar_catalogo(text, text, bigint, text, boolean),
    acceso.pastoral_recuperable(text), acceso.accion_pastoral_tecnica(text, bigint, text, text, text, int, text),
    acceso.listar_respaldos(text, int, int), acceso.registrar_ensayo(text, timestamptz, timestamptz, text) TO abonos_app;
COMMIT;
