BEGIN;
SELECT pg_advisory_xact_lock(87102);

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint
        WHERE conrelid = 'iglesia.codigo'::regclass AND conname = 'codigo_id_evento_unico'
    ) THEN
        ALTER TABLE iglesia.codigo ADD CONSTRAINT codigo_id_evento_unico UNIQUE (id, evento_id);
    END IF;
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint
        WHERE conrelid = 'iglesia.inscripcion'::regclass AND conname = 'inscripcion_codigo_evento'
    ) THEN
        ALTER TABLE iglesia.inscripcion ADD CONSTRAINT inscripcion_codigo_evento
        FOREIGN KEY (codigo_id, evento_id) REFERENCES iglesia.codigo (id, evento_id);
    END IF;
END
$$;

CREATE OR REPLACE FUNCTION iglesia.verificar_participante_inscrito()
RETURNS trigger
LANGUAGE plpgsql SET search_path = pg_catalog
AS $$
DECLARE
    evento_vinculado bigint;
    recaudo_vinculado bigint;
    registro iglesia.inscripcion%ROWTYPE;
BEGIN
    IF NEW.inscripcion_id IS NULL THEN
        RETURN NEW;
    END IF;
    SELECT i.evento_id INTO evento_vinculado FROM iglesia.inscripcion i WHERE i.id = NEW.inscripcion_id;
    SELECT e.recaudo_id INTO recaudo_vinculado FROM iglesia.evento e WHERE e.id = evento_vinculado FOR SHARE;
    SELECT i.* INTO registro FROM iglesia.inscripcion i WHERE i.id = NEW.inscripcion_id FOR SHARE;
    IF NOT FOUND OR registro.evento_id IS DISTINCT FROM evento_vinculado
       OR registro.integrante_id IS DISTINCT FROM NEW.integrante_id
       OR recaudo_vinculado IS DISTINCT FROM NEW.recaudo_id THEN
        RAISE EXCEPTION 'Participante incompatible con la inscripción'
            USING ERRCODE = '23514', CONSTRAINT = 'participante_inscripcion_consistente';
    END IF;
    RETURN NEW;
END
$$;

CREATE OR REPLACE TRIGGER participante_inscripcion_consistente
BEFORE INSERT OR UPDATE OF inscripcion_id, integrante_id, recaudo_id ON iglesia.participante
FOR EACH ROW EXECUTE FUNCTION iglesia.verificar_participante_inscrito();

CREATE OR REPLACE FUNCTION iglesia.conservar_inscripcion_participante()
RETURNS trigger
LANGUAGE plpgsql SET search_path = pg_catalog
AS $$
BEGIN
    IF (NEW.evento_id, NEW.integrante_id) IS DISTINCT FROM (OLD.evento_id, OLD.integrante_id)
       AND EXISTS (SELECT 1 FROM iglesia.participante p WHERE p.inscripcion_id = OLD.id) THEN
        RAISE EXCEPTION 'La inscripción vinculada a un participante conserva su evento e integrante'
            USING ERRCODE = '23514';
    END IF;
    RETURN NEW;
END
$$;

CREATE OR REPLACE TRIGGER inscripcion_conserva_participante
BEFORE UPDATE OF evento_id, integrante_id ON iglesia.inscripcion
FOR EACH ROW EXECUTE FUNCTION iglesia.conservar_inscripcion_participante();

CREATE OR REPLACE FUNCTION iglesia.conservar_recaudo_evento()
RETURNS trigger
LANGUAGE plpgsql SET search_path = pg_catalog
AS $$
BEGIN
    IF NEW.recaudo_id IS DISTINCT FROM OLD.recaudo_id AND EXISTS (
        SELECT 1 FROM iglesia.inscripcion i
        JOIN iglesia.participante p ON p.inscripcion_id = i.id
        WHERE i.evento_id = OLD.id
    ) THEN
        RAISE EXCEPTION 'El evento conserva el recaudo de sus participantes'
            USING ERRCODE = '23514';
    END IF;
    RETURN NEW;
END
$$;

CREATE OR REPLACE TRIGGER evento_conserva_recaudo
BEFORE UPDATE OF recaudo_id ON iglesia.evento
FOR EACH ROW EXECUTE FUNCTION iglesia.conservar_recaudo_evento();

DO $$
BEGIN
    IF EXISTS (
        SELECT 1 FROM iglesia.participante p
        JOIN iglesia.inscripcion i ON i.id = p.inscripcion_id
        JOIN iglesia.evento e ON e.id = i.evento_id
        WHERE p.integrante_id IS DISTINCT FROM i.integrante_id OR p.recaudo_id IS DISTINCT FROM e.recaudo_id
    ) THEN
        RAISE EXCEPTION 'Hay participantes incompatibles con sus inscripciones; revisar los datos antes de migrar'
            USING ERRCODE = '23514';
    END IF;
END
$$;
COMMIT;
