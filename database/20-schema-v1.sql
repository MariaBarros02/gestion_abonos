-- PostgreSQL 16+. Diseño inicial; ejecutar en base vacía. No contiene datos reales.
BEGIN;
CREATE EXTENSION IF NOT EXISTS btree_gist;
CREATE SCHEMA iglesia;
SET search_path TO iglesia, public;
CREATE TABLE instancia(id smallint PRIMARY KEY CHECK(id=1), nombre text NOT NULL, pais char(2) NOT NULL, moneda char(3) NOT NULL, zona_horaria text NOT NULL, locale text NOT NULL, logo text, colores jsonb, contacto jsonb, horarios jsonb);
CREATE TABLE tipo_documento(id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY, nombre text UNIQUE NOT NULL, activo boolean NOT NULL DEFAULT true);
CREATE TABLE persona(id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY, tipo_documento_id bigint NOT NULL REFERENCES tipo_documento, documento text UNIQUE NOT NULL CHECK(documento<>'' AND documento=btrim(documento)), nombres text NOT NULL CHECK(btrim(nombres)<>''), apellidos text NOT NULL CHECK(btrim(apellidos)<>''), nacimiento date NOT NULL, genero text NOT NULL CHECK(genero IN ('F','M','NR')), telefono text, correo text);
CREATE TABLE integrante(id bigint PRIMARY KEY REFERENCES persona, estado text NOT NULL CHECK(estado IN ('activo','inactivo','retirado','archivado','pendiente')), ingreso date, registrado timestamptz NOT NULL DEFAULT now(), tratamiento_restringido boolean NOT NULL DEFAULT false);
CREATE TABLE usuario(id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY, persona_id bigint UNIQUE NOT NULL REFERENCES persona, correo text NOT NULL, hash_clave text, rol text NOT NULL CHECK(rol IN ('pastoral','operador','tecnico')), cargo text, estado text NOT NULL CHECK(estado IN ('pendiente','activo','suspendido','desactivado')), CHECK(estado<>'activo' OR hash_clave IS NOT NULL));
CREATE UNIQUE INDEX usuario_correo ON usuario(lower(correo));
CREATE TABLE token_cuenta(id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY, usuario_id bigint NOT NULL REFERENCES usuario, hash_token text UNIQUE NOT NULL, finalidad text NOT NULL CHECK(finalidad IN ('activar','recuperar')), vence timestamptz NOT NULL, usado timestamptz, revocado timestamptz);
CREATE TABLE sesion(id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY, usuario_id bigint REFERENCES usuario, integrante_id bigint REFERENCES integrante, hash_token text UNIQUE NOT NULL, ultima_actividad timestamptz NOT NULL DEFAULT now(), vence timestamptz NOT NULL, revocada timestamptz, CHECK(num_nonnulls(usuario_id,integrante_id)=1));
CREATE TABLE ministerio(id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY, nombre text UNIQUE NOT NULL, activo boolean NOT NULL DEFAULT true);
CREATE TABLE integrante_ministerio(integrante_id bigint REFERENCES integrante, ministerio_id bigint REFERENCES ministerio, PRIMARY KEY(integrante_id,ministerio_id));
CREATE TABLE politica_privacidad(id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY, version text UNIQUE NOT NULL, contenido text NOT NULL, publicada timestamptz NOT NULL, autor_id bigint NOT NULL REFERENCES usuario);
CREATE TABLE consentimiento(id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY, integrante_id bigint NOT NULL REFERENCES integrante, politica_id bigint NOT NULL REFERENCES politica_privacidad, estado text NOT NULL CHECK(estado IN ('aceptado','retirado')), fecha timestamptz NOT NULL DEFAULT now(), medio text NOT NULL, responsable_id bigint REFERENCES usuario, representante_nombre text, representante_tipo_id bigint REFERENCES tipo_documento, representante_documento text, representante_relacion text, representante_telefono text, declaracion text);
CREATE TABLE validacion_menor(id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY, consentimiento_id bigint NOT NULL REFERENCES consentimiento, responsable_id bigint NOT NULL REFERENCES usuario, fecha timestamptz NOT NULL DEFAULT now(), resultado text NOT NULL CHECK(resultado IN ('aprobado','rechazado')), evidencia text NOT NULL);
CREATE TABLE categoria(id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,nombre text UNIQUE NOT NULL,activo boolean NOT NULL DEFAULT true);
CREATE TABLE medio_pago(id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,nombre text UNIQUE NOT NULL,activo boolean NOT NULL DEFAULT true);
CREATE TABLE recaudo(id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,nombre text NOT NULL,descripcion text,imagen text,categoria_id bigint NOT NULL REFERENCES categoria,responsable_id bigint REFERENCES integrante, modalidad text NOT NULL CHECK(modalidad IN ('fijo','escalonado','variable','voluntario')), precio numeric(18,2), meta numeric(18,2) CHECK(meta>0), inicio timestamptz, fin timestamptz, estado text NOT NULL CHECK(estado IN ('borrador','activo','cerrado','cancelado','archivado')), publico boolean NOT NULL DEFAULT false, publicado boolean NOT NULL DEFAULT false, permanente boolean NOT NULL DEFAULT false, CHECK((modalidad='fijo' AND precio IS NOT NULL AND precio>0) OR (modalidad<>'fijo' AND precio IS NULL)), CHECK(fin IS NULL OR inicio IS NULL OR fin>inicio));
CREATE TABLE evento(id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,recaudo_id bigint UNIQUE REFERENCES recaudo,nombre text NOT NULL,descripcion text,imagen text,inicio timestamptz NOT NULL,fin timestamptz NOT NULL,inscripcion_inicio timestamptz NOT NULL,inscripcion_fin timestamptz NOT NULL,estado text NOT NULL CHECK(estado IN ('borrador','activo','finalizado','cancelado','archivado')),publico boolean NOT NULL DEFAULT false,publicado boolean NOT NULL DEFAULT false,autoinscripcion boolean NOT NULL DEFAULT false,capacidad integer CHECK(capacidad>0),edad_min integer CHECK(edad_min>=0),edad_max integer CHECK(edad_max>=0),generos text[],seleccion_individual boolean NOT NULL DEFAULT false, CHECK(fin>inicio AND inscripcion_fin>inscripcion_inicio),CHECK(edad_max IS NULL OR edad_min IS NULL OR edad_max>=edad_min));
CREATE TABLE evento_elegible(evento_id bigint REFERENCES evento, integrante_id bigint REFERENCES integrante, PRIMARY KEY(evento_id,integrante_id));
CREATE TABLE destinatario(recaudo_id bigint REFERENCES recaudo,integrante_id bigint REFERENCES integrante, PRIMARY KEY(recaudo_id,integrante_id));
CREATE TABLE politica_reserva(id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,evento_id bigint NOT NULL REFERENCES evento, vigente_desde timestamptz NOT NULL DEFAULT now(), modalidad text NOT NULL CHECK(modalidad IN ('inmediata','minimo','temporal')), minimo numeric(18,2), horas integer, motivo text, UNIQUE(evento_id,vigente_desde), UNIQUE(id,evento_id), CHECK((modalidad='inmediata' AND minimo IS NULL AND horas IS NULL) OR (modalidad='minimo' AND minimo IS NOT NULL AND minimo>0 AND horas IS NULL) OR (modalidad='temporal' AND minimo IS NOT NULL AND minimo>0 AND horas IS NOT NULL AND horas>0)));
CREATE TABLE codigo(id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,evento_id bigint REFERENCES evento,hash_codigo text UNIQUE NOT NULL, inicio timestamptz NOT NULL,fin timestamptz NOT NULL,limite integer CHECK(limite>0),usos integer NOT NULL DEFAULT 0 CHECK(usos>=0),revocado timestamptz,creador_id bigint NOT NULL REFERENCES usuario,CHECK(fin>inicio),CHECK(limite IS NULL OR usos<=limite));
CREATE TABLE codigo_uso(id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,codigo_id bigint NOT NULL REFERENCES codigo,integrante_id bigint NOT NULL REFERENCES integrante,fecha timestamptz NOT NULL DEFAULT now());
CREATE TABLE inscripcion(id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,evento_id bigint NOT NULL REFERENCES evento,integrante_id bigint NOT NULL REFERENCES integrante,politica_id bigint NOT NULL,codigo_id bigint REFERENCES codigo,estado text NOT NULL CHECK(estado IN ('activa','vencida','cancelada')),cupo text NOT NULL CHECK(cupo IN ('sin_asegurar','temporal','asegurado','liberado')),creada timestamptz NOT NULL DEFAULT now(),vence timestamptz,confirmada timestamptz,motivo text,FOREIGN KEY(politica_id,evento_id) REFERENCES politica_reserva(id,evento_id),CHECK(cupo<>'temporal' OR vence IS NOT NULL),CHECK(cupo<>'asegurado' OR confirmada IS NOT NULL),CHECK(estado='activa' OR cupo='liberado'));
CREATE UNIQUE INDEX inscripcion_activa ON inscripcion(evento_id,integrante_id) WHERE estado='activa';
CREATE INDEX cupos ON inscripcion(evento_id,cupo,vence) WHERE estado='activa';
CREATE TABLE etapa(id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,recaudo_id bigint NOT NULL REFERENCES recaudo,nombre text NOT NULL, UNIQUE(id,recaudo_id));
-- Intervalo de negocio y de conocimiento: versiones anteriores permanecen consultables.
CREATE TABLE etapa_version(id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,etapa_id bigint NOT NULL,recaudo_id bigint NOT NULL,periodo tstzrange NOT NULL,version_vigencia tstzrange NOT NULL,precio numeric(18,2) NOT NULL CHECK(precio>0),motivo text,autor_id bigint NOT NULL REFERENCES usuario,FOREIGN KEY(etapa_id,recaudo_id) REFERENCES etapa(id,recaudo_id),CHECK(NOT isempty(periodo) AND NOT isempty(version_vigencia) AND NOT lower_inf(periodo) AND NOT lower_inf(version_vigencia) AND lower_inc(periodo) AND lower_inc(version_vigencia) AND NOT upper_inc(periodo) AND NOT upper_inc(version_vigencia)),EXCLUDE USING gist(recaudo_id WITH =,periodo WITH &&,version_vigencia WITH &&));
CREATE TABLE participante(id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,recaudo_id bigint NOT NULL REFERENCES recaudo,integrante_id bigint NOT NULL REFERENCES integrante,inscripcion_id bigint UNIQUE REFERENCES inscripcion,estado text NOT NULL CHECK(estado IN ('activo','cancelado')),compromiso numeric(18,2) CHECK(compromiso>=0),precio_adquirido numeric(18,2) CHECK(precio_adquirido>0),adquirido_en timestamptz,creado timestamptz NOT NULL DEFAULT now(),CHECK((precio_adquirido IS NULL)=(adquirido_en IS NULL)),UNIQUE(id,recaudo_id),UNIQUE(id,recaudo_id,integrante_id));
CREATE UNIQUE INDEX participante_activo ON participante(recaudo_id,integrante_id) WHERE estado='activo';
CREATE TABLE precio_historial(id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,participante_id bigint NOT NULL REFERENCES participante,efectivo timestamptz NOT NULL,registrado timestamptz NOT NULL DEFAULT now(),precio numeric(18,2) NOT NULL CHECK(precio>=0),asegurado boolean NOT NULL,causa text NOT NULL,correlacion uuid NOT NULL);
CREATE TABLE lote(id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,tipo text NOT NULL CHECK(tipo IN ('integrantes','abonos')),sha256 text UNIQUE NOT NULL,archivo text NOT NULL,estado text NOT NULL CHECK(estado IN ('previo','confirmado','error')),usuario_id bigint NOT NULL REFERENCES usuario,creado timestamptz NOT NULL DEFAULT now(),confirmado timestamptz);
CREATE TABLE lote_fila(lote_id bigint REFERENCES lote,numero integer CHECK(numero>0),datos jsonb NOT NULL,errores jsonb,advertencias jsonb,justificacion text,PRIMARY KEY(lote_id,numero));
CREATE TABLE movimiento(id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,recaudo_id bigint NOT NULL REFERENCES recaudo,participante_id bigint, beneficiario_id bigint REFERENCES integrante, pagador_id bigint REFERENCES persona,pagador_externo text,anonimo boolean NOT NULL DEFAULT false,registrador_id bigint NOT NULL REFERENCES usuario,medio_id bigint NOT NULL REFERENCES medio_pago,tipo text NOT NULL CHECK(tipo IN ('abono','anulacion','devolucion','traslado_salida','traslado_entrada')),monto numeric(18,2) NOT NULL CHECK(monto>0),moneda char(3) NOT NULL,recepcion_original timestamptz NOT NULL,efectivo timestamptz NOT NULL,registrado timestamptz NOT NULL DEFAULT clock_timestamp(),origen_id bigint REFERENCES movimiento,reemplaza_id bigint REFERENCES movimiento,correlacion uuid NOT NULL,referencia text,notas text,motivo text,origen text NOT NULL CHECK(origen IN ('manual','excel','ajuste')),lote_id bigint REFERENCES lote,fila integer,FOREIGN KEY(participante_id,recaudo_id,beneficiario_id) REFERENCES participante(id,recaudo_id,integrante_id),CHECK(participante_id IS NULL OR beneficiario_id IS NOT NULL),FOREIGN KEY(lote_id,fila) REFERENCES lote_fila(lote_id,numero),CHECK(recepcion_original<=registrado AND efectivo<=registrado),CHECK(tipo='abono' OR (origen_id IS NOT NULL AND nullif(btrim(motivo),'') IS NOT NULL)),CHECK(reemplaza_id IS NULL OR (tipo='abono' AND nullif(btrim(motivo),'') IS NOT NULL)),CHECK((lote_id IS NULL)=(fila IS NULL)),CHECK(num_nonnulls(pagador_id,pagador_externo)+anonimo::integer=1));
CREATE UNIQUE INDEX movimiento_anulacion_unica ON movimiento(origen_id) WHERE tipo='anulacion';
CREATE UNIQUE INDEX movimiento_reemplazo_unico ON movimiento(reemplaza_id) WHERE reemplaza_id IS NOT NULL;
CREATE INDEX movimiento_beneficiario ON movimiento(beneficiario_id);
CREATE INDEX movimiento_historial ON movimiento(participante_id,efectivo,registrado,id);
CREATE INDEX movimiento_reportes ON movimiento(recaudo_id,recepcion_original);
CREATE INDEX movimiento_pagador ON movimiento(pagador_id);
CREATE TABLE auditoria(id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,actor_id bigint REFERENCES usuario,rol text NOT NULL,fecha timestamptz NOT NULL DEFAULT clock_timestamp(),modulo text NOT NULL,accion text NOT NULL,entidad text NOT NULL,entidad_id text,antes jsonb,despues jsonb,motivo text,origen text NOT NULL,resultado text NOT NULL,correlacion uuid NOT NULL);
CREATE INDEX auditoria_correlacion ON auditoria(correlacion);
CREATE INDEX auditoria_fecha ON auditoria(fecha DESC);
CREATE TABLE respaldo(id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,tipo text NOT NULL CHECK(tipo IN ('diario','semanal','restauracion')),inicio timestamptz NOT NULL,fin timestamptz,resultado text NOT NULL,checksum text,ubicacion text,detalle text);
CREATE FUNCTION impedir_mutacion() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'Registro histórico inmutable'; END $$;
CREATE TRIGGER movimiento_inmutable BEFORE UPDATE OR DELETE ON movimiento FOR EACH ROW EXECUTE FUNCTION impedir_mutacion();
CREATE TRIGGER auditoria_inmutable BEFORE UPDATE OR DELETE ON auditoria FOR EACH ROW EXECUTE FUNCTION impedir_mutacion();
CREATE TRIGGER politica_inmutable BEFORE UPDATE OR DELETE ON politica_privacidad FOR EACH ROW EXECUTE FUNCTION impedir_mutacion();
CREATE VIEW saldo_participante AS SELECT p.id,p.recaudo_id,p.integrante_id,p.estado,p.compromiso,p.precio_adquirido,coalesce(sum(CASE WHEN m.tipo IN ('abono','traslado_entrada') THEN m.monto ELSE -m.monto END),0) abonado,CASE WHEN p.compromiso IS NULL THEN 0 ELSE greatest(0,CASE WHEN p.estado='cancelado' THEN 0 ELSE p.compromiso END-coalesce(sum(CASE WHEN m.tipo IN ('abono','traslado_entrada') THEN m.monto ELSE -m.monto END),0)) END pendiente,CASE WHEN p.compromiso IS NULL OR p.estado='cancelado' THEN 0 ELSE greatest(0,coalesce(sum(CASE WHEN m.tipo IN ('abono','traslado_entrada') THEN m.monto ELSE -m.monto END),0)-p.compromiso) END excedente FROM participante p LEFT JOIN movimiento m ON m.participante_id=p.id GROUP BY p.id;
CREATE VIEW capacidad_evento AS SELECT e.id,e.capacidad,count(i.id) FILTER(WHERE i.estado='activa' AND (i.cupo='asegurado' OR (i.cupo='temporal' AND i.vence>now()))) ocupados FROM evento e LEFT JOIN inscripcion i ON i.evento_id=e.id GROUP BY e.id;
-- La intersección representa el período en que un precio fue realmente aplicable.
CREATE VIEW precio_periodo AS SELECT id,etapa_id,recaudo_id,periodo * version_vigencia AS vigente,precio
FROM etapa_version WHERE periodo && version_vigencia;
CREATE FUNCTION precio_en(p_recaudo bigint,p_fecha timestamptz,p_conservar boolean DEFAULT false)
RETURNS numeric LANGUAGE sql STABLE SET search_path=iglesia,public AS $$
 SELECT precio FROM precio_periodo WHERE recaudo_id=p_recaudo AND
 (vigente @> p_fecha OR (p_conservar AND NOT upper_inf(vigente) AND upper(vigente)<=p_fecha))
 ORDER BY (vigente @> p_fecha) DESC,lower(vigente) DESC,id DESC LIMIT 1
$$;
-- Actualizaciones de cuentas: revocación aun cuando el servicio olvide cerrar sesiones.
CREATE FUNCTION revocar_sesiones_cuenta() RETURNS trigger LANGUAGE plpgsql SET search_path=iglesia,public AS $$
BEGIN
 IF NEW.estado IN ('suspendido','desactivado') OR NEW.hash_clave IS DISTINCT FROM OLD.hash_clave THEN
 UPDATE sesion SET revocada=clock_timestamp() WHERE usuario_id=NEW.id AND revocada IS NULL;
 UPDATE token_cuenta SET revocado=clock_timestamp() WHERE usuario_id=NEW.id AND usado IS NULL AND revocado IS NULL;
 END IF; RETURN NEW;
END $$;
CREATE TRIGGER usuario_revoca AFTER UPDATE ON usuario FOR EACH ROW EXECUTE FUNCTION revocar_sesiones_cuenta();
CREATE TRIGGER precio_historial_inmutable BEFORE UPDATE OR DELETE ON precio_historial FOR EACH ROW EXECUTE FUNCTION impedir_mutacion();
CREATE TRIGGER politica_reserva_inmutable BEFORE UPDATE OR DELETE ON politica_reserva FOR EACH ROW EXECUTE FUNCTION impedir_mutacion();
-- Guardas físicas de ocupación; el servicio debe tomar el lock del evento antes de cualquier otro lock.
CREATE FUNCTION validar_cupo() RETURNS trigger LANGUAGE plpgsql SET search_path=iglesia,public AS $$
DECLARE limite integer; ocupados bigint;
BEGIN
 SELECT capacidad INTO limite FROM evento WHERE id=NEW.evento_id FOR UPDATE;
 IF NEW.estado='activa' AND (NEW.cupo='asegurado' OR (NEW.cupo='temporal' AND NEW.vence>clock_timestamp())) AND limite IS NOT NULL THEN
 SELECT count(*) INTO ocupados FROM inscripcion WHERE evento_id=NEW.evento_id AND id IS DISTINCT FROM NEW.id
 AND estado='activa' AND (cupo='asegurado' OR (cupo='temporal' AND vence>clock_timestamp()));
 IF ocupados>=limite THEN RAISE EXCEPTION 'Capacidad agotada'; END IF;
 END IF; RETURN NEW;
END $$;
CREATE TRIGGER inscripcion_capacidad BEFORE INSERT OR UPDATE ON inscripcion FOR EACH ROW EXECUTE FUNCTION validar_cupo();
CREATE FUNCTION validar_evento() RETURNS trigger LANGUAGE plpgsql SET search_path=iglesia,public AS $$
DECLARE ocupados bigint;
BEGIN
 IF OLD.recaudo_id IS NULL AND NEW.recaudo_id IS NOT NULL AND EXISTS(SELECT 1 FROM inscripcion WHERE evento_id=OLD.id) THEN
 RAISE EXCEPTION 'Evento gratuito con inscripciones no puede convertirse en pago'; END IF;
 IF NEW.capacidad IS NOT NULL THEN
 SELECT count(*) INTO ocupados FROM inscripcion WHERE evento_id=OLD.id AND estado='activa' AND (cupo='asegurado' OR (cupo='temporal' AND vence>clock_timestamp()));
 IF ocupados>NEW.capacidad THEN RAISE EXCEPTION 'Capacidad inferior a cupos ocupados'; END IF; END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER evento_capacidad BEFORE UPDATE ON evento FOR EACH ROW EXECUTE FUNCTION validar_evento();
CREATE FUNCTION validar_politica_reserva() RETURNS trigger LANGUAGE plpgsql SET search_path=iglesia,public AS $$
BEGIN
 IF NEW.modalidad<>'inmediata' AND EXISTS(SELECT 1 FROM evento WHERE id=NEW.evento_id AND recaudo_id IS NULL) THEN RAISE EXCEPTION 'Evento gratuito requiere reserva inmediata'; END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER politica_gratuita BEFORE INSERT ON politica_reserva FOR EACH ROW EXECUTE FUNCTION validar_politica_reserva();
-- Para reportes: los traslados redistribuyen fondos; no constituyen nueva entrada de caja.
CREATE VIEW movimiento_firmado AS SELECT m.*,CASE WHEN tipo IN ('abono','traslado_entrada') THEN monto ELSE -monto END AS monto_asignado,
CASE WHEN tipo='abono' THEN monto WHEN tipo IN ('anulacion','devolucion') THEN -monto ELSE 0 END AS monto_caja FROM movimiento m;
-- Los servicios deben ejecutar las operaciones de negocio en transacciones, con bloqueo
-- de evento, recaudo, participante, movimiento origen y código según corresponda.
-- No conceder acceso directo a tablas a usuarios finales. Véase guía de diseño.
COMMIT;
