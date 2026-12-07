BEGIN;
SELECT pg_advisory_xact_lock(87102);

CREATE OR REPLACE FUNCTION acceso.listar_integrantes(
    p_sesion text, p_filtros jsonb, p_limite int, p_offset int, p_zona text, p_exportacion boolean
)
RETURNS TABLE (
    id bigint, documento text, tipo_documento_id bigint, tipo_documento text, nombres text, apellidos text,
    nacimiento date, edad int, genero text, telefono text, correo text, ingreso date, registrado timestamptz,
    estado text, ministerio_ids bigint[], ministerios text[]
)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog
AS $$
    SELECT p.id, p.documento, p.tipo_documento_id, d.nombre, p.nombres, p.apellidos, p.nacimiento,
        a.edad, p.genero, p.telefono, p.correo, i.ingreso, i.registrado, i.estado,
        ARRAY(SELECT x.ministerio_id FROM iglesia.integrante_ministerio x WHERE x.integrante_id = i.id ORDER BY 1),
        ARRAY(SELECT m.nombre FROM iglesia.integrante_ministerio x JOIN iglesia.ministerio m ON m.id = x.ministerio_id
              WHERE x.integrante_id = i.id ORDER BY m.nombre, m.id)
    FROM iglesia.integrante i JOIN iglesia.persona p ON p.id = i.id
    JOIN iglesia.tipo_documento d ON d.id = p.tipo_documento_id
    CROSS JOIN LATERAL (SELECT extract(year FROM age((statement_timestamp() AT TIME ZONE
        coalesce((SELECT zona_horaria FROM iglesia.instancia WHERE id = 1), p_zona))::date, p.nacimiento))::int AS edad) a
    WHERE EXISTS (SELECT 1 FROM acceso.sesion_activa(p_sesion) s
                  WHERE s.rol = 'pastoral' OR (NOT p_exportacion AND s.rol = 'operador'))
      AND NOT i.tratamiento_restringido
      AND (NOT p_exportacion OR i.estado <> 'pendiente')
      AND (p_filtros->>'q' IS NULL OR strpos(lower(concat_ws(' ', p.nombres, p.apellidos, p.documento)), lower(p_filtros->>'q')) > 0)
      AND (p_filtros->>'mes' IS NULL OR extract(month FROM p.nacimiento) = (p_filtros->>'mes')::integer)
      AND (p_filtros->>'edad_min' IS NULL OR a.edad >= (p_filtros->>'edad_min')::integer)
      AND (p_filtros->>'edad_max' IS NULL OR a.edad <= (p_filtros->>'edad_max')::integer)
      AND (p_filtros->>'genero' IS NULL OR p.genero = p_filtros->>'genero')
      AND (p_filtros->>'estado' IS NULL OR i.estado = p_filtros->>'estado')
      AND (p_filtros->>'ministerio' IS NULL OR EXISTS (SELECT 1 FROM iglesia.integrante_ministerio x
            WHERE x.integrante_id = i.id AND x.ministerio_id = (p_filtros->>'ministerio')::bigint))
    ORDER BY p.apellidos, p.nombres, p.id LIMIT p_limite OFFSET p_offset
$$;

CREATE OR REPLACE FUNCTION acceso.catalogos_integrantes(p_sesion text)
RETURNS TABLE (tipo text, id bigint, nombre text, activo boolean)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog
AS $$
    WITH autorizado AS (SELECT 1 FROM acceso.sesion_activa(p_sesion) s WHERE s.rol IN ('pastoral', 'operador'))
    SELECT 'documento' AS tipo, d.id, d.nombre, d.activo FROM iglesia.tipo_documento d CROSS JOIN autorizado
    UNION ALL
    SELECT 'ministerio', m.id, m.nombre, m.activo FROM iglesia.ministerio m CROSS JOIN autorizado
    ORDER BY tipo, nombre, id
$$;

CREATE OR REPLACE FUNCTION acceso.guardar_integrante(
    p_sesion text, p_id bigint, p_datos jsonb, p_mayoria int, p_zona text
)
RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog
AS $$
DECLARE
    actor record;
    actual record;
    miembro bigint := p_id;
    tipo_anterior bigint;
    documento_tipo bigint := (p_datos->>'tipo_documento_id')::bigint;
    fecha_nacimiento date := (p_datos->>'nacimiento')::date;
    fecha_ingreso date := (p_datos->>'ingreso')::date;
    ministerios bigint[] := ARRAY(SELECT value::bigint FROM jsonb_array_elements_text(p_datos->'ministerio_ids'));
    dia date;
    vigente bigint;
    nueva_edad int;
BEGIN
    SELECT * INTO actor FROM acceso.actor_operativo(p_sesion, ARRAY['pastoral','operador']);
    IF NOT FOUND THEN RETURN NULL; END IF;

    dia := (clock_timestamp() AT TIME ZONE coalesce((SELECT zona_horaria FROM iglesia.instancia WHERE id = 1), p_zona))::date;
    nueva_edad := extract(year FROM age(dia, fecha_nacimiento))::int;
    IF fecha_nacimiento > dia OR fecha_ingreso > dia OR fecha_ingreso < fecha_nacimiento THEN RETURN -1; END IF;

    IF p_id IS NULL THEN
        IF nueva_edad < p_mayoria THEN RETURN -2; END IF;
        SELECT id INTO vigente FROM iglesia.politica_privacidad WHERE publicada <= clock_timestamp()
        ORDER BY publicada DESC, id DESC LIMIT 1;
        IF vigente IS NULL OR vigente IS DISTINCT FROM (p_datos->>'politica_id')::bigint THEN RETURN -6; END IF;
    ELSE
        SELECT p.tipo_documento_id, p.nacimiento, i.estado, i.tratamiento_restringido INTO actual
        FROM iglesia.persona p JOIN iglesia.integrante i ON i.id = p.id WHERE i.id = p_id FOR UPDATE OF p, i;
        IF NOT FOUND OR actual.tratamiento_restringido THEN RETURN -3; END IF;
        tipo_anterior := actual.tipo_documento_id;
        IF actual.estado = 'pendiente'
            OR (nueva_edad < p_mayoria AND fecha_nacimiento <> actual.nacimiento) THEN RETURN -2; END IF;
    END IF;

    IF NOT EXISTS (SELECT 1 FROM iglesia.tipo_documento WHERE id = documento_tipo
                   AND (activo OR id = tipo_anterior)) THEN RETURN -4; END IF;
    IF EXISTS (SELECT 1 FROM unnest(ministerios) elegido
               WHERE NOT EXISTS (SELECT 1 FROM iglesia.ministerio m WHERE m.id = elegido
                  AND (m.activo OR EXISTS (SELECT 1 FROM iglesia.integrante_ministerio x
                                          WHERE x.integrante_id = p_id AND x.ministerio_id = elegido)))) THEN RETURN -4; END IF;
    BEGIN
        IF p_id IS NULL THEN
            INSERT INTO iglesia.persona(tipo_documento_id, documento, nombres, apellidos, nacimiento, genero, telefono, correo)
            VALUES (documento_tipo, p_datos->>'documento', p_datos->>'nombres', p_datos->>'apellidos', fecha_nacimiento,
                p_datos->>'genero', p_datos->>'telefono', p_datos->>'correo') RETURNING id INTO miembro;
            INSERT INTO iglesia.integrante(id, estado, ingreso) VALUES (miembro, 'activo', fecha_ingreso);
            INSERT INTO iglesia.consentimiento(integrante_id, politica_id, estado, medio, responsable_id)
            VALUES (miembro, vigente, 'aceptado', p_datos->>'medio', actor.id);
        ELSE
            UPDATE iglesia.persona SET tipo_documento_id = documento_tipo, documento = p_datos->>'documento',
                nombres = p_datos->>'nombres', apellidos = p_datos->>'apellidos', nacimiento = fecha_nacimiento,
                genero = p_datos->>'genero', telefono = p_datos->>'telefono', correo = p_datos->>'correo'
            WHERE id = miembro;
            UPDATE iglesia.integrante SET ingreso = fecha_ingreso WHERE id = miembro;
        END IF;
    EXCEPTION WHEN unique_violation THEN RETURN -5;
    END;

    DELETE FROM iglesia.integrante_ministerio WHERE integrante_id = miembro AND NOT (ministerio_id = ANY(ministerios));
    INSERT INTO iglesia.integrante_ministerio(integrante_id, ministerio_id)
        SELECT miembro, elegido FROM unnest(ministerios) elegido ON CONFLICT DO NOTHING;
    INSERT INTO iglesia.auditoria(actor_id, rol, modulo, accion, entidad, entidad_id, origen, resultado, correlacion)
    VALUES (actor.id, actor.rol, 'integrantes', CASE WHEN p_id IS NULL THEN 'registrar_integrante' ELSE 'editar_integrante' END,
        'integrante', miembro::text, 'web', 'exito', gen_random_uuid());
    RETURN miembro;
END
$$;

CREATE OR REPLACE FUNCTION acceso.estado_integrante(p_sesion text, p_id bigint, p_estado text, p_motivo text)
RETURNS text
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog
AS $$
DECLARE
    actor record;
    actual iglesia.integrante%ROWTYPE;
BEGIN
    SELECT * INTO actor FROM acceso.actor_operativo(p_sesion, ARRAY['pastoral','operador']);
    IF NOT FOUND THEN RETURN 'denegado'; END IF;
    SELECT * INTO actual FROM iglesia.integrante WHERE id = p_id AND NOT tratamiento_restringido FOR UPDATE;
    IF NOT FOUND THEN RETURN 'no_encontrado'; END IF;
    IF actual.estado = p_estado THEN RETURN 'ok'; END IF;
    IF p_estado NOT IN ('activo','inactivo','retirado','archivado') OR actual.estado = 'pendiente'
       OR (actual.estado = 'archivado' AND p_estado <> 'activo') THEN RETURN 'estado_no_permitido'; END IF;
    IF p_estado = 'activo' AND actor.rol <> 'pastoral' THEN RETURN 'denegado'; END IF;
    UPDATE iglesia.integrante SET estado = p_estado WHERE id = p_id;
    IF p_estado <> 'activo' THEN
        UPDATE iglesia.sesion SET revocada = clock_timestamp() WHERE integrante_id = p_id AND revocada IS NULL;
    END IF;
    INSERT INTO iglesia.auditoria(actor_id, rol, modulo, accion, entidad, entidad_id, antes, despues, motivo, origen, resultado, correlacion)
    VALUES (actor.id, actor.rol, 'integrantes', 'cambiar_estado_integrante', 'integrante', p_id::text,
        jsonb_build_object('estado', actual.estado), jsonb_build_object('estado', p_estado), p_motivo,
        'web', 'exito', gen_random_uuid());
    RETURN 'ok';
END
$$;

CREATE OR REPLACE FUNCTION acceso.retirar_consentimiento(p_sesion text, p_id bigint, p_medio text, p_motivo text)
RETURNS text
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog
AS $$
DECLARE
    actor record;
    actual iglesia.integrante%ROWTYPE;
    politica bigint;
BEGIN
    SELECT * INTO actor FROM acceso.actor_operativo(p_sesion, ARRAY['pastoral']);
    IF NOT FOUND THEN RETURN 'denegado'; END IF;
    SELECT * INTO actual FROM iglesia.integrante WHERE id = p_id FOR UPDATE;
    IF NOT FOUND THEN RETURN 'no_encontrado'; END IF;
    IF actual.tratamiento_restringido THEN RETURN 'ok'; END IF;
    SELECT politica_id INTO politica FROM iglesia.consentimiento
        WHERE integrante_id = p_id AND estado = 'aceptado' ORDER BY id DESC LIMIT 1;
    IF NOT FOUND THEN RETURN 'sin_consentimiento'; END IF;
    UPDATE iglesia.integrante SET tratamiento_restringido = true, estado = 'retirado' WHERE id = p_id;
    INSERT INTO iglesia.consentimiento(integrante_id, politica_id, estado, medio, responsable_id)
    VALUES (p_id, politica, 'retirado', p_medio, actor.id);
    UPDATE iglesia.sesion SET revocada = clock_timestamp() WHERE integrante_id = p_id AND revocada IS NULL;
    INSERT INTO iglesia.auditoria(actor_id, rol, modulo, accion, entidad, entidad_id, motivo, origen, resultado, correlacion)
    VALUES (actor.id, actor.rol, 'integrantes', 'retirar_consentimiento', 'integrante', p_id::text,
        p_motivo, 'web', 'exito', gen_random_uuid());
    RETURN 'ok';
END
$$;

REVOKE ALL ON FUNCTION acceso.listar_integrantes(text, jsonb, int, int, text, boolean),
    acceso.catalogos_integrantes(text), acceso.guardar_integrante(text, bigint, jsonb, int, text),
    acceso.estado_integrante(text, bigint, text, text), acceso.retirar_consentimiento(text, bigint, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION acceso.listar_integrantes(text, jsonb, int, int, text, boolean),
    acceso.catalogos_integrantes(text), acceso.guardar_integrante(text, bigint, jsonb, int, text),
    acceso.estado_integrante(text, bigint, text, text), acceso.retirar_consentimiento(text, bigint, text, text) TO abonos_app;
COMMIT;
