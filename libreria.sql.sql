-- PROYECTO: LIBRERÍA (PostgreSQL 14+)
-- Primero:  CREATE DATABASE libreria;  y conectarse como superusuario (postgres).
-- Ejecutar bloque por bloque. Las pruebas marcadas "DEBE FALLAR" dan error a propósito.

---------------- 1. DDL ----------------
DROP SCHEMA IF EXISTS libreria CASCADE;
DROP ROLE IF EXISTS u_admin, u_vendedor, u_auditor;
DROP ROLE IF EXISTS rol_admin, rol_vendedor, rol_auditor;
CREATE SCHEMA libreria;
SET search_path TO libreria;

CREATE TABLE categoria (
  id_categoria INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  nombre VARCHAR(50) NOT NULL UNIQUE);
CREATE TABLE autor (
  id_autor INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  nombre VARCHAR(100) NOT NULL);
CREATE TABLE libro (
  id_libro INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  isbn VARCHAR(13) NOT NULL UNIQUE,
  titulo VARCHAR(150) NOT NULL,
  precio NUMERIC(10,2) NOT NULL CHECK (precio > 0),
  stock INT NOT NULL DEFAULT 0 CHECK (stock >= 0),
  id_categoria INT NOT NULL REFERENCES categoria);
CREATE TABLE libro_autor (
  id_libro INT REFERENCES libro ON DELETE CASCADE,
  id_autor INT REFERENCES autor,
  PRIMARY KEY (id_libro, id_autor));
CREATE TABLE cliente (
  id_cliente INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  nombre VARCHAR(100) NOT NULL,
  email VARCHAR(100) UNIQUE);
CREATE TABLE empleado (
  id_empleado INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  nombre VARCHAR(100) NOT NULL,
  salario NUMERIC(12,2) NOT NULL);
CREATE TABLE venta (
  id_venta INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  fecha TIMESTAMP NOT NULL DEFAULT now(),
  id_cliente INT NOT NULL REFERENCES cliente,
  id_empleado INT NOT NULL REFERENCES empleado);
CREATE TABLE detalle_venta (
  id_venta INT REFERENCES venta ON DELETE CASCADE,
  id_libro INT REFERENCES libro,
  cantidad INT NOT NULL CHECK (cantidad > 0),
  precio_unitario NUMERIC(10,2) NOT NULL,
  PRIMARY KEY (id_venta, id_libro));

ALTER TABLE cliente ADD COLUMN telefono VARCHAR(20);

---------------- 2. DML: datos ----------------
INSERT INTO categoria (nombre) VALUES ('Novela'), ('Tecnología'), ('Infantil'), ('Historia');
INSERT INTO autor (nombre) VALUES ('Gabriel García Márquez'), ('Abraham Silberschatz'),
  ('Henry Korth'), ('Rafael Pombo'), ('Yuval Noah Harari');
INSERT INTO libro (isbn,titulo,precio,stock,id_categoria) VALUES
  ('9780000000001','Cien años de soledad',65000,20,1),
  ('9780000000002','Fundamentos de bases de datos',180000,8,2),
  ('9780000000003','Cuentos pintados',32000,15,3),
  ('9780000000004','Sapiens',79000,12,4),
  ('9780000000005','El amor en los tiempos del cólera',58000,2,1);
INSERT INTO libro_autor VALUES (1,1),(2,2),(2,3),(3,4),(4,5),(5,1);
INSERT INTO empleado (nombre,salario) VALUES ('Laura Gómez',1900000), ('Andrés Ruiz',2100000);
-- 500 clientes y 20.000 ventas de prueba (volumen para demostrar índices)
INSERT INTO cliente (nombre,email)
  SELECT 'Cliente '||g, 'cliente'||g||'@correo.com' FROM generate_series(1,500) g;
INSERT INTO venta (fecha,id_cliente,id_empleado)
  SELECT TIMESTAMP '2026-01-01' + (g % 300) * INTERVAL '1 day', 1 + g % 499, 1 + g % 2
  FROM generate_series(1,20000) g;
INSERT INTO detalle_venta
  SELECT v.id_venta, l.id_libro, 1 + v.id_venta % 3, l.precio
  FROM venta v JOIN libro l ON l.id_libro = 1 + v.id_venta % 4;

UPDATE libro SET precio = precio * 1.05 WHERE id_categoria = 2;
INSERT INTO cliente (nombre,email) VALUES ('Temporal','temp@correo.com');
DELETE FROM cliente WHERE email = 'temp@correo.com';

---------------- 3. Álgebra y cálculo relacional ----------------
-- A) Selección + proyección: libros de más de 60.000
--    Álgebra: π titulo,precio (σ precio>60000 (libro))
--    Cálculo: { t.titulo, t.precio | libro(t) ∧ t.precio > 60000 }
SELECT titulo, precio FROM libro WHERE precio > 60000;

-- B) Reunión: título y categoría
--    Álgebra: π titulo,nombre (libro ⋈ categoria)
--    Cálculo: { l.titulo, c.nombre | libro(l) ∧ categoria(c) ∧ l.id_categoria = c.id_categoria }
SELECT l.titulo, c.nombre FROM libro l JOIN categoria c USING (id_categoria);

-- C) Diferencia: clientes sin compras
--    Álgebra: π id_cliente (cliente) − π id_cliente (venta)
--    Cálculo: { c.id_cliente | cliente(c) ∧ ¬∃v (venta(v) ∧ v.id_cliente = c.id_cliente) }
SELECT id_cliente FROM cliente EXCEPT SELECT id_cliente FROM venta;

---------------- 4. JOIN ----------------
-- INNER JOIN de varias tablas con agregación: ingresos por autor
SELECT a.nombre, SUM(d.cantidad * d.precio_unitario) AS ingresos
FROM autor a
JOIN libro_autor la USING (id_autor)
JOIN detalle_venta d USING (id_libro)
GROUP BY a.nombre ORDER BY ingresos DESC;
-- (en libros con varios autores, el ingreso completo se cuenta para cada uno)

-- LEFT JOIN: libros que nunca se han vendido
SELECT l.titulo FROM libro l
LEFT JOIN detalle_venta d USING (id_libro)
WHERE d.id_venta IS NULL;

---------------- 5. Vistas e índices ----------------
CREATE VIEW v_ventas AS
SELECT v.id_venta, v.fecha, c.nombre AS cliente, e.nombre AS vendedor,
       SUM(d.cantidad * d.precio_unitario) AS total
FROM venta v
JOIN cliente c USING (id_cliente)
JOIN empleado e USING (id_empleado)
JOIN detalle_venta d USING (id_venta)
GROUP BY v.id_venta, v.fecha, c.nombre, e.nombre;
SELECT * FROM v_ventas ORDER BY fecha DESC LIMIT 5;

ANALYZE;
EXPLAIN ANALYZE SELECT * FROM venta WHERE id_cliente = 42;   -- antes: Seq Scan
CREATE INDEX idx_venta_cliente ON venta (id_cliente);
EXPLAIN ANALYZE SELECT * FROM venta WHERE id_cliente = 42;   -- después: usa el índice

---------------- 6. TCL ----------------
BEGIN;
  INSERT INTO venta (id_cliente,id_empleado) VALUES (500,1);
  INSERT INTO detalle_venta
    SELECT currval(pg_get_serial_sequence('venta','id_venta')), id_libro, 1, precio
    FROM libro WHERE id_libro = 1;
  UPDATE libro SET stock = stock - 1 WHERE id_libro = 1;
  SAVEPOINT segundo_libro;
  UPDATE libro SET stock = stock - 10 WHERE id_libro = 5;  -- DEBE FALLAR: solo hay 2
  ROLLBACK TO SAVEPOINT segundo_libro;
COMMIT;
SELECT id_libro, stock FROM libro WHERE id_libro IN (1,5);

BEGIN;
  UPDATE libro SET precio = 1;   -- error humano: sin WHERE
ROLLBACK;
SELECT titulo, precio FROM libro;

---------------- 7. DCL: seguridad ----------------
CREATE ROLE rol_admin;
CREATE ROLE rol_vendedor;
CREATE ROLE rol_auditor;
-- Claves solo para la demostración
CREATE ROLE u_admin    LOGIN PASSWORD 'Admin_Demo_2026'    IN ROLE rol_admin;
CREATE ROLE u_vendedor LOGIN PASSWORD 'Vendedor_Demo_2026' IN ROLE rol_vendedor;
CREATE ROLE u_auditor  LOGIN PASSWORD 'Auditor_Demo_2026'  IN ROLE rol_auditor;

GRANT USAGE ON SCHEMA libreria TO rol_admin, rol_vendedor, rol_auditor;
GRANT ALL ON ALL TABLES IN SCHEMA libreria TO rol_admin;
GRANT SELECT ON categoria, autor, libro, libro_autor, cliente, venta, detalle_venta TO rol_vendedor;
GRANT INSERT ON cliente, venta, detalle_venta TO rol_vendedor;
GRANT UPDATE (stock) ON libro TO rol_vendedor;
GRANT SELECT ON ALL TABLES IN SCHEMA libreria TO rol_auditor;
REVOKE SELECT ON empleado FROM rol_auditor;   -- el auditor no ve salarios

---------------- 8. Pruebas de permisos ----------------
SET ROLE u_vendedor;
SELECT titulo, stock FROM libro;
DELETE FROM libro WHERE id_libro = 1;          -- DEBE FALLAR
UPDATE libro SET precio = 1 WHERE id_libro = 1; -- DEBE FALLAR
RESET ROLE;
SET ROLE u_auditor;

SET ROLE u_vendedor;
DELETE FROM libreria.libro WHERE id_libro = 1;
RESET ROLE;
SET ROLE u_auditor;
SELECT * FROM libreria.empleado;
RESET ROLE;
SELECT COUNT(*) FROM v_ventas;
SELECT * FROM empleado;                        -- DEBE FALLAR
RESET ROLE;

---------------- 9. Respaldo y restauración (en la TERMINAL) ----------------
-- pg_dump -U postgres -d libreria -F c -f libreria.backup
-- pg_dumpall -U postgres --roles-only -f roles.sql
-- createdb -U postgres libreria_restaurada
-- pg_restore -U postgres -d libreria_restaurada libreria.backup
-- psql -U postgres -d libreria_restaurada -c "SELECT COUNT(*) FROM libreria.venta;"

ROLLBACK;
SELECT l.titulo, c.nombre
FROM libreria.libro l
JOIN libreria.categoria c USING (id_categoria);

SELECT id_cliente FROM libreria.cliente
EXCEPT
SELECT id_cliente FROM libreria.venta;

SELECT l.titulo FROM libreria.libro l
LEFT JOIN libreria.detalle_venta d USING (id_libro)
WHERE d.id_venta IS NULL;

SET search_path TO libreria;
CREATE OR REPLACE VIEW v_ventas AS
SELECT v.id_venta, v.fecha, c.nombre AS cliente, e.nombre AS vendedor,
       SUM(d.cantidad * d.precio_unitario) AS total
FROM venta v
JOIN cliente c USING (id_cliente)
JOIN empleado e USING (id_empleado)
JOIN detalle_venta d USING (id_venta)
GROUP BY v.id_venta, v.fecha, c.nombre, e.nombre;
SELECT * FROM v_ventas ORDER BY fecha DESC LIMIT 5;

DROP INDEX IF EXISTS libreria.idx_venta_cliente;
ANALYZE libreria.venta;
EXPLAIN ANALYZE SELECT * FROM libreria.venta WHERE id_cliente = 42;

CREATE INDEX idx_venta_cliente ON libreria.venta (id_cliente);
EXPLAIN ANALYZE SELECT * FROM libreria.venta WHERE id_cliente = 42;

SET search_path TO libreria;
BEGIN;
INSERT INTO venta (id_cliente,id_empleado) VALUES (500,1);
INSERT INTO detalle_venta
  SELECT currval(pg_get_serial_sequence('venta','id_venta')), id_libro, 1, precio
  FROM libro WHERE id_libro = 1;
UPDATE libro SET stock = stock - 1 WHERE id_libro = 1;
SAVEPOINT segundo_libro;

UPDATE libro SET stock = stock - 10 WHERE id_libro = 5;

ROLLBACK TO SAVEPOINT segundo_libro;
COMMIT;
SELECT id_libro, stock FROM libro WHERE id_libro IN (1,5);

BEGIN;
UPDATE libro SET precio = 1;
SELECT titulo, precio FROM libro;

ROLLBACK;
SELECT titulo, precio FROM libro;

SET search_path TO libreria;
CREATE ROLE rol_admin;
CREATE ROLE rol_vendedor;
CREATE ROLE rol_auditor;
CREATE ROLE u_admin    LOGIN PASSWORD 'Admin_Demo_2026'    IN ROLE rol_admin;
CREATE ROLE u_vendedor LOGIN PASSWORD 'Vendedor_Demo_2026' IN ROLE rol_vendedor;
CREATE ROLE u_auditor  LOGIN PASSWORD 'Auditor_Demo_2026'  IN ROLE rol_auditor;

SET ROLE u_vendedor;
SELECT titulo, stock FROM libreria.libro;
DELETE FROM libreria.libro WHERE id_libro = 1;
RESET ROLE;

SET ROLE u_auditor;
SELECT COUNT(*) FROM libreria.v_ventas;
SELECT * FROM libreria.empleado;
RESET ROLE;

SELECT COUNT(*) FROM libreria.venta;

GRANT USAGE ON SCHEMA libreria TO rol_admin, rol_vendedor, rol_auditor;
GRANT ALL ON ALL TABLES IN SCHEMA libreria TO rol_admin;
GRANT SELECT ON categoria, autor, libro, libro_autor, cliente, venta, detalle_venta TO rol_vendedor;
GRANT INSERT ON cliente, venta, detalle_venta TO rol_vendedor;
GRANT UPDATE (stock) ON libro TO rol_vendedor;
GRANT SELECT ON ALL TABLES IN SCHEMA libreria TO rol_auditor;
REVOKE SELECT ON empleado FROM rol_auditor;

SET search_path TO libreria;
CREATE VIEW v_ventas AS
SELECT v.id_venta, v.fecha, c.nombre AS cliente, e.nombre AS vendedor,
       SUM(d.cantidad * d.precio_unitario) AS total
FROM venta v
JOIN cliente c USING (id_cliente)
JOIN empleado e USING (id_empleado)
JOIN detalle_venta d USING (id_venta)
GROUP BY v.id_venta, v.fecha, c.nombre, e.nombre;