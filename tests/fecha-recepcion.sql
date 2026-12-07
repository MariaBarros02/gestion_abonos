BEGIN;
DO $$
DECLARE
    persona_id bigint;
    usuario_id bigint;
    categoria_id bigint;
    recaudo_id bigint;
    medio_id bigint;
    participacion bigint;
    abono_id bigint;
BEGIN
    INSERT INTO iglesia.tipo_documento(nombre) VALUES ('Tipo de prueba histórica') RETURNING id INTO medio_id;
    INSERT INTO iglesia.persona(tipo_documento_id, documento, nombres, apellidos, nacimiento, genero)
    VALUES (medio_id, 'prueba-hora-desconocida', 'Persona', 'Ficticia', '1980-01-01', 'NR') RETURNING id INTO persona_id;
    INSERT INTO iglesia.integrante(id, estado) VALUES (persona_id, 'activo');
    INSERT INTO iglesia.usuario(persona_id, correo, rol, estado)
    VALUES (persona_id, 'historico@example.test', 'operador', 'pendiente') RETURNING id INTO usuario_id;
    INSERT INTO iglesia.categoria(nombre) VALUES ('Histórico') RETURNING id INTO categoria_id;
    INSERT INTO iglesia.recaudo(nombre, categoria_id, modalidad, precio, estado)
    VALUES ('Recaudo de prueba histórica', categoria_id, 'fijo', 80000, 'activo') RETURNING id INTO recaudo_id;
    INSERT INTO iglesia.medio_pago(nombre) VALUES ('Transferencia ficticia') RETURNING id INTO medio_id;
    INSERT INTO iglesia.participante(recaudo_id, integrante_id, estado, compromiso)
    VALUES (recaudo_id, persona_id, 'activo', 80000) RETURNING id INTO participacion;
    INSERT INTO iglesia.movimiento(recaudo_id, participante_id, beneficiario_id, anonimo, registrador_id, medio_id,
        tipo, monto, moneda, fecha_recepcion, zona_recepcion, precision_recepcion, correlacion, origen)
    VALUES (recaudo_id, participacion, persona_id, true, usuario_id, medio_id, 'abono', 80000, 'COP',
        '2020-01-05', 'America/Bogota', 'DATE_ONLY', gen_random_uuid(), 'manual') RETURNING id INTO abono_id;

    IF NOT EXISTS (
        SELECT 1 FROM iglesia.recepcion_caja r WHERE r.movimiento_id = abono_id
        AND r.importe_caja = 80000 AND r.importe_por_conciliar = 80000
        AND r.recepcion_original IS NULL AND r.fecha_recepcion = '2020-01-05' AND r.estado_conciliacion = 'PENDING_REVIEW'
    ) OR NOT EXISTS (
        SELECT 1 FROM iglesia.saldo_participante s WHERE s.id = participacion
        AND s.abonado = 0 AND s.importe_por_conciliar = 80000
    ) THEN RAISE EXCEPTION 'La fecha sola debe reflejar el efectivo sin alterar el compromiso'; END IF;

    BEGIN
        INSERT INTO iglesia.resolucion_recepcion(movimiento_id, motivo, evidencia, responsable_id)
        VALUES (abono_id, 'Justificación ficticia', 'Evidencia ficticia', usuario_id);
        RAISE EXCEPTION 'Operador pudo registrar resolución';
    EXCEPTION WHEN check_violation THEN NULL;
    END;

    BEGIN
        INSERT INTO iglesia.movimiento(recaudo_id, anonimo, registrador_id, medio_id, tipo, monto, moneda,
            fecha_recepcion, precision_recepcion, correlacion, origen)
        VALUES (recaudo_id, true, usuario_id, medio_id, 'abono', 80000, 'COP', CURRENT_DATE + 2,
            'DATE_ONLY', gen_random_uuid(), 'manual');
        RAISE EXCEPTION 'Se aceptó una fecha futura';
    EXCEPTION WHEN check_violation THEN NULL;
    END;

    BEGIN
        INSERT INTO iglesia.movimiento(recaudo_id, anonimo, registrador_id, medio_id, tipo, monto, moneda,
            fecha_recepcion, precision_recepcion, recepcion_original, correlacion, origen)
        VALUES (recaudo_id, true, usuario_id, medio_id, 'abono', 80000, 'COP', '2020-01-05',
            'DATE_ONLY', '2020-01-05 00:00:00+00', gen_random_uuid(), 'manual');
        RAISE EXCEPTION 'Se aceptó mezclar fecha sola y un instante';
    EXCEPTION WHEN check_violation THEN NULL;
    END;

    INSERT INTO iglesia.movimiento(recaudo_id, participante_id, beneficiario_id, anonimo, registrador_id, medio_id,
        tipo, monto, moneda, recepcion_original, efectivo, correlacion, origen)
    VALUES (recaudo_id, participacion, persona_id, true, usuario_id, medio_id, 'abono', 10000, 'COP',
        '2020-01-06 14:30:00+00', '2020-01-06 14:30:00+00', gen_random_uuid(), 'manual');
    IF NOT EXISTS (
        SELECT 1 FROM iglesia.saldo_participante s WHERE s.id = participacion
        AND s.abonado = 10000 AND s.importe_por_conciliar = 80000
    ) THEN RAISE EXCEPTION 'Regresión de abonos con hora conocida'; END IF;
END
$$;
ROLLBACK;
