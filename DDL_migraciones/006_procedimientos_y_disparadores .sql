-- 006 procedimientos y disparadores de NutriTrack Core
-- Ejecutar después de 001-005 (y de las semillas, si se quieren probar con datos).
-- Los procedimientos se ejecutan con CALL y solo consultan: no insertan, no
-- actualizan ni borran nada. Responden preguntas del planteamiento del problema
-- que antes se resolvían en Java (QueryService) recorriendo los registros uno por uno.
-- Reglas comunes:
--   * Comprueban que exista lo que reciben (usuario, condición) y que los demás
--     parámetros sean válidos; si no, fallan con RAISE EXCEPTION y un mensaje claro.
--   * Ningún parámetro se llama como una columna: todos empiezan por p_.
--   * Los resultados salen por parámetros INOUT. Si el resultado son varias filas,
--     sale por un cursor (refcursor) que se lee con FETCH dentro de la misma transacción.


-- =====================================================================
-- P1. Alimentos que más consumen los usuarios con una condición médica
-- ---------------------------------------------------------------------
-- Pregunta: ¿qué alimentos consumen con más frecuencia las personas con
--           problemas de tiroides (hipotiroidismo / hipertiroidismo)?
--           Sirve para cualquier condición del catálogo.
-- Parámetros:
--   p_id_condicion  id de CondicionMedica
--   p_limite        cuántos alimentos devolver (por defecto 10)
--   p_resultado     nombre del cursor con el resultado (INOUT)
-- El cursor trae una fila por alimento (id_alimento, alimento, veces,
-- gramos_totales), ordenada por número de veces consumido y, si empatan,
-- por gramos totales.
-- Tablas: Usuario_Condicion, RegistroConsumo, RegistroConsumo_Alimento, Alimento
-- Uso:
--   BEGIN;
--   CALL sp_alimentos_frecuentes(2, 5, 'cur_frecuentes');
--   FETCH ALL FROM cur_frecuentes;
--   COMMIT;
-- =====================================================================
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
-- Parámetros:
--   p_id_usuario    id de Usuario
--   p_desde/p_hasta rango de fechas, ambos días incluidos
--   p_promedio      resultado en kcal (INOUT)
-- Suma las kcal_estimadas de cada día y promedia esos totales. Solo cuenta
-- los días en que el usuario registró algo (igual que QueryService).
-- Si no hay registros en el rango devuelve 0.
-- El filtro por rango de fecha_hora aprovecha idx_consumo_usuario_fecha.
-- Tablas: Usuario, RegistroConsumo
-- Uso:
--   CALL sp_promedio_kcal_diario(1, current_date - 30, current_date);
-- =====================================================================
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
-- Parámetros de entrada:
--   p_id_usuario    id de Usuario
--   p_desde/p_hasta rango de fechas, ambos días incluidos
-- Resultados (INOUT):
--   p_dias_periodo            días del rango
--   p_sesiones_completadas    sesiones con completada = true en el rango
--   p_minutos_realizados      suma de duracion_min de esas sesiones
--   p_minutos_objetivo        dias_entrenamiento_semana × minutos_por_sesion
--                             × (días del periodo / 7), de PerfilUsuario.
--                             Queda nulo si el usuario no tiene perfil.
--   p_porcentaje_cumplimiento realizados / objetivo × 100 (nulo si el objetivo es 0 o nulo)
--   p_peso_inicial/p_peso_final primera y última medición de Historial_IMC en el rango
--   p_cambio_peso_kg          final - inicial; solo con 2 o más mediciones
--   p_condiciones             condiciones médicas del usuario, para leer el
--                             cambio de peso a la luz de ellas
-- La rutina llega al usuario a través de Historial_IMC (id_historial_base).
-- Tablas: Usuario, PerfilUsuario, RutinaEjercicio, SeguimientoRutina,
--         Historial_IMC, Usuario_Condicion, CondicionMedica
-- Uso (última semana):
--   CALL sp_ejercicio_vs_objetivo(1, current_date - 6, current_date);
-- =====================================================================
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
