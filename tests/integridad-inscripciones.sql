BEGIN;

DO $$
DECLARE
    pastoral iglesia.usuario%ROWTYPE;
    destino_evento iglesia.evento%ROWTYPE;
    otro_evento bigint;
    otro_recaudo bigint;
    politica bigint;
    codigo_ajeno bigint;
    inscripcion bigint;
BEGIN
    SELECT * INTO STRICT pastoral FROM iglesia.usuario WHERE rol = 'pastoral';
    SELECT * INTO STRICT destino_evento FROM iglesia.evento WHERE nombre = 'Jornada abierta';
    SELECT id INTO STRICT otro_evento FROM iglesia.evento WHERE nombre = 'Encuentro comunitario';
    SELECT id INTO STRICT otro_recaudo FROM iglesia.recaudo WHERE nombre = 'Campaña publicada';

    INSERT INTO iglesia.integrante (id, estado) VALUES (pastoral.persona_id, 'activo');
    INSERT INTO iglesia.politica_reserva (evento_id, modalidad)
    VALUES (destino_evento.id, 'inmediata') RETURNING id INTO politica;
    INSERT INTO iglesia.codigo (evento_id, hash_codigo, inicio, fin, creador_id)
    VALUES (otro_evento, 'codigo-ficticio', now(), now() + interval '1 hour', pastoral.id)
    RETURNING id INTO codigo_ajeno;

    BEGIN
        INSERT INTO iglesia.inscripcion (evento_id, integrante_id, politica_id, codigo_id, estado, cupo)
        VALUES (destino_evento.id, pastoral.persona_id, politica, codigo_ajeno, 'activa', 'sin_asegurar');
        RAISE EXCEPTION 'El código de otro evento fue aceptado';
    EXCEPTION WHEN foreign_key_violation THEN
        NULL;
    END;

    INSERT INTO iglesia.inscripcion (evento_id, integrante_id, politica_id, estado, cupo)
    VALUES (destino_evento.id, pastoral.persona_id, politica, 'activa', 'sin_asegurar') RETURNING id INTO inscripcion;

    BEGIN
        INSERT INTO iglesia.participante (recaudo_id, integrante_id, inscripcion_id, estado)
        VALUES (otro_recaudo, pastoral.persona_id, inscripcion, 'activo');
        RAISE EXCEPTION 'El participante de otro recaudo fue aceptado';
    EXCEPTION WHEN check_violation THEN
        NULL;
    END;

    INSERT INTO iglesia.participante (recaudo_id, integrante_id, inscripcion_id, estado)
    VALUES (destino_evento.recaudo_id, pastoral.persona_id, inscripcion, 'activo');
    BEGIN
        UPDATE iglesia.evento SET recaudo_id = otro_recaudo WHERE id = destino_evento.id;
        RAISE EXCEPTION 'El evento pudo desvincular su recaudo con participantes';
    EXCEPTION WHEN check_violation THEN
        NULL;
    END;
END
$$;

ROLLBACK;
