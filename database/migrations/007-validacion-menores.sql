BEGIN;
SELECT pg_advisory_xact_lock(87102);

ALTER TABLE iglesia.validacion_menor
    ADD COLUMN IF NOT EXISTS tipo_evidencia text,
    ADD COLUMN IF NOT EXISTS medio text,
    ADD COLUMN IF NOT EXISTS constancia_escucha text,
    ADD COLUMN IF NOT EXISTS motivo_rechazo text,
    ADD COLUMN IF NOT EXISTS comprobada_representacion boolean,
    ADD COLUMN IF NOT EXISTS comprobada_autorizacion boolean;

ALTER TABLE iglesia.consentimiento ADD COLUMN IF NOT EXISTS solicitud_creada timestamptz;

CREATE OR REPLACE FUNCTION acceso.actor_operativo(p_sesion text, p_roles text[])
RETURNS TABLE (id bigint, rol text)
LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog
AS $$
    SELECT u.id, u.rol FROM iglesia.usuario u
    JOIN iglesia.sesion s ON s.usuario_id = u.id
    WHERE s.hash_token = p_sesion AND s.revocada IS NULL AND s.vence > clock_timestamp()
      AND u.estado = 'activo' AND u.rol = ANY(p_roles)
    FOR SHARE OF u, s
$$;

CREATE OR REPLACE FUNCTION acceso.documentos_menores(p_sesion text)
RETURNS TABLE (id bigint, nombre text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog
AS $$
    SELECT d.id, d.nombre FROM iglesia.tipo_documento d
    WHERE d.activo AND EXISTS (
        SELECT 1 FROM acceso.sesion_activa(p_sesion) s WHERE s.rol IN ('pastoral', 'operador')
    )
    ORDER BY d.nombre, d.id
$$;

CREATE OR REPLACE FUNCTION acceso.registrar_solicitud_menor(
    p_sesion text, p_datos jsonb, p_edad_minima int, p_zona_default text
)
RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog
AS $$
DECLARE
    actor record;
    zona text;
    hoy date;
    v_persona_id bigint;
    integrante_estado text;
    representante_tipo bigint := (p_datos->>'representante_tipo_id')::bigint;
    documento_tipo bigint := (p_datos->>'tipo_documento_id')::bigint;
    fecha_nacimiento date := (p_datos->>'nacimiento')::date;
    declaracion_fecha timestamptz := (p_datos->>'autorizada')::timestamptz;
    siguiente bigint;
BEGIN
    SELECT * INTO actor FROM acceso.actor_operativo(p_sesion, ARRAY['pastoral','operador']);
    IF NOT FOUND THEN RETURN NULL; END IF;
    SELECT i.zona_horaria INTO zona FROM iglesia.instancia i WHERE i.id = 1;
    hoy := (clock_timestamp() AT TIME ZONE coalesce(zona, p_zona_default))::date;
    IF fecha_nacimiento > hoy OR fecha_nacimiento <= (hoy - make_interval(years => p_edad_minima))::date
       OR declaracion_fecha > clock_timestamp() OR (declaracion_fecha AT TIME ZONE coalesce(zona, p_zona_default))::date < fecha_nacimiento THEN RETURN -1; END IF;
    IF NOT EXISTS (SELECT 1 FROM iglesia.tipo_documento WHERE id = documento_tipo AND activo)
       OR NOT EXISTS (SELECT 1 FROM iglesia.tipo_documento WHERE id = representante_tipo AND activo)
       OR (p_datos->>'politica_id')::bigint IS DISTINCT FROM (
            SELECT p.id FROM iglesia.politica_privacidad p WHERE p.publicada <= declaracion_fecha
            ORDER BY p.publicada DESC, p.id DESC LIMIT 1
       )
    THEN RETURN -2; END IF;

    INSERT INTO iglesia.persona(tipo_documento_id, documento, nombres, apellidos, nacimiento, genero)
    VALUES (documento_tipo, p_datos->>'documento', p_datos->>'nombres', p_datos->>'apellidos', fecha_nacimiento, p_datos->>'genero')
    ON CONFLICT (documento) DO NOTHING RETURNING id INTO v_persona_id;

    IF v_persona_id IS NULL THEN
        SELECT p.id INTO v_persona_id FROM iglesia.persona p
        WHERE p.documento = p_datos->>'documento' AND p.tipo_documento_id = documento_tipo FOR UPDATE;
        IF NOT FOUND THEN RETURN -3; END IF;
        SELECT i.estado INTO integrante_estado FROM iglesia.integrante i
        WHERE i.id = v_persona_id AND NOT i.tratamiento_restringido FOR UPDATE;
        IF NOT FOUND OR integrante_estado <> 'pendiente' OR EXISTS (
            SELECT 1 FROM iglesia.usuario u WHERE u.persona_id = v_persona_id
        ) THEN RETURN -3; END IF;
        UPDATE iglesia.persona SET nombres = p_datos->>'nombres', apellidos = p_datos->>'apellidos',
            nacimiento = fecha_nacimiento, genero = p_datos->>'genero' WHERE id = v_persona_id;
    ELSE
        INSERT INTO iglesia.integrante(id, estado) VALUES (v_persona_id, 'pendiente');
    END IF;

    INSERT INTO iglesia.consentimiento(integrante_id, politica_id, estado, fecha, medio, responsable_id,
        representante_nombre, representante_tipo_id, representante_documento, representante_relacion,
        representante_telefono, declaracion, solicitud_creada)
    VALUES (v_persona_id, (p_datos->>'politica_id')::bigint, 'aceptado', declaracion_fecha, p_datos->>'medio', actor.id,
        p_datos->>'representante_nombre', representante_tipo, p_datos->>'representante_documento',
        p_datos->>'representante_relacion', p_datos->>'representante_telefono', p_datos->>'declaracion', clock_timestamp())
    RETURNING id INTO siguiente;

    INSERT INTO iglesia.auditoria(actor_id, rol, modulo, accion, entidad, entidad_id, despues, origen, resultado, correlacion)
    VALUES (actor.id, actor.rol, 'integrantes', 'registrar_solicitud_menor', 'integrante', v_persona_id::text,
        jsonb_build_object('solicitud_id', siguiente), 'web', 'exito', gen_random_uuid());
    RETURN siguiente;
END
$$;

CREATE OR REPLACE FUNCTION acceso.listar_solicitudes_menor(
    p_sesion text, p_limite int, p_offset int, p_zona_default text
)
RETURNS TABLE (
    id bigint, integrante_id bigint, nombre text, edad int, representante text,
    representante_relacion text, autorizada timestamptz, ultimo_resultado text
)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog
AS $$
    SELECT c.id, p.id, concat_ws(' ', p.nombres, p.apellidos),
        extract(year FROM age((statement_timestamp() AT TIME ZONE
            coalesce((SELECT zona_horaria FROM iglesia.instancia WHERE id = 1), p_zona_default))::date, p.nacimiento))::int,
        c.representante_nombre, c.representante_relacion, c.fecha,
        (SELECT v.resultado FROM iglesia.validacion_menor v WHERE v.consentimiento_id = c.id ORDER BY v.fecha DESC, v.id DESC LIMIT 1)
    FROM iglesia.integrante i
    JOIN iglesia.persona p ON p.id = i.id
    JOIN LATERAL (
        SELECT x.* FROM iglesia.consentimiento x WHERE x.integrante_id = i.id ORDER BY x.id DESC LIMIT 1
    ) c ON true
    WHERE i.estado = 'pendiente' AND NOT i.tratamiento_restringido
      AND c.estado = 'aceptado' AND c.representante_documento IS NOT NULL
      AND EXISTS (SELECT 1 FROM acceso.sesion_activa(p_sesion) s WHERE s.rol IN ('pastoral', 'operador'))
    ORDER BY c.id DESC LIMIT p_limite OFFSET p_offset
$$;

CREATE OR REPLACE FUNCTION acceso.validar_solicitud_menor(p_sesion text, p_consentimiento bigint, p_datos jsonb)
RETURNS text
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog
AS $$
DECLARE
    actor record;
    solicitud iglesia.consentimiento%ROWTYPE;
    persona bigint;
    resultado text := p_datos->>'resultado';
    evidencia_tipo text := p_datos->>'tipo_evidencia';
BEGIN
    SELECT * INTO actor FROM acceso.actor_operativo(p_sesion, ARRAY['pastoral','operador']);
    IF NOT FOUND THEN RETURN 'denegado'; END IF;
    SELECT c.* INTO solicitud FROM iglesia.consentimiento c WHERE c.id = p_consentimiento;
    IF NOT FOUND THEN RETURN 'inexistente'; END IF;
    SELECT i.id INTO persona FROM iglesia.integrante i
    WHERE i.id = solicitud.integrante_id AND i.estado = 'pendiente' AND NOT i.tratamiento_restringido
    FOR UPDATE;
    IF NOT FOUND OR solicitud.estado <> 'aceptado' OR solicitud.representante_documento IS NULL
        OR p_consentimiento IS DISTINCT FROM (
            SELECT c.id FROM iglesia.consentimiento c WHERE c.integrante_id = persona ORDER BY c.id DESC LIMIT 1
        )
        OR EXISTS (SELECT 1 FROM iglesia.validacion_menor WHERE consentimiento_id = p_consentimiento)
    THEN RETURN 'no_pendiente'; END IF;

    IF resultado = 'aprobado' AND (
        evidencia_tipo IS DISTINCT FROM
            CASE WHEN solicitud.representante_relacion IN ('padre','madre') THEN 'registro_civil'
                 ELSE 'acreditacion_representacion' END
        OR NOT coalesce((p_datos->>'comprobada_representacion')::boolean, false)
        OR NOT coalesce((p_datos->>'comprobada_autorizacion')::boolean, false)
    ) THEN RETURN 'evidencia_incompleta'; END IF;

    INSERT INTO iglesia.validacion_menor(consentimiento_id, responsable_id, resultado, evidencia, tipo_evidencia,
        medio, constancia_escucha, motivo_rechazo, comprobada_representacion, comprobada_autorizacion)
    VALUES (p_consentimiento, actor.id, resultado, p_datos->>'evidencia', evidencia_tipo,
        'presencial', p_datos->>'constancia_escucha', p_datos->>'motivo_rechazo',
        (p_datos->>'comprobada_representacion')::boolean, (p_datos->>'comprobada_autorizacion')::boolean);
    IF resultado = 'aprobado' THEN
        UPDATE iglesia.integrante SET estado = 'activo' WHERE id = persona;
    END IF;
    INSERT INTO iglesia.auditoria(actor_id, rol, modulo, accion, entidad, entidad_id, despues, origen, resultado, correlacion)
    VALUES (actor.id, actor.rol, 'integrantes', 'validar_solicitud_menor', 'integrante', persona::text,
        jsonb_build_object('solicitud_id', p_consentimiento, 'resultado', resultado), 'web', 'exito', gen_random_uuid());
    RETURN 'ok';
END
$$;

CREATE OR REPLACE FUNCTION acceso.revisar_retencion_menores(
    p_sesion text, p_pendientes int, p_rechazados int, p_zona_default text
)
RETURNS TABLE (solicitud_id bigint, integrante_id bigint, vence date, requiere_revision_financiera boolean)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog
AS $$
    WITH zona AS (
        SELECT coalesce((SELECT zona_horaria FROM iglesia.instancia WHERE id = 1), p_zona_default) AS valor
    ), candidatos AS (
        SELECT c.id, i.id AS integrante, (
            CASE WHEN v.resultado = 'rechazado' THEN (v.fecha AT TIME ZONE z.valor)::date + p_rechazados
                 ELSE (coalesce(c.solicitud_creada, i.registrado) AT TIME ZONE z.valor)::date + p_pendientes END
        ) AS vencimiento, (statement_timestamp() AT TIME ZONE z.valor)::date AS hoy
        FROM iglesia.integrante i CROSS JOIN zona z
        JOIN LATERAL (
            SELECT x.* FROM iglesia.consentimiento x WHERE x.integrante_id = i.id ORDER BY x.id DESC LIMIT 1
        ) c ON true
        LEFT JOIN LATERAL (
            SELECT v1.fecha, v1.resultado FROM iglesia.validacion_menor v1
            WHERE v1.consentimiento_id = c.id ORDER BY v1.fecha DESC, v1.id DESC LIMIT 1
        ) v ON true
        WHERE i.estado = 'pendiente' AND c.representante_documento IS NOT NULL
          AND EXISTS (SELECT 1 FROM acceso.sesion_activa(p_sesion) s WHERE s.rol = 'pastoral')
    )
    SELECT c.id, c.integrante, c.vencimiento,
        EXISTS (SELECT 1 FROM iglesia.movimiento m WHERE m.pagador_id = c.integrante OR m.beneficiario_id = c.integrante)
        OR EXISTS (SELECT 1 FROM iglesia.participante p WHERE p.integrante_id = c.integrante)
    FROM candidatos c WHERE c.hoy >= c.vencimiento ORDER BY c.vencimiento, c.id LIMIT 100
$$;

CREATE OR REPLACE FUNCTION acceso.politicas_autorizacion(p_sesion text)
RETURNS TABLE (id bigint, version text, publicada timestamptz)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog
AS $$
    SELECT p.id, p.version, p.publicada FROM iglesia.politica_privacidad p
    WHERE EXISTS (SELECT 1 FROM acceso.sesion_activa(p_sesion) s WHERE s.rol IN ('pastoral', 'operador'))
    ORDER BY p.publicada DESC, p.id DESC
$$;

REVOKE ALL ON FUNCTION acceso.actor_operativo(text, text[]), acceso.documentos_menores(text), acceso.politicas_autorizacion(text),
    acceso.registrar_solicitud_menor(text, jsonb, int, text), acceso.listar_solicitudes_menor(text, int, int, text),
    acceso.validar_solicitud_menor(text, bigint, jsonb), acceso.revisar_retencion_menores(text, int, int, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION acceso.documentos_menores(text), acceso.politicas_autorizacion(text),
    acceso.registrar_solicitud_menor(text, jsonb, int, text), acceso.listar_solicitudes_menor(text, int, int, text),
    acceso.validar_solicitud_menor(text, bigint, jsonb), acceso.revisar_retencion_menores(text, int, int, text) TO abonos_app;
COMMIT;
