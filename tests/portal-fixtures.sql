INSERT INTO iglesia.instancia (id, nombre, pais, moneda, zona_horaria, locale, contacto, horarios)
VALUES (1, 'Iglesia de pruebas', 'CO', 'COP', 'America/Bogota', 'es-CO',
        '{"correo":"portal@example.test","telefono":"555 0100","privado":"NO-PUBLICAR"}',
        '[{"texto":"Domingo, 9:00 a. m.","privado":"NO-PUBLICAR"}]');

INSERT INTO iglesia.categoria (nombre) VALUES ('Campañas');

INSERT INTO iglesia.recaudo (nombre, categoria_id, modalidad, meta, estado, publico, publicado, fin)
SELECT datos.nombre, categoria.id, 'voluntario', 12345.67, datos.estado,
       datos.publico, datos.publicado, datos.fin
FROM iglesia.categoria AS categoria
CROSS JOIN (VALUES
    ('Campaña publicada', 'activo', true, true, NULL::timestamptz),
    ('Campaña privada', 'activo', false, true, NULL),
    ('Campaña en borrador', 'borrador', true, true, NULL),
    ('Campaña sin publicar', 'activo', true, false, NULL),
    ('Campaña vencida', 'activo', true, true, now() - interval '1 day'),
    ('Recaudo de evento privado', 'activo', true, true, NULL)
) AS datos(nombre, estado, publico, publicado, fin)
WHERE categoria.nombre = 'Campañas';

INSERT INTO iglesia.evento
    (nombre, estado, publico, publicado, inicio, fin, inscripcion_inicio, inscripcion_fin, recaudo_id)
SELECT nombre, estado, publico, publicado,
       now() + dias * interval '1 day', now() + (dias + 1) * interval '1 day',
       now() - interval '1 day', now() + interval '1 day',
       CASE WHEN nombre = 'Evento privado' THEN
           (SELECT id FROM iglesia.recaudo WHERE nombre = 'Recaudo de evento privado')
       END
FROM (VALUES
    ('Jornada abierta', 'activo', true, true, 2),
    ('Encuentro comunitario', 'activo', true, true, 3),
    ('Evento privado', 'activo', false, true, 4),
    ('Evento sin publicar', 'activo', true, false, 5),
    ('Evento cancelado', 'cancelado', true, true, 6),
    ('Evento vencido', 'activo', true, true, -3)
) AS datos(nombre, estado, publico, publicado, dias);

WITH recaudo_pago AS (
    INSERT INTO iglesia.recaudo (nombre, categoria_id, modalidad, precio, meta, estado, publico, publicado)
    SELECT 'Recaudo jornada', id, 'fijo', 12500, 12345.67, 'activo', true, true
    FROM iglesia.categoria WHERE nombre = 'Campañas'
    RETURNING id
)
UPDATE iglesia.evento SET recaudo_id = recaudo_pago.id
FROM recaudo_pago WHERE iglesia.evento.nombre = 'Jornada abierta';
