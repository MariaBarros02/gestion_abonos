BEGIN;
SELECT pg_advisory_xact_lock(87102);

CREATE OR REPLACE VIEW portal.politica_privacidad AS
SELECT version, contenido, publicada
FROM iglesia.politica_privacidad
ORDER BY publicada DESC, id DESC
LIMIT 1;
GRANT SELECT ON portal.politica_privacidad TO abonos_app;

CREATE OR REPLACE FUNCTION acceso.listar_politicas(p_hash_token text, p_limite int, p_offset int)
RETURNS TABLE (id bigint, version text, contenido text, publicada timestamptz, autor_id bigint)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog
AS $$
    SELECT p.id, p.version, p.contenido, p.publicada, p.autor_id
    FROM iglesia.politica_privacidad p
    WHERE EXISTS (SELECT 1 FROM acceso.sesion_activa(p_hash_token) s WHERE s.rol = 'pastoral')
    ORDER BY p.publicada DESC, p.id DESC
    LIMIT p_limite OFFSET p_offset
$$;

CREATE OR REPLACE FUNCTION acceso.publicar_politica(p_hash_token text, p_version text, p_contenido text)
RETURNS text
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog
AS $$
DECLARE
    actor bigint;
    anterior text;
    nueva bigint;
BEGIN
    SELECT u.id INTO actor FROM iglesia.usuario u
    JOIN iglesia.sesion s ON s.usuario_id = u.id
    WHERE s.hash_token = p_hash_token AND s.revocada IS NULL AND s.vence > clock_timestamp()
      AND u.rol = 'pastoral' AND u.estado = 'activo'
    FOR SHARE OF u, s;
    IF NOT FOUND THEN
        RETURN 'denegado';
    END IF;
    PERFORM pg_advisory_xact_lock(87103);
    SELECT version INTO anterior FROM iglesia.politica_privacidad ORDER BY publicada DESC, id DESC LIMIT 1;
    INSERT INTO iglesia.politica_privacidad(version, contenido, publicada, autor_id)
    VALUES (p_version, p_contenido, clock_timestamp(), actor)
    ON CONFLICT (version) DO NOTHING
    RETURNING id INTO nueva;
    IF nueva IS NULL THEN
        RETURN 'version_existente';
    END IF;
    INSERT INTO iglesia.auditoria(actor_id, rol, modulo, accion, entidad, entidad_id, antes, despues, origen, resultado, correlacion)
    VALUES (actor, 'pastoral', 'configuracion', 'publicar_politica', 'politica_privacidad', nueva::text,
        CASE WHEN anterior IS NOT NULL THEN jsonb_build_object('version', anterior) END,
        jsonb_build_object('version', p_version), 'web', 'exito', gen_random_uuid());
    RETURN 'ok';
END
$$;

REVOKE ALL ON FUNCTION acceso.listar_politicas(text, int, int), acceso.publicar_politica(text, text, text)
FROM PUBLIC;
GRANT EXECUTE ON FUNCTION acceso.listar_politicas(text, int, int), acceso.publicar_politica(text, text, text)
TO abonos_app;
COMMIT;
