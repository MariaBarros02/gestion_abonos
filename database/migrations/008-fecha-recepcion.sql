BEGIN;
SELECT pg_advisory_xact_lock(87102);

ALTER TABLE iglesia.movimiento
    ADD COLUMN IF NOT EXISTS fecha_recepcion date,
    ADD COLUMN IF NOT EXISTS zona_recepcion text,
    ADD COLUMN IF NOT EXISTS precision_recepcion text NOT NULL DEFAULT 'EXACT',
    ALTER COLUMN recepcion_original DROP NOT NULL,
    ALTER COLUMN efectivo DROP NOT NULL;

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint
        WHERE conrelid = 'iglesia.movimiento'::regclass AND conname = 'movimiento_precision_recepcion'
    ) THEN
        ALTER TABLE iglesia.movimiento ADD CONSTRAINT movimiento_precision_recepcion CHECK (
            (precision_recepcion = 'EXACT' AND recepcion_original IS NOT NULL AND efectivo IS NOT NULL)
            OR (precision_recepcion = 'DATE_ONLY' AND fecha_recepcion IS NOT NULL AND zona_recepcion IS NOT NULL
                AND recepcion_original IS NULL AND tipo = 'abono' AND efectivo IS NULL)
        );
    END IF;
END
$$;

CREATE OR REPLACE FUNCTION iglesia.fijar_fecha_recepcion()
RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog AS $$
DECLARE
    zona text;
    fecha_exacta date;
BEGIN
    SELECT i.zona_horaria INTO zona FROM iglesia.instancia i WHERE i.id = 1;
    NEW.zona_recepcion := coalesce(zona, NEW.zona_recepcion, 'UTC');
    IF NEW.precision_recepcion = 'EXACT' AND NEW.recepcion_original IS NOT NULL THEN
        fecha_exacta := (NEW.recepcion_original AT TIME ZONE NEW.zona_recepcion)::date;
        IF NEW.fecha_recepcion IS NOT NULL AND NEW.fecha_recepcion <> fecha_exacta THEN
            RAISE EXCEPTION 'La fecha de recepción no coincide con el instante registrado' USING ERRCODE='23514';
        END IF;
        NEW.fecha_recepcion := fecha_exacta;
    END IF;
    IF NEW.fecha_recepcion > (NEW.registrado AT TIME ZONE NEW.zona_recepcion)::date THEN
        RAISE EXCEPTION 'La fecha de recepción no puede ser futura' USING ERRCODE='23514';
    END IF;
    RETURN NEW;
END
$$;

CREATE OR REPLACE TRIGGER movimiento_fijar_fecha_recepcion
BEFORE INSERT ON iglesia.movimiento
FOR EACH ROW EXECUTE FUNCTION iglesia.fijar_fecha_recepcion();

CREATE TABLE IF NOT EXISTS iglesia.resolucion_recepcion (
    movimiento_id bigint PRIMARY KEY REFERENCES iglesia.movimiento (id),
    version_precio_id bigint REFERENCES iglesia.etapa_version (id),
    motivo text NOT NULL CHECK (btrim(motivo) <> ''),
    evidencia text NOT NULL CHECK (btrim(evidencia) <> ''),
    responsable_id bigint NOT NULL REFERENCES iglesia.usuario (id),
    resuelta timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE OR REPLACE FUNCTION iglesia.validar_resolucion_recepcion()
RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog AS $$
DECLARE
    abono iglesia.movimiento%ROWTYPE;
    version iglesia.etapa_version%ROWTYPE;
    ventana tstzrange;
BEGIN
    SELECT m.* INTO abono FROM iglesia.movimiento m WHERE m.id = NEW.movimiento_id;
    IF NOT FOUND OR abono.precision_recepcion <> 'DATE_ONLY' OR NOT EXISTS (
        SELECT 1 FROM iglesia.usuario u WHERE u.id = NEW.responsable_id AND u.estado = 'activo' AND u.rol = 'pastoral'
    ) THEN
        RAISE EXCEPTION 'La resolución requiere una recepción sin hora y un responsable pastoral activo'
        USING ERRCODE='23514';
    END IF;
    IF NEW.version_precio_id IS NOT NULL THEN
        SELECT v.* INTO version FROM iglesia.etapa_version v WHERE v.id = NEW.version_precio_id;
        ventana := tstzrange(abono.fecha_recepcion::timestamp AT TIME ZONE abono.zona_recepcion,
            (abono.fecha_recepcion + 1)::timestamp AT TIME ZONE abono.zona_recepcion, '[)');
        IF NOT FOUND OR version.recaudo_id <> abono.recaudo_id
           OR NOT (version.periodo && version.version_vigencia AND (version.periodo * version.version_vigencia) && ventana) THEN
            RAISE EXCEPTION 'La versión de precio debe corresponder al recaudo y a la fecha de recepción'
            USING ERRCODE='23514';
        END IF;
    END IF;
    RETURN NEW;
END
$$;

CREATE OR REPLACE TRIGGER recepcion_validar_resolucion
BEFORE INSERT ON iglesia.resolucion_recepcion
FOR EACH ROW EXECUTE FUNCTION iglesia.validar_resolucion_recepcion();

CREATE OR REPLACE TRIGGER recepcion_resolucion_inmutable
BEFORE UPDATE OR DELETE ON iglesia.resolucion_recepcion
FOR EACH ROW EXECUTE FUNCTION iglesia.impedir_mutacion();

-- La fecha inferida para filas anteriores se usa solo como fecha de reporte.
CREATE OR REPLACE VIEW iglesia.recepcion_caja AS
SELECT m.id AS movimiento_id, m.recaudo_id, m.moneda,
    coalesce(m.fecha_recepcion, (m.recepcion_original AT TIME ZONE coalesce(
        (SELECT i.zona_horaria FROM iglesia.instancia i WHERE i.id = 1), 'UTC'
    ))::date) AS fecha_recepcion,
    m.recepcion_original, m.precision_recepcion, m.registrado,
    CASE WHEN m.tipo = 'abono' THEN m.monto
         WHEN m.tipo IN ('anulacion','devolucion') THEN -m.monto ELSE 0 END AS importe_caja,
    CASE WHEN m.precision_recepcion = 'DATE_ONLY' THEN m.monto ELSE 0 END AS importe_por_conciliar,
    CASE WHEN m.precision_recepcion = 'DATE_ONLY' THEN 'PENDING_REVIEW' ELSE 'RESOLVED' END AS estado_conciliacion,
    r.version_precio_id, r.resuelta AS evidencia_resuelta
FROM iglesia.movimiento m
LEFT JOIN iglesia.resolucion_recepcion r ON r.movimiento_id = m.id;

-- Hasta que el motor financiero reconstruya el compromiso, la recepción con hora
-- desconocida aparece en caja pero no se aplica al saldo ni a la adquisición de cupos.
CREATE OR REPLACE VIEW iglesia.saldo_participante AS
WITH totales AS (
    SELECT p.id, p.recaudo_id, p.integrante_id, p.estado, p.compromiso, p.precio_adquirido,
        coalesce(sum(CASE WHEN m.tipo IN ('abono','traslado_entrada') THEN m.monto ELSE -m.monto END)
            FILTER (WHERE m.precision_recepcion = 'EXACT'), 0) AS abonado,
        coalesce(sum(m.monto) FILTER (WHERE m.precision_recepcion = 'DATE_ONLY'), 0) AS importe_por_conciliar
    FROM iglesia.participante p LEFT JOIN iglesia.movimiento m ON m.participante_id = p.id
    GROUP BY p.id
)
SELECT id, recaudo_id, integrante_id, estado, compromiso, precio_adquirido, abonado,
    CASE WHEN compromiso IS NULL THEN 0 ELSE greatest(0, CASE WHEN estado = 'cancelado' THEN 0 ELSE compromiso END - abonado) END AS pendiente,
    CASE WHEN compromiso IS NULL OR estado = 'cancelado' THEN 0 ELSE greatest(0, abonado - compromiso) END AS excedente,
    importe_por_conciliar
FROM totales;
COMMIT;
