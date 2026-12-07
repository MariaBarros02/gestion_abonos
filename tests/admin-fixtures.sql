INSERT INTO iglesia.tipo_documento(nombre) VALUES ('Documento de prueba');

WITH personas AS (
    INSERT INTO iglesia.persona(tipo_documento_id, documento, nombres, apellidos, nacimiento, genero)
    SELECT tipo.id, 'prueba-' || nombres, nombres, 'Ejemplo', '1985-01-01'::date, 'NR'
    FROM iglesia.tipo_documento tipo CROSS JOIN (VALUES ('pastoral'), ('operador'), ('tecnico')) AS roles(nombres)
    RETURNING id, nombres
)
INSERT INTO iglesia.usuario(persona_id, correo, hash_clave, rol, estado)
SELECT id, nombres || '@example.test', :'prueba_hash', nombres, 'activo' FROM personas;
