BEGIN;
SELECT pg_advisory_xact_lock(87102);

CREATE OR REPLACE VIEW portal.catalogos_registro AS
SELECT 'documento' AS tipo, id, nombre FROM iglesia.tipo_documento WHERE activo
UNION ALL
SELECT 'ministerio', id, nombre FROM iglesia.ministerio WHERE activo;
CREATE OR REPLACE VIEW portal.politica_registro AS
SELECT id, version FROM iglesia.politica_privacidad
WHERE publicada <= statement_timestamp() ORDER BY publicada DESC, id DESC LIMIT 1;
REVOKE ALL ON portal.catalogos_registro, portal.politica_registro FROM PUBLIC;
GRANT SELECT ON portal.catalogos_registro, portal.politica_registro TO abonos_app;

CREATE OR REPLACE FUNCTION acceso.autorregistrar(p_hash text, p_datos jsonb, p_mayoria int, p_zona text)
RETURNS text
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog
AS $$
DECLARE
    codigo_id bigint;
    miembro bigint;
    dia date;
    nacimiento date := (p_datos->>'nacimiento')::date;
    documento_tipo bigint := (p_datos->>'tipo_documento_id')::bigint;
    ministerios bigint[] := ARRAY(SELECT value::bigint FROM jsonb_array_elements_text(p_datos->'ministerio_ids'));
    vigente bigint;
    es_menor boolean;
    estado text;
    representante_tipo bigint := (p_datos->'representante'->>'tipo_documento_id')::bigint;
BEGIN
    SELECT id INTO codigo_id FROM iglesia.codigo
    WHERE hash_codigo = p_hash AND evento_id IS NULL AND revocado IS NULL
      AND inicio <= clock_timestamp() AND fin > clock_timestamp() AND (limite IS NULL OR usos < limite)
    FOR UPDATE;
    IF NOT FOUND THEN RETURN 'codigo_invalido'; END IF;

    dia := (clock_timestamp() AT TIME ZONE coalesce((SELECT zona_horaria FROM iglesia.instancia WHERE id = 1), p_zona))::date;
    IF nacimiento > dia THEN RETURN 'fecha_invalida'; END IF;
    es_menor := extract(year FROM age(dia, nacimiento)) < p_mayoria;
    IF es_menor AND (representante_tipo IS NULL OR p_datos->'representante'->>'documento' = p_datos->>'documento') THEN
        RETURN 'representante_requerido';
    END IF;
    SELECT id INTO vigente FROM iglesia.politica_privacidad WHERE publicada <= clock_timestamp()
    ORDER BY publicada DESC, id DESC LIMIT 1;
    IF vigente IS NULL OR vigente IS DISTINCT FROM (p_datos->>'politica_id')::bigint THEN RETURN 'politica_actual_requerida'; END IF;
    IF NOT EXISTS (SELECT 1 FROM iglesia.tipo_documento WHERE id = documento_tipo AND activo)
       OR (es_menor AND NOT EXISTS (SELECT 1 FROM iglesia.tipo_documento WHERE id = representante_tipo AND activo))
       OR EXISTS (SELECT 1 FROM unnest(ministerios) elegido
           WHERE NOT EXISTS (SELECT 1 FROM iglesia.ministerio m WHERE m.id = elegido AND m.activo)) THEN
        RETURN 'catalogo_no_disponible';
    END IF;

    INSERT INTO iglesia.persona(tipo_documento_id, documento, nombres, apellidos, nacimiento, genero, telefono, correo)
    VALUES (documento_tipo, p_datos->>'documento', p_datos->>'nombres', p_datos->>'apellidos', nacimiento,
        p_datos->>'genero', p_datos->>'telefono', p_datos->>'correo')
    ON CONFLICT (documento) DO NOTHING RETURNING id INTO miembro;
    IF NOT FOUND THEN RETURN 'registro_no_disponible'; END IF;

    estado := CASE WHEN es_menor THEN 'pendiente' ELSE 'activo' END;
    INSERT INTO iglesia.integrante(id, estado) VALUES (miembro, estado);
    INSERT INTO iglesia.integrante_ministerio(integrante_id, ministerio_id)
        SELECT miembro, elegido FROM unnest(ministerios) elegido ON CONFLICT DO NOTHING;
    IF es_menor THEN
        INSERT INTO iglesia.consentimiento(integrante_id, politica_id, estado, medio,
            representante_nombre, representante_tipo_id, representante_documento, representante_relacion,
            representante_telefono, declaracion, solicitud_creada)
        VALUES (miembro, vigente, 'aceptado', 'digital', p_datos->'representante'->>'nombre', representante_tipo,
            p_datos->'representante'->>'documento', p_datos->'representante'->>'relacion',
            p_datos->'representante'->>'telefono', p_datos->'representante'->>'declaracion', clock_timestamp());
    ELSE
        INSERT INTO iglesia.consentimiento(integrante_id, politica_id, estado, medio)
        VALUES (miembro, vigente, 'aceptado', 'digital');
    END IF;
    UPDATE iglesia.codigo SET usos = usos + 1 WHERE id = codigo_id;
    INSERT INTO iglesia.codigo_uso(codigo_id, integrante_id) VALUES (codigo_id, miembro);
    INSERT INTO iglesia.auditoria(rol, modulo, accion, entidad, entidad_id, despues, origen, resultado, correlacion)
    VALUES ('publico', 'integrantes', 'autorregistrar', 'integrante', miembro::text,
        jsonb_build_object('codigo_id', codigo_id, 'estado', estado), 'web', 'exito', gen_random_uuid());
    RETURN estado;
END
$$;

REVOKE ALL ON FUNCTION acceso.autorregistrar(text, jsonb, int, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION acceso.autorregistrar(text, jsonb, int, text) TO abonos_app;
COMMIT;
