BEGIN;
SELECT pg_advisory_xact_lock(87102);

ALTER TABLE iglesia.instancia ADD COLUMN IF NOT EXISTS logo_binario bytea;
ALTER TABLE iglesia.instancia ADD COLUMN IF NOT EXISTS logo_mime text;

CREATE OR REPLACE VIEW portal.marca AS
SELECT CASE WHEN logo_binario IS NOT NULL THEN '/api/v1/public/logo' END AS logo_url,
       CASE WHEN colores->>'principal' ~ '^#[0-9a-fA-F]{6}$' THEN colores->>'principal' END AS color_principal,
       CASE WHEN colores->>'secundario' ~ '^#[0-9a-fA-F]{6}$' THEN colores->>'secundario' END AS color_secundario
FROM iglesia.instancia WHERE id = 1;

CREATE OR REPLACE VIEW portal.logo AS
SELECT logo_binario AS contenido, logo_mime AS mime FROM iglesia.instancia
WHERE id = 1 AND logo_binario IS NOT NULL AND logo_mime IN ('image/png', 'image/jpeg', 'image/webp');
REVOKE ALL ON portal.marca, portal.logo FROM PUBLIC;
GRANT SELECT ON portal.marca, portal.logo TO abonos_app;

CREATE OR REPLACE FUNCTION acceso.guardar_institucion(
    p_sesion text, p_nombre text, p_contacto jsonb, p_horarios jsonb, p_colores jsonb
)
RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog
AS $$
DECLARE
    actor record;
    anterior jsonb;
    siguiente jsonb;
BEGIN
    SELECT * INTO actor FROM acceso.actor_operativo(p_sesion, ARRAY['pastoral']);
    IF NOT FOUND THEN RETURN false; END IF;
    PERFORM pg_advisory_xact_lock(87104);
    SELECT jsonb_build_object('nombre', nombre, 'contacto', contacto, 'horarios', horarios, 'colores', colores)
        INTO anterior FROM iglesia.instancia WHERE id = 1;
    INSERT INTO iglesia.instancia(id, nombre, pais, moneda, zona_horaria, locale, contacto, horarios, colores)
    VALUES (1, p_nombre, 'CO', 'COP', 'America/Bogota', 'es-CO', p_contacto, p_horarios, p_colores)
    ON CONFLICT (id) DO UPDATE SET nombre = excluded.nombre,
        contacto = coalesce(instancia.contacto, '{}'::jsonb) || excluded.contacto, horarios = excluded.horarios,
        colores = coalesce(instancia.colores, '{}'::jsonb) || excluded.colores
    RETURNING jsonb_build_object('nombre', nombre, 'contacto', contacto, 'horarios', horarios, 'colores', colores)
        INTO siguiente;
    IF anterior IS DISTINCT FROM siguiente THEN
        INSERT INTO iglesia.auditoria(actor_id, rol, modulo, accion, entidad, entidad_id, antes, despues, origen, resultado, correlacion)
        VALUES (actor.id, actor.rol, 'configuracion', 'configurar_institucion', 'instancia', '1',
            anterior, siguiente, 'web', 'exito', gen_random_uuid());
    END IF;
    RETURN true;
END
$$;

CREATE OR REPLACE FUNCTION acceso.guardar_logo(p_sesion text, p_mime text, p_contenido bytea)
RETURNS text
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog
AS $$
DECLARE
    actor record;
    anterior integer;
BEGIN
    SELECT * INTO actor FROM acceso.actor_operativo(p_sesion, ARRAY['pastoral']);
    IF NOT FOUND THEN RETURN 'denegado'; END IF;
    SELECT octet_length(logo_binario) INTO anterior FROM iglesia.instancia WHERE id = 1 FOR UPDATE;
    IF NOT FOUND THEN RETURN 'sin_instancia'; END IF;
    UPDATE iglesia.instancia SET logo_mime = p_mime, logo_binario = p_contenido WHERE id = 1;
    INSERT INTO iglesia.auditoria(actor_id, rol, modulo, accion, entidad, entidad_id, antes, despues, origen, resultado, correlacion)
    VALUES (actor.id, actor.rol, 'configuracion', 'guardar_logo', 'instancia', '1',
        jsonb_build_object('bytes', anterior), jsonb_build_object('bytes', octet_length(p_contenido)),
        'web', 'exito', gen_random_uuid());
    RETURN 'ok';
END
$$;

REVOKE ALL ON FUNCTION acceso.guardar_institucion(text, text, jsonb, jsonb, jsonb), acceso.guardar_logo(text, text, bytea) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION acceso.guardar_institucion(text, text, jsonb, jsonb, jsonb), acceso.guardar_logo(text, text, bytea) TO abonos_app;
COMMIT;
