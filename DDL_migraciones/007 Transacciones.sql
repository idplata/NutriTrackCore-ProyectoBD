-- 007 transacciones de NutriTrack Core
-- Ejecutar con psql -f, sin ON_ERROR_STOP (T3 y T4 fallan a propósito).
-- Usa un usuario propio: tx.demo@nutritrack.test


-- T1. COMMIT
-- Crea un usuario y su primera foto de comida. Todo se confirma.
-- Queda: usuario, 1 medición, 1 registro.
BEGIN;

INSERT INTO Usuario (nombre, email, contrasena_hash, peso_kg, altura_cm, fecha_nacimiento, sexo)
VALUES ('Usuario Transacciones', 'tx.demo@nutritrack.test', 'hash_de_prueba', 70, 170, '2000-01-01', 'O');

INSERT INTO RegistroConsumo (id_usuario, kcal_estimadas, nivel_estimacion)
SELECT id_usuario, 250, 0.9 FROM Usuario WHERE email = 'tx.demo@nutritrack.test';

INSERT INTO RegistroConsumo_Alimento (id_registro, id_alimento, gramos_estimados)
VALUES ((SELECT MAX(r.id_registro) FROM RegistroConsumo r
         JOIN Usuario u ON u.id_usuario = r.id_usuario
         WHERE u.email = 'tx.demo@nutritrack.test'),
        (SELECT MIN(id_alimento) FROM Alimento),
        150);

COMMIT;

SELECT (SELECT COUNT(*) FROM Usuario WHERE email = 'tx.demo@nutritrack.test')            AS usuarios,
       (SELECT COUNT(*) FROM Historial_IMC h JOIN Usuario u USING (id_usuario)
         WHERE u.email = 'tx.demo@nutritrack.test')                                      AS mediciones,
       (SELECT COUNT(*) FROM RegistroConsumo r JOIN Usuario u USING (id_usuario)
         WHERE u.email = 'tx.demo@nutritrack.test')                                      AS registros;


-- T2. ROLLBACK
-- Cambia el peso e inserta un registro, y luego se cancela todo.
-- Queda: nada (peso 70, 1 medición, 1 registro).
BEGIN;

UPDATE Usuario SET peso_kg = 75 WHERE email = 'tx.demo@nutritrack.test';

INSERT INTO RegistroConsumo (id_usuario, kcal_estimadas, nivel_estimacion)
SELECT id_usuario, 900, 0.5 FROM Usuario WHERE email = 'tx.demo@nutritrack.test';

-- Dentro de la transacción sí se ven los cambios (peso 75, 2 mediciones, 2 registros)
SELECT u.peso_kg,
       (SELECT COUNT(*) FROM Historial_IMC h WHERE h.id_usuario = u.id_usuario)    AS mediciones,
       (SELECT COUNT(*) FROM RegistroConsumo r WHERE r.id_usuario = u.id_usuario)  AS registros
FROM Usuario u WHERE u.email = 'tx.demo@nutritrack.test';

ROLLBACK;

-- Después del ROLLBACK vuelve a peso 70, 1 medición, 1 registro
SELECT u.peso_kg,
       (SELECT COUNT(*) FROM Historial_IMC h WHERE h.id_usuario = u.id_usuario)    AS mediciones,
       (SELECT COUNT(*) FROM RegistroConsumo r WHERE r.id_usuario = u.id_usuario)  AS registros
FROM Usuario u WHERE u.email = 'tx.demo@nutritrack.test';


-- T3. ROLLBACK TO SAVEPOINT
-- Guarda el registro A, falla el B (5000 g) y se vuelve al savepoint; luego guarda el C.
-- Queda: A y C. El B no queda.
BEGIN;

-- Registro A
INSERT INTO RegistroConsumo (id_usuario, kcal_estimadas, nivel_estimacion)
SELECT id_usuario, 120, 0.8 FROM Usuario WHERE email = 'tx.demo@nutritrack.test';

INSERT INTO RegistroConsumo_Alimento (id_registro, id_alimento, gramos_estimados)
VALUES ((SELECT MAX(r.id_registro) FROM RegistroConsumo r
         JOIN Usuario u ON u.id_usuario = r.id_usuario
         WHERE u.email = 'tx.demo@nutritrack.test'),
        (SELECT MIN(id_alimento) FROM Alimento),
        100);

SAVEPOINT before_registro_b;

-- Registro B
INSERT INTO RegistroConsumo (id_usuario, kcal_estimadas, nivel_estimacion)
SELECT id_usuario, 5000, 0.4 FROM Usuario WHERE email = 'tx.demo@nutritrack.test';

INSERT INTO RegistroConsumo_Alimento (id_registro, id_alimento, gramos_estimados)
VALUES ((SELECT MAX(r.id_registro) FROM RegistroConsumo r
         JOIN Usuario u ON u.id_usuario = r.id_usuario
         WHERE u.email = 'tx.demo@nutritrack.test'),
        (SELECT MIN(id_alimento) FROM Alimento),
        5000);   -- ERROR: viola registroalimento_gramos_rango (máximo 2000)

ROLLBACK TO SAVEPOINT before_registro_b;

-- Registro C (corregido)
INSERT INTO RegistroConsumo (id_usuario, kcal_estimadas, nivel_estimacion)
SELECT id_usuario, 80, 0.8 FROM Usuario WHERE email = 'tx.demo@nutritrack.test';

INSERT INTO RegistroConsumo_Alimento (id_registro, id_alimento, gramos_estimados)
VALUES ((SELECT MAX(r.id_registro) FROM RegistroConsumo r
         JOIN Usuario u ON u.id_usuario = r.id_usuario
         WHERE u.email = 'tx.demo@nutritrack.test'),
        (SELECT MIN(id_alimento) FROM Alimento),
        60);

COMMIT;

-- Deben salir 3 registros: 250, 120 y 80 kcal
SELECT r.id_registro, r.kcal_estimadas
FROM RegistroConsumo r
JOIN Usuario u ON u.id_usuario = r.id_usuario
WHERE u.email = 'tx.demo@nutritrack.test'
ORDER BY r.id_registro;


-- T4. COMMIT que termina en ROLLBACK
-- Una sentencia falla (peso 500 kg) y la transacción queda abortada.
-- Aunque se escriba COMMIT, PostgreSQL responde ROLLBACK y deshace todo.
-- Queda: nada (siguen los 3 registros y el peso 70).
BEGIN;

INSERT INTO RegistroConsumo (id_usuario, kcal_estimadas, nivel_estimacion)
SELECT id_usuario, 300, 0.7 FROM Usuario WHERE email = 'tx.demo@nutritrack.test';

UPDATE Usuario SET peso_kg = 500 WHERE email = 'tx.demo@nutritrack.test';  -- ERROR: viola usuario_peso_positivo (máximo 300)

-- Esta se ignora: la transacción ya está abortada
INSERT INTO RegistroConsumo (id_usuario, kcal_estimadas, nivel_estimacion)
SELECT id_usuario, 100, 0.7 FROM Usuario WHERE email = 'tx.demo@nutritrack.test';

COMMIT;   -- el servidor responde ROLLBACK

SELECT u.peso_kg,
       (SELECT COUNT(*) FROM RegistroConsumo r WHERE r.id_usuario = u.id_usuario) AS registros
FROM Usuario u WHERE u.email = 'tx.demo@nutritrack.test';


-- Limpieza (opcional, para repetir la demostración)
-- DELETE FROM Usuario WHERE email = 'tx.demo@nutritrack.test';