-- 005 banco de consultas de NutriTrack Core
-- El usuario de una rutina se obtiene por RutinaEjercicio.id_historial_base -> Historial_IMC.id_usuario.


-- Q1. REUNIÓN DE 3 TABLAS
-- Rúbrica: es la consulta de tres tablas.
-- Pregunta: ¿de qué usuario es cada rutina activa y con qué intensidad se generó?
SELECT u.nombre AS usuario,
       re.id_rutina,
       re.nivel_intensidad,
       re.fecha_generacion,
       h.peso_kg AS peso_base
FROM RutinaEjercicio re
JOIN Historial_IMC h ON h.id_historial = re.id_historial_base
JOIN Usuario u       ON u.id_usuario = h.id_usuario
WHERE re.activa
ORDER BY u.nombre;


-- Q2. REUNIÓN EXTERNA QUE CONSERVA A LOS QUE NO TIENEN NINGUNO
-- Rúbrica: es la consulta externa que conserva a los que no tienen ninguno.
-- Pregunta: ¿cuántas fotos de comida ha registrado cada usuario, incluidos los que no tienen ninguna?
SELECT u.nombre,
       COUNT(r.id_registro)                     AS registros,
       COALESCE(ROUND(SUM(r.kcal_estimadas)), 0) AS kcal_totales,
       MAX(r.fecha_hora)                        AS ultimo_registro
FROM Usuario u
LEFT JOIN RegistroConsumo r ON r.id_usuario = u.id_usuario
GROUP BY u.id_usuario, u.nombre
ORDER BY registros, u.nombre;


-- Q3. CONDICIÓN SOBRE LA TABLA DE LA DERECHA EN EL ON
-- Rúbrica: es la consulta con la condición sobre la tabla de la derecha en el ON.
-- Pregunta: ¿cuál es el plan de dieta activo de cada usuario? (también los que no tienen)
SELECT u.nombre,
       p.id_plan,
       p.kcal_objetivo,
       p.tipo_dieta,
       p.fecha_generacion
FROM Usuario u
LEFT JOIN PlanDieta p ON p.id_usuario = u.id_usuario
                     AND p.activo
ORDER BY u.nombre;

-- Contraste: el mismo filtro en el WHERE descarta las filas con NULL y el LEFT JOIN
-- se comporta como un JOIN interno; Julián desaparece (7 filas).
SELECT u.nombre, p.id_plan, p.kcal_objetivo
FROM Usuario u
LEFT JOIN PlanDieta p ON p.id_usuario = u.id_usuario
WHERE p.activo
ORDER BY u.nombre;


-- Q4. REUNIÓN DE 4 TABLAS
-- Consulta extra (no es una de las tres que pide la rúbrica).
-- Pregunta: ¿qué alimentos, en qué cantidad y con cuántas kcal tiene cada comida del plan activo de Laura?
SELECT tc.orden_dia,
       tc.nombre AS comida,
       a.nombre  AS alimento,
       pda.cantidad_g,
       ROUND(pda.cantidad_g * a.calorias_100g / 100, 1) AS kcal
FROM PlanDieta p
JOIN PlanDieta_Alimento pda ON pda.id_plan = p.id_plan
JOIN Alimento a             ON a.id_alimento = pda.id_alimento
JOIN TipoComida tc          ON tc.id_tipo_comida = pda.id_tipo_comida
JOIN Usuario u              ON u.id_usuario = p.id_usuario
WHERE p.activo
  AND u.email = 'laura.gomez@nutritrack.test'
ORDER BY tc.orden_dia, a.nombre;


-- Q5. AGREGACIÓN CON GROUP BY Y HAVING
-- Pregunta: ¿qué rutinas tienen menos del 50 % de sus sesiones completadas?
-- Filas: una por rutina con cumplimiento menor a 50 %. Las rutinas sin sesiones no
-- aparecen
SELECT u.nombre AS usuario,
       s.id_rutina,
       COUNT(*)                              AS sesiones,
       COUNT(*) FILTER (WHERE s.completada)  AS completadas,
       ROUND(100.0 * COUNT(*) FILTER (WHERE s.completada) / COUNT(*), 1) AS pct_cumplimiento
FROM SeguimientoRutina s
JOIN RutinaEjercicio re ON re.id_rutina = s.id_rutina
JOIN Historial_IMC h    ON h.id_historial = re.id_historial_base
JOIN Usuario u          ON u.id_usuario = h.id_usuario
GROUP BY u.id_usuario, u.nombre, s.id_rutina
HAVING 100.0 * COUNT(*) FILTER (WHERE s.completada) / COUNT(*) < 50
ORDER BY pct_cumplimiento;


-- Q6. CTE
-- Pregunta: ¿cuánto cambió el peso de cada usuario entre su primera y su última medición?
-- Filas: solo usuarios con 2 o más mediciones (Sofía y Julián tienen una).
WITH ordenado AS (
    SELECT id_usuario,
           peso_kg,
           ROW_NUMBER() OVER (PARTITION BY id_usuario ORDER BY fecha_registro, id_historial)           AS rn_asc,
           ROW_NUMBER() OVER (PARTITION BY id_usuario ORDER BY fecha_registro DESC, id_historial DESC) AS rn_desc
    FROM Historial_IMC
)
SELECT u.nombre,
       MAX(o.peso_kg) FILTER (WHERE o.rn_asc = 1)  AS peso_inicial,
       MAX(o.peso_kg) FILTER (WHERE o.rn_desc = 1) AS peso_final,
       MAX(o.peso_kg) FILTER (WHERE o.rn_desc = 1)
         - MAX(o.peso_kg) FILTER (WHERE o.rn_asc = 1) AS cambio_kg
FROM ordenado o
JOIN Usuario u ON u.id_usuario = o.id_usuario
GROUP BY u.id_usuario, u.nombre
HAVING COUNT(*) > 1
ORDER BY cambio_kg;


-- Q7. REUNIÓN DE 7 TABLAS (consulta de seguridad)
-- Pregunta: ¿algún plan activo incluye un alimento que provoca una alergia del usuario?
-- Filas esperadas: 0; cualquier fila es un riesgo de salud.
SELECT u.nombre AS usuario,
       al.nombre AS alergia,
       ua.severidad,
       a.nombre AS alimento_peligroso
FROM PlanDieta p
JOIN Usuario u              ON u.id_usuario = p.id_usuario
JOIN PlanDieta_Alimento pda ON pda.id_plan = p.id_plan
JOIN Alergia_Alimento aa    ON aa.id_alimento = pda.id_alimento
JOIN Usuario_Alergia ua     ON ua.id_alergia = aa.id_alergia
                           AND ua.id_usuario = p.id_usuario
JOIN Alergia al             ON al.id_alergia = aa.id_alergia
JOIN Alimento a             ON a.id_alimento = pda.id_alimento
WHERE p.activo
ORDER BY u.nombre, al.nombre;


-- Q8. SUBCONSULTA
-- Pregunta: ¿qué usuarios con una condición "solo bajo impacto" tienen ejercicios de alto impacto en su rutina activa?
SELECT DISTINCT u.nombre AS usuario,
                re.id_rutina,
                e.nombre AS ejercicio_no_apto
FROM RutinaEjercicio re
JOIN Historial_IMC h ON h.id_historial = re.id_historial_base
JOIN Usuario u       ON u.id_usuario = h.id_usuario
JOIN (SELECT id_rutina, id_ejercicio FROM RutinaEjercicio_Repeticiones
      UNION ALL
      SELECT id_rutina, id_ejercicio FROM RutinaEjercicio_Tiempo) ree
                     ON ree.id_rutina = re.id_rutina
JOIN Ejercicio e     ON e.id_ejercicio = ree.id_ejercicio
WHERE re.activa
  AND NOT e.bajo_impacto
  AND h.id_usuario IN (
        SELECT uc.id_usuario
        FROM Usuario_Condicion uc
        JOIN ReglaCondicion r ON r.id_condicion = uc.id_condicion
        WHERE r.tipo_regla = 'solo_bajo_impacto')
ORDER BY u.nombre;


-- Q9. AGREGACIÓN CON REUNIÓN
-- Pregunta: ¿cuántas kcal consumió cada usuario hoy frente a la meta de su plan activo?
-- Filas: solo usuarios que registraron comida hoy y tienen plan activo.
WITH consumo_hoy AS (
    SELECT id_usuario,
           SUM(kcal_estimadas) AS kcal
    FROM RegistroConsumo
    WHERE fecha_hora >= current_date
      AND fecha_hora <  current_date + 1
    GROUP BY id_usuario
)
SELECT u.nombre,
       ROUND(c.kcal, 1)                  AS kcal_consumidas,
       p.kcal_objetivo,
       ROUND(c.kcal - p.kcal_objetivo, 1) AS diferencia
FROM consumo_hoy c
JOIN Usuario u   ON u.id_usuario = c.id_usuario
JOIN PlanDieta p ON p.id_usuario = u.id_usuario AND p.activo
ORDER BY diferencia DESC;


-- Q10. ÍNDICE
-- Consulta extra: muestra el efecto del índice con EXPLAIN ANALYZE.
-- Detalle de lo que comió un usuario en un día (EXPLAIN ANALYZE antes y después del índice).
EXPLAIN ANALYZE
SELECT r.id_registro,
       r.fecha_hora,
       a.nombre AS alimento,
       l.gramos_estimados,
       ROUND(l.gramos_estimados * a.calorias_100g / 100, 1) AS kcal
FROM RegistroConsumo r
JOIN RegistroConsumo_Alimento l ON l.id_registro = r.id_registro
JOIN Alimento a                 ON a.id_alimento = l.id_alimento
WHERE r.id_usuario = 1
  AND r.fecha_hora >= current_date - 3
  AND r.fecha_hora <  current_date - 2;

CREATE INDEX IF NOT EXISTS idx_consumo_usuario_fecha
    ON RegistroConsumo (id_usuario, fecha_hora);

-- Después: con el índice, debería usar Index Scan o Bitmap Index Scan.
-- (Con pocas filas el planificador puede seguir eligiendo Seq Scan; compara los tiempos.)
EXPLAIN ANALYZE
SELECT r.id_registro,
       r.fecha_hora,
       a.nombre AS alimento,
       l.gramos_estimados,
       ROUND(l.gramos_estimados * a.calorias_100g / 100, 1) AS kcal
FROM RegistroConsumo r
JOIN RegistroConsumo_Alimento l ON l.id_registro = r.id_registro
JOIN Alimento a                 ON a.id_alimento = l.id_alimento
WHERE r.id_usuario = 1
  AND r.fecha_hora >= current_date - 3
  AND r.fecha_hora <  current_date - 2;

-- 006 índices
-- Las claves primarias y los UNIQUE ya tienen índice. Las PK compuestas
-- (por ejemplo PlanDieta_Alimento (id_plan, id_alimento, id_tipo_comida)) sirven
-- para buscar por su primera columna, pero no por las demás.


-- Consumo: la tabla que más crece (consultas por usuario y día: Q10 y sp_promedio_kcal_diario)
CREATE INDEX IF NOT EXISTS idx_consumo_usuario_fecha     ON RegistroConsumo (id_usuario, fecha_hora);
CREATE INDEX IF NOT EXISTS idx_consumoalim_alimento      ON RegistroConsumo_Alimento (id_alimento);
-- id_registro de RegistroConsumo_Alimento ya queda cubierto por el UNIQUE (id_registro, id_alimento).

-- Seguimiento (Q5 y sp_ejercicio_vs_objetivo) e historial de IMC (Q6 y sp_ejercicio_vs_objetivo)
CREATE INDEX IF NOT EXISTS idx_seguimiento_rutina        ON SeguimientoRutina (id_rutina);
CREATE INDEX IF NOT EXISTS idx_historial_usuario_fecha   ON Historial_IMC (id_usuario, fecha_registro, id_historial);

-- Claves foráneas sin índice
CREATE INDEX IF NOT EXISTS idx_regla_condicion           ON ReglaCondicion (id_condicion);
CREATE INDEX IF NOT EXISTS idx_plan_usuario              ON PlanDieta (id_usuario);
CREATE INDEX IF NOT EXISTS idx_rutina_historial          ON RutinaEjercicio (id_historial_base);
CREATE INDEX IF NOT EXISTS idx_rutina_plan               ON RutinaEjercicio (id_plan_dieta);
CREATE INDEX IF NOT EXISTS idx_usuariocond_condicion     ON Usuario_Condicion (id_condicion);
CREATE INDEX IF NOT EXISTS idx_usuarioalergia_alergia    ON Usuario_Alergia (id_alergia);
CREATE INDEX IF NOT EXISTS idx_alergiaalim_alimento      ON Alergia_Alimento (id_alimento);
CREATE INDEX IF NOT EXISTS idx_excluido_alimento         ON Usuario_AlimentoExcluido (id_alimento);
CREATE INDEX IF NOT EXISTS idx_pda_alimento              ON PlanDieta_Alimento (id_alimento);
CREATE INDEX IF NOT EXISTS idx_pda_tipo_comida           ON PlanDieta_Alimento (id_tipo_comida);
CREATE INDEX IF NOT EXISTS idx_rutinarep_ejercicio       ON RutinaEjercicio_Repeticiones (id_ejercicio);
CREATE INDEX IF NOT EXISTS idx_rutinatiempo_ejercicio    ON RutinaEjercicio_Tiempo (id_ejercicio);
CREATE INDEX IF NOT EXISTS idx_rutinacond_condicion      ON RutinaEjercicio_Condicion (id_condicion);
