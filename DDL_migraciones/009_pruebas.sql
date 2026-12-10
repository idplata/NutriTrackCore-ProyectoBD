-- 009 pruebas de procedimientos y disparadores (ejecutar con psql, después de 001-008)

BEGIN;

SELECT (SELECT id_condicion FROM CondicionMedica WHERE nombre = 'Hipotiroidismo') AS id_hipotiroidismo,
       (SELECT id_condicion FROM CondicionMedica WHERE nombre = 'Asma')           AS id_asma,
       (SELECT id_usuario FROM Usuario WHERE email = 'laura.gomez@nutritrack.test')    AS id_laura,
       (SELECT id_usuario FROM Usuario WHERE email = 'pedro.salcedo@nutritrack.test')  AS id_pedro,
       (SELECT id_usuario FROM Usuario WHERE email = 'andres.perez@nutritrack.test')   AS id_andres,
       (SELECT id_usuario FROM Usuario WHERE email = 'carlos.mendoza@nutritrack.test') AS id_carlos,
       (SELECT id_usuario FROM Usuario WHERE email = 'julian.castro@nutritrack.test')  AS id_julian
\gset


-- TRIGGER 1: alergias en el plan

-- 1.1 pasa: salmón para Laura
INSERT INTO PlanDieta_Alimento (id_plan, id_alimento, id_tipo_comida, cantidad_g)
SELECT p.id_plan, a.id_alimento, t.id_tipo_comida, 120
FROM PlanDieta p
JOIN Usuario u    ON u.id_usuario = p.id_usuario
JOIN Alimento a   ON a.nombre = 'Salmón cocido'
JOIN TipoComida t ON t.orden_dia = 3
WHERE u.email = 'laura.gomez@nutritrack.test' AND p.activo;

-- 1.2 pasa: mantequilla de maní para Andrés
INSERT INTO PlanDieta_Alimento (id_plan, id_alimento, id_tipo_comida, cantidad_g)
SELECT p.id_plan, a.id_alimento, t.id_tipo_comida, 30
FROM PlanDieta p
JOIN Usuario u    ON u.id_usuario = p.id_usuario
JOIN Alimento a   ON a.nombre = 'Mantequilla de maní'
JOIN TipoComida t ON t.orden_dia = 1
WHERE u.email = 'andres.perez@nutritrack.test' AND p.activo;

-- 1.3 falla: maní para Laura
DO $$
BEGIN
    INSERT INTO PlanDieta_Alimento (id_plan, id_alimento, id_tipo_comida, cantidad_g)
    SELECT p.id_plan, a.id_alimento, t.id_tipo_comida, 30
    FROM PlanDieta p
    JOIN Usuario u    ON u.id_usuario = p.id_usuario
    JOIN Alimento a   ON a.nombre = 'Maní tostado'
    JOIN TipoComida t ON t.orden_dia = 4
    WHERE u.email = 'laura.gomez@nutritrack.test' AND p.activo;
    RAISE NOTICE '1.3 NO FALLÓ';
EXCEPTION WHEN raise_exception THEN
    RAISE NOTICE '1.3 falla esperada: %', SQLERRM;
END $$;

-- 1.4 falla: camarones para Andrés
DO $$
BEGIN
    INSERT INTO PlanDieta_Alimento (id_plan, id_alimento, id_tipo_comida, cantidad_g)
    SELECT p.id_plan, a.id_alimento, t.id_tipo_comida, 150
    FROM PlanDieta p
    JOIN Usuario u    ON u.id_usuario = p.id_usuario
    JOIN Alimento a   ON a.nombre = 'Camarones cocidos'
    JOIN TipoComida t ON t.orden_dia = 5
    WHERE u.email = 'andres.perez@nutritrack.test' AND p.activo;
    RAISE NOTICE '1.4 NO FALLÓ';
EXCEPTION WHEN raise_exception THEN
    RAISE NOTICE '1.4 falla esperada: %', SQLERRM;
END $$;

-- 1.5 falla (UPDATE): leche entera para Mariana
DO $$
BEGIN
    UPDATE PlanDieta_Alimento pa
    SET id_alimento = (SELECT id_alimento FROM Alimento WHERE nombre = 'Leche entera')
    FROM PlanDieta p
    JOIN Usuario u ON u.id_usuario = p.id_usuario
    WHERE pa.id_plan = p.id_plan
      AND u.email = 'mariana.rios@nutritrack.test' AND p.activo
      AND pa.id_alimento = (SELECT id_alimento FROM Alimento WHERE nombre = 'Leche deslactosada');
    RAISE NOTICE '1.5 NO FALLÓ';
EXCEPTION WHEN raise_exception THEN
    RAISE NOTICE '1.5 falla esperada: %', SQLERRM;
END $$;


-- TRIGGER 2: solo bajo impacto

-- 2.1 pasa: tai chi para Carlos
INSERT INTO RutinaEjercicio_Tiempo (id_rutina, id_ejercicio, series, duracion_segundos)
SELECT re.id_rutina, e.id_ejercicio, 1, 900
FROM RutinaEjercicio re
JOIN Historial_IMC h ON h.id_historial = re.id_historial_base
JOIN Usuario u       ON u.id_usuario = h.id_usuario
JOIN Ejercicio e     ON e.nombre = 'Tai chi'
WHERE u.email = 'carlos.mendoza@nutritrack.test' AND re.activa;

-- 2.2 pasa: burpees para Andrés
INSERT INTO RutinaEjercicio_Repeticiones (id_rutina, id_ejercicio, series, repeticiones)
SELECT re.id_rutina, e.id_ejercicio, 3, 15
FROM RutinaEjercicio re
JOIN Historial_IMC h ON h.id_historial = re.id_historial_base
JOIN Usuario u       ON u.id_usuario = h.id_usuario
JOIN Ejercicio e     ON e.nombre = 'Burpees'
WHERE u.email = 'andres.perez@nutritrack.test' AND re.activa;

-- 2.3 falla: burpees para Carlos
DO $$
BEGIN
    INSERT INTO RutinaEjercicio_Repeticiones (id_rutina, id_ejercicio, series, repeticiones)
    SELECT re.id_rutina, e.id_ejercicio, 3, 10
    FROM RutinaEjercicio re
    JOIN Historial_IMC h ON h.id_historial = re.id_historial_base
    JOIN Usuario u       ON u.id_usuario = h.id_usuario
    JOIN Ejercicio e     ON e.nombre = 'Burpees'
    WHERE u.email = 'carlos.mendoza@nutritrack.test' AND re.activa;
    RAISE NOTICE '2.3 NO FALLÓ';
EXCEPTION WHEN raise_exception THEN
    RAISE NOTICE '2.3 falla esperada: %', SQLERRM;
END $$;

-- 2.4 falla: jumping jacks para Sofía
DO $$
BEGIN
    INSERT INTO RutinaEjercicio_Tiempo (id_rutina, id_ejercicio, series, duracion_segundos)
    SELECT re.id_rutina, e.id_ejercicio, 3, 30
    FROM RutinaEjercicio re
    JOIN Historial_IMC h ON h.id_historial = re.id_historial_base
    JOIN Usuario u       ON u.id_usuario = h.id_usuario
    JOIN Ejercicio e     ON e.nombre = 'Jumping jacks'
    WHERE u.email = 'sofia.herrera@nutritrack.test' AND re.activa;
    RAISE NOTICE '2.4 NO FALLÓ';
EXCEPTION WHEN raise_exception THEN
    RAISE NOTICE '2.4 falla esperada: %', SQLERRM;
END $$;

-- 2.5 falla (UPDATE): sentadilla con salto para Pedro
DO $$
BEGIN
    UPDATE RutinaEjercicio_Repeticiones rr
    SET id_ejercicio = (SELECT id_ejercicio FROM Ejercicio WHERE nombre = 'Sentadilla con salto')
    FROM RutinaEjercicio re
    JOIN Historial_IMC h ON h.id_historial = re.id_historial_base
    JOIN Usuario u       ON u.id_usuario = h.id_usuario
    WHERE rr.id_rutina = re.id_rutina
      AND u.email = 'pedro.salcedo@nutritrack.test' AND re.activa
      AND rr.id_ejercicio = (SELECT id_ejercicio FROM Ejercicio WHERE nombre = 'Sentadilla con peso corporal');
    RAISE NOTICE '2.5 NO FALLÓ';
EXCEPTION WHEN raise_exception THEN
    RAISE NOTICE '2.5 falla esperada: %', SQLERRM;
END $$;


-- TRIGGER 3: bitácora de mediciones

-- 3.1 pasa: usuario nuevo con 75 kg
INSERT INTO Usuario (nombre, email, contrasena_hash, peso_kg, altura_cm, fecha_nacimiento, sexo)
VALUES ('Usuario de prueba', 'prueba@nutritrack.test', '65536:ZGVtbw==:ZGVtbw==', 75, 170, '1998-05-05', 'M');

-- 3.2 pasa: cambia a 73 kg
UPDATE Usuario SET peso_kg = 73 WHERE email = 'prueba@nutritrack.test';

-- 3.3 pasa sin medición: cambia el nombre
UPDATE Usuario SET nombre = 'Usuario de prueba 2' WHERE email = 'prueba@nutritrack.test';

-- 3.4 falla: 20 kg
DO $$
BEGIN
    UPDATE Usuario SET peso_kg = 20 WHERE email = 'prueba@nutritrack.test';
    RAISE NOTICE '3.4 NO FALLÓ';
EXCEPTION WHEN check_violation THEN
    RAISE NOTICE '3.4 falla esperada: %', SQLERRM;
END $$;

-- 3.5 pasa sin duplicar: 71 kg directo en el historial y luego en el usuario
INSERT INTO Historial_IMC (id_usuario, peso_kg, altura_cm)
SELECT id_usuario, 71, 170 FROM Usuario WHERE email = 'prueba@nutritrack.test';
UPDATE Usuario SET peso_kg = 71 WHERE email = 'prueba@nutritrack.test';

-- esperado: 75, 73 y 71
SELECT h.peso_kg, h.altura_cm, h.fecha_registro
FROM Historial_IMC h
JOIN Usuario u ON u.id_usuario = h.id_usuario
WHERE u.email = 'prueba@nutritrack.test'
ORDER BY h.id_historial;


-- TRIGGER 4: dieta del plan

-- 4.1 pasa: plan omnívoro para Laura
INSERT INTO PlanDieta (id_usuario, kcal_objetivo, tipo_dieta)
VALUES (:id_laura, 1600, 'OMNIVORA');

-- 4.2 pasa: plan omnívoro para Mariana (tiene condiciones)
INSERT INTO PlanDieta (id_usuario, kcal_objetivo, tipo_dieta)
SELECT id_usuario, 1370, 'OMNIVORA' FROM Usuario WHERE email = 'mariana.rios@nutritrack.test';

-- 4.3 pasa: plan vegano para Julián (sin perfil)
INSERT INTO PlanDieta (id_usuario, kcal_objetivo, tipo_dieta)
VALUES (:id_julian, 1800, 'VEGANA');

-- 4.4 falla: plan vegano para Laura
DO $$
BEGIN
    INSERT INTO PlanDieta (id_usuario, kcal_objetivo, tipo_dieta)
    SELECT id_usuario, 1600, 'VEGANA' FROM Usuario WHERE email = 'laura.gomez@nutritrack.test';
    RAISE NOTICE '4.4 NO FALLÓ';
EXCEPTION WHEN raise_exception THEN
    RAISE NOTICE '4.4 falla esperada: %', SQLERRM;
END $$;


-- PROCEDIMIENTO 1: sp_alimentos_frecuentes

-- 5.1 pasa: hipotiroidismo
CALL sp_alimentos_frecuentes(:id_hipotiroidismo, 5);
FETCH ALL FROM cur_alimentos_frecuentes;
CLOSE cur_alimentos_frecuentes;

-- 5.2 pasa sin filas: asma
CALL sp_alimentos_frecuentes(:id_asma, 5);
FETCH ALL FROM cur_alimentos_frecuentes;
CLOSE cur_alimentos_frecuentes;

-- 5.3 falla: condición inexistente
DO $$
DECLARE c refcursor := 'cur_prueba';
BEGIN
    CALL sp_alimentos_frecuentes(9999, 5, c);
    RAISE NOTICE '5.3 NO FALLÓ';
EXCEPTION WHEN raise_exception THEN
    RAISE NOTICE '5.3 falla esperada: %', SQLERRM;
END $$;

-- 5.4 falla: límite 0
DO $$
DECLARE c refcursor := 'cur_prueba';
BEGIN
    CALL sp_alimentos_frecuentes(1, 0, c);
    RAISE NOTICE '5.4 NO FALLÓ';
EXCEPTION WHEN raise_exception THEN
    RAISE NOTICE '5.4 falla esperada: %', SQLERRM;
END $$;


-- PROCEDIMIENTO 2: sp_promedio_kcal_diario

-- 6.1 pasa: Laura, última semana
CALL sp_promedio_kcal_diario(:id_laura, current_date - 7, current_date);

-- 6.2 pasa con 0: Pedro sin consumos
CALL sp_promedio_kcal_diario(:id_pedro, current_date - 7, current_date);

-- 6.3 falla: fechas al revés
DO $$
DECLARE v numeric;
BEGIN
    CALL sp_promedio_kcal_diario(1, current_date, current_date - 7, v);
    RAISE NOTICE '6.3 NO FALLÓ';
EXCEPTION WHEN raise_exception THEN
    RAISE NOTICE '6.3 falla esperada: %', SQLERRM;
END $$;

-- 6.4 falla: usuario inexistente
DO $$
DECLARE v numeric;
BEGIN
    CALL sp_promedio_kcal_diario(9999, current_date - 7, current_date, v);
    RAISE NOTICE '6.4 NO FALLÓ';
EXCEPTION WHEN raise_exception THEN
    RAISE NOTICE '6.4 falla esperada: %', SQLERRM;
END $$;


-- PROCEDIMIENTO 3: sp_ejercicio_vs_objetivo

-- 7.1 pasa: Andrés, último mes
CALL sp_ejercicio_vs_objetivo(:id_andres, current_date - 29, current_date);

-- 7.2 pasa: Carlos, últimos 90 días
CALL sp_ejercicio_vs_objetivo(:id_carlos, current_date - 90, current_date);

-- 7.3 pasa sin objetivo: Julián sin perfil
CALL sp_ejercicio_vs_objetivo(:id_julian, current_date - 29, current_date);

-- 7.4 falla: fecha nula
DO $$
DECLARE d int; s bigint; m bigint; o numeric; pct numeric; pi numeric; pf numeric; cp numeric; cond text;
BEGIN
    CALL sp_ejercicio_vs_objetivo(1, NULL, current_date, d, s, m, o, pct, pi, pf, cp, cond);
    RAISE NOTICE '7.4 NO FALLÓ';
EXCEPTION WHEN raise_exception THEN
    RAISE NOTICE '7.4 falla esperada: %', SQLERRM;
END $$;

-- 7.5 falla: usuario inexistente
DO $$
DECLARE d int; s bigint; m bigint; o numeric; pct numeric; pi numeric; pf numeric; cp numeric; cond text;
BEGIN
    CALL sp_ejercicio_vs_objetivo(9999, current_date - 29, current_date, d, s, m, o, pct, pi, pf, cp, cond);
    RAISE NOTICE '7.5 NO FALLÓ';
EXCEPTION WHEN raise_exception THEN
    RAISE NOTICE '7.5 falla esperada: %', SQLERRM;
END $$;

ROLLBACK;
