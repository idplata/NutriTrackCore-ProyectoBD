-- 006 procedimientos y disparadores de NutriTrack Core
-- =====================================================================
-- P1. Alimentos que más consumen los usuarios con una condición médica
-- ---------------------------------------------------------------------
-- Pregunta: ¿qué alimentos consumen con más frecuencia las personas con
--           problemas de tiroides (hipotiroidismo / hipertiroidismo)?
--           Sirve para cualquier condición del catálogo.

CREATE OR REPLACE PROCEDURE sp_alimentos_frecuentes(
    p_id_condicion int,
    p_limite       int DEFAULT 10,
    INOUT p_resultado refcursor DEFAULT 'cur_alimentos_frecuentes'
)
LANGUAGE plpgsql
AS $$
BEGIN
    IF p_limite IS NULL OR p_limite <= 0 THEN
        RAISE EXCEPTION 'El límite debe ser mayor que cero.';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM CondicionMedica WHERE id_condicion = p_id_condicion) THEN
        RAISE EXCEPTION 'No existe la condición médica con id %.', p_id_condicion;
    END IF;

    OPEN p_resultado FOR
    SELECT a.id_alimento,
           a.nombre                      AS alimento,
           COUNT(*)                      AS veces,
           SUM(l.gramos_estimados)       AS gramos_totales
    FROM Usuario_Condicion uc
    JOIN RegistroConsumo r          ON r.id_usuario = uc.id_usuario
    JOIN RegistroConsumo_Alimento l ON l.id_registro = r.id_registro
    JOIN Alimento a                 ON a.id_alimento = l.id_alimento
    WHERE uc.id_condicion = p_id_condicion
    GROUP BY a.id_alimento, a.nombre
    ORDER BY veces DESC, gramos_totales DESC, a.nombre
    LIMIT p_limite;
END;
$$;


-- =====================================================================
-- P2. Promedio de consumo calórico diario de un usuario
-- ---------------------------------------------------------------------
-- Pregunta: ¿cuál es el promedio de consumo calórico de un usuario?

CREATE OR REPLACE PROCEDURE sp_promedio_kcal_diario(
    p_id_usuario int,
    p_desde      date,
    p_hasta      date,
    INOUT p_promedio numeric DEFAULT NULL
)
LANGUAGE plpgsql
AS $$
BEGIN
    IF p_desde IS NULL OR p_hasta IS NULL OR p_desde > p_hasta THEN
        RAISE EXCEPTION 'El rango de fechas no es válido: la fecha inicial debe ser menor o igual que la final.';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM Usuario WHERE id_usuario = p_id_usuario) THEN
        RAISE EXCEPTION 'No existe el usuario con id %.', p_id_usuario;
    END IF;

    SELECT ROUND(COALESCE(AVG(total_dia), 0), 2)
    INTO p_promedio
    FROM (
        SELECT r.fecha_hora::date      AS dia,
               SUM(r.kcal_estimadas)   AS total_dia
        FROM RegistroConsumo r
        WHERE r.id_usuario = p_id_usuario
          AND r.fecha_hora >= p_desde
          AND r.fecha_hora <  p_hasta + 1
        GROUP BY r.fecha_hora::date
    ) por_dia;
END;
$$;


-- =====================================================================
-- P3. Ejercicio realizado frente al objetivo, y cambio de peso
-- ---------------------------------------------------------------------
-- Pregunta: ¿cuánto ejercicio ha realizado el usuario en la última semana
--           o mes y cómo se compara con su objetivo? ¿Cómo ha mejorado en
--           relación con su condición médica?

CREATE OR REPLACE PROCEDURE sp_ejercicio_vs_objetivo(
    p_id_usuario int,
    p_desde      date,
    p_hasta      date,
    INOUT p_dias_periodo            int     DEFAULT NULL,
    INOUT p_sesiones_completadas    bigint  DEFAULT NULL,
    INOUT p_minutos_realizados      bigint  DEFAULT NULL,
    INOUT p_minutos_objetivo        numeric DEFAULT NULL,
    INOUT p_porcentaje_cumplimiento numeric DEFAULT NULL,
    INOUT p_peso_inicial            numeric DEFAULT NULL,
    INOUT p_peso_final              numeric DEFAULT NULL,
    INOUT p_cambio_peso_kg          numeric DEFAULT NULL,
    INOUT p_condiciones             text    DEFAULT NULL
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_mediciones int;
BEGIN
    IF p_desde IS NULL OR p_hasta IS NULL OR p_desde > p_hasta THEN
        RAISE EXCEPTION 'El rango de fechas no es válido: la fecha inicial debe ser menor o igual que la final.';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM Usuario WHERE id_usuario = p_id_usuario) THEN
        RAISE EXCEPTION 'No existe el usuario con id %.', p_id_usuario;
    END IF;

    p_dias_periodo := p_hasta - p_desde + 1;

    -- Sesiones completadas en el rango
    SELECT COUNT(*), COALESCE(SUM(s.duracion_min), 0)
    INTO p_sesiones_completadas, p_minutos_realizados
    FROM SeguimientoRutina s
    JOIN RutinaEjercicio re ON re.id_rutina = s.id_rutina
    JOIN Historial_IMC hb   ON hb.id_historial = re.id_historial_base
    WHERE hb.id_usuario = p_id_usuario
      AND s.completada
      AND s.fecha_sesion BETWEEN p_desde AND p_hasta;

    -- Objetivo según el perfil (nulo si no tiene perfil)
    SELECT ROUND(p.dias_entrenamiento_semana * p.minutos_por_sesion
                 * p_dias_periodo / 7.0, 1)
    INTO p_minutos_objetivo
    FROM PerfilUsuario p
    WHERE p.id_usuario = p_id_usuario;

    IF p_minutos_objetivo > 0 THEN
        p_porcentaje_cumplimiento := ROUND(100.0 * p_minutos_realizados / p_minutos_objetivo, 1);
    ELSE
        p_porcentaje_cumplimiento := NULL;
    END IF;

    -- Primera y última medición de peso en el rango
    SELECT MAX(o.peso_kg) FILTER (WHERE o.rn_asc = 1),
           MAX(o.peso_kg) FILTER (WHERE o.rn_desc = 1),
           COUNT(*)
    INTO p_peso_inicial, p_peso_final, v_mediciones
    FROM (
        SELECT h.peso_kg,
               ROW_NUMBER() OVER (ORDER BY h.fecha_registro, h.id_historial)           AS rn_asc,
               ROW_NUMBER() OVER (ORDER BY h.fecha_registro DESC, h.id_historial DESC) AS rn_desc
        FROM Historial_IMC h
        WHERE h.id_usuario = p_id_usuario
          AND h.fecha_registro >= p_desde
          AND h.fecha_registro <  p_hasta + 1
    ) o;

    IF v_mediciones >= 2 THEN
        p_cambio_peso_kg := p_peso_final - p_peso_inicial;
    ELSE
        p_cambio_peso_kg := NULL;
    END IF;

    -- Condiciones médicas del usuario
    SELECT COALESCE(STRING_AGG(cm.nombre, ', ' ORDER BY cm.nombre), 'Ninguna')
    INTO p_condiciones
    FROM Usuario_Condicion uc
    JOIN CondicionMedica cm ON cm.id_condicion = uc.id_condicion
    WHERE uc.id_usuario = p_id_usuario;
END;
$$;


-- =====================================================================
-- Disparadores
-- ---------------------------------------------------------------------
-- Los dos disparadores de validación (alimentos con alergia en el plan de
-- dieta y ejercicios de bajo impacto en la rutina) los agrega otro
-- integrante del grupo en esta sección.
-- =====================================================================


-- TRIGGER 1 (BEFORE): un plan no puede incluir un alimento que cause una alergia del usuario.
CREATE OR REPLACE FUNCTION validar_alergia_plan() RETURNS trigger AS $$
DECLARE
    v_alergia varchar;
BEGIN
    SELECT al.nombre INTO v_alergia
    FROM PlanDieta p
    JOIN Usuario_Alergia ua  ON ua.id_usuario = p.id_usuario
    JOIN Alergia_Alimento aa ON aa.id_alergia = ua.id_alergia
                            AND aa.id_alimento = NEW.id_alimento
    JOIN Alergia al          ON al.id_alergia = ua.id_alergia
    WHERE p.id_plan = NEW.id_plan
    LIMIT 1;

    IF FOUND THEN
        RAISE EXCEPTION 'el alimento % no puede ir en el plan %: el usuario tiene "%"',
            NEW.id_alimento, NEW.id_plan, v_alergia;
    END IF;

    RETURN NEW;
END; $$ LANGUAGE plpgsql;

CREATE TRIGGER t_alergia_plan
    BEFORE INSERT OR UPDATE OF id_plan, id_alimento ON PlanDieta_Alimento
    FOR EACH ROW EXECUTE FUNCTION validar_alergia_plan();


-- TRIGGER 2 (BEFORE): con una condición "solo bajo impacto" no se permiten ejercicios de alto impacto.
CREATE OR REPLACE FUNCTION validar_bajo_impacto() RETURNS trigger AS $$
DECLARE
    v_ejercicio varchar;
    v_condicion varchar;
BEGIN
    SELECT e.nombre INTO v_ejercicio
    FROM Ejercicio e
    WHERE e.id_ejercicio = NEW.id_ejercicio
      AND NOT e.bajo_impacto;

    IF NOT FOUND THEN
        RETURN NEW;
    END IF;

    SELECT cm.nombre INTO v_condicion
    FROM RutinaEjercicio re
    JOIN Historial_IMC h      ON h.id_historial = re.id_historial_base
    JOIN Usuario_Condicion uc ON uc.id_usuario = h.id_usuario
    JOIN ReglaCondicion r     ON r.id_condicion = uc.id_condicion
                             AND r.tipo_regla = 'solo_bajo_impacto'
    JOIN CondicionMedica cm   ON cm.id_condicion = uc.id_condicion
    WHERE re.id_rutina = NEW.id_rutina
    LIMIT 1;

    IF FOUND THEN
        RAISE EXCEPTION 'el ejercicio "%" no es de bajo impacto y el usuario de la rutina % tiene "%"',
            v_ejercicio, NEW.id_rutina, v_condicion;
    END IF;

    RETURN NEW;
END; $$ LANGUAGE plpgsql;

CREATE TRIGGER t_bajo_impacto_rep
    BEFORE INSERT OR UPDATE OF id_rutina, id_ejercicio ON RutinaEjercicio_Repeticiones
    FOR EACH ROW EXECUTE FUNCTION validar_bajo_impacto();

CREATE TRIGGER t_bajo_impacto_tiempo
    BEFORE INSERT OR UPDATE OF id_rutina, id_ejercicio ON RutinaEjercicio_Tiempo
    FOR EACH ROW EXECUTE FUNCTION validar_bajo_impacto();


-- TRIGGER 3 (AFTER, bitácora): registra la medición solo si es distinta de la última del historial.
CREATE OR REPLACE FUNCTION registrar_medicion() RETURNS trigger AS $$
DECLARE
    v_peso   numeric;
    v_altura numeric;
BEGIN
    SELECT h.peso_kg, h.altura_cm INTO v_peso, v_altura
    FROM Historial_IMC h
    WHERE h.id_usuario = NEW.id_usuario
    ORDER BY h.fecha_registro DESC, h.id_historial DESC
    LIMIT 1;

    IF NOT FOUND OR v_peso <> NEW.peso_kg OR v_altura <> NEW.altura_cm THEN
        INSERT INTO Historial_IMC (id_usuario, peso_kg, altura_cm, fecha_registro)
        VALUES (NEW.id_usuario, NEW.peso_kg, NEW.altura_cm, now());
    END IF;

    RETURN NULL;
END; $$ LANGUAGE plpgsql;

CREATE TRIGGER t_medicion_alta
    AFTER INSERT ON Usuario
    FOR EACH ROW EXECUTE FUNCTION registrar_medicion();

CREATE TRIGGER t_medicion_cambio
    AFTER UPDATE OF peso_kg, altura_cm ON Usuario
    FOR EACH ROW
    WHEN (OLD.peso_kg IS DISTINCT FROM NEW.peso_kg
       OR OLD.altura_cm IS DISTINCT FROM NEW.altura_cm)
    EXECUTE FUNCTION registrar_medicion();

-- TRIGGER 4 (BEFORE): sin condiciones médicas, el plan debe tener la dieta del perfil del usuario.
CREATE OR REPLACE FUNCTION validar_dieta_plan() RETURNS trigger AS $$
DECLARE
    v_dieta varchar;
BEGIN
    SELECT tipo_dieta INTO v_dieta
    FROM PerfilUsuario
    WHERE id_usuario = NEW.id_usuario;

    IF FOUND AND v_dieta <> NEW.tipo_dieta
       AND NOT EXISTS (SELECT 1 FROM Usuario_Condicion WHERE id_usuario = NEW.id_usuario) THEN
        RAISE EXCEPTION 'el plan debe ser % como el perfil del usuario %, no %',
            v_dieta, NEW.id_usuario, NEW.tipo_dieta;
    END IF;

    RETURN NEW;
END; $$ LANGUAGE plpgsql;

CREATE TRIGGER t_dieta_plan
    BEFORE INSERT ON PlanDieta
    FOR EACH ROW EXECUTE FUNCTION validar_dieta_plan();