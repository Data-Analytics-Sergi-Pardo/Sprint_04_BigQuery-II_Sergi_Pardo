# Nivell 1
# Exercici 1
SELECT
  t.transaction_id,
  t.timestamp,
  c.country
FROM `sprint3-analytics-sergi-pardo.sprint3_silver.transactions_clean` AS t
INNER JOIN `sprint3-analytics-sergi-pardo.sprint3_silver.companies_clean` AS c
  ON t.business_id = c.company_id
WHERE c.country = 'Germany'
AND DATE(t.timestamp) = '2022-03-12';

WHERE EXTRACT(YEAR FROM t.timestamp) = 2022

WHERE DATE(t.timestamp) >= '2022-01-01'
  AND DATE(t.timestamp) <  '2023-01-01'

# Exercici 2
-- Creación de la tabla intermedia sprint3_silver.transactions_recent a partir de la tabla sprint3_silver.transactions_clean
CREATE OR REPLACE TABLE `sprint3_silver.transactions_recent` AS
SELECT
  * EXCEPT(timestamp),
  TIMESTAMP_SUB(
    CURRENT_TIMESTAMP(),
    INTERVAL CAST(RAND() * 50 AS INT64) DAY
  ) AS timestamp
FROM `sprint3_silver.transactions_clean`;

-- Comprobación
SELECT MIN(timestamp) AS min_ts, MAX(timestamp) AS max_ts, COUNT(*) AS filas
FROM `sprint3_silver.transactions_recent`;

-- Creación de la tabla definitiva sprint3_gold.fact_transactions_optimized a partir de los datos recientes de transactions_recent
CREATE OR REPLACE TABLE `sprint3_gold.fact_transactions_optimized`
PARTITION BY DATE(timestamp)
CLUSTER BY business_id
AS
SELECT *
FROM `sprint3_silver.transactions_recent`;

-- Comprobación para ver cuantos bytes procesará la consulta y poder comparar con el ejercicio 1.
SELECT * FROM `sprint3_gold.fact_transactions_optimized`
WHERE DATE(timestamp) = CURRENT_DATE() - 5;

# Exercici 3
SELECT * 
FROM `sprint3_silver.transactions_recent`
WHERE DATE(timestamp) >= DATE_SUB(CURRENT_DATE(), INTERVAL 30 DAY);

SELECT * 
FROM `sprint3_gold.fact_transactions_optimized`
WHERE DATE(timestamp) >= DATE_SUB(CURRENT_DATE(), INTERVAL 30 DAY);

# Exercici 4
CREATE OR REPLACE MATERIALIZED VIEW `sprint3_gold.mv_daily_sales`
AS
SELECT
  DATE(timestamp) AS sale_date,
  SUM(amount) AS total_sales,
  COUNT(*) AS num_transactions
FROM `sprint3_gold.fact_transactions_optimized`
WHERE declined = 0
GROUP BY sale_date;

-- Consulta
SELECT
  sale_date,
  ROUND(total_sales, 2) AS total_sales,
  num_transactions
FROM `sprint3_gold.mv_daily_sales`
ORDER BY sale_date;

# Nivell 2
# Exercici 1
-- Creación de la CTE (Common Table Expression)
WITH VIP_Stats AS (
  SELECT
    user_id,
    SUM(amount)           AS total_gastat,
    COUNT(transaction_id) AS num_compres,
    AVG(amount)           AS tiquet_mig,
    MAX(amount)           AS max_compra
  FROM `sprint3-analytics-sergi-pardo.sprint3_silver.transactions_clean`
  WHERE declined = 0
  GROUP BY user_id
  HAVING total_gastat > 500
)
SELECT
  us.user_id,
  CONCAT(us.name, ' ', us.surname) AS nom_complet,
  us.email,
  v.num_compres,
  ROUND(v.tiquet_mig, 2)   AS tiquet_mig,
  ROUND(v.max_compra, 2)   AS max_compra,
  ROUND(v.total_gastat, 2) AS total_gastat
FROM VIP_Stats AS v
INNER JOIN `sprint3-analytics-sergi-pardo.sprint3_silver.users_combined` AS us
  ON us.user_id = v.user_id
ORDER BY v.total_gastat DESC;

-- Compruebo cuantas filas cumplen con el criterio, ya que todas lo cumplian y parecía sospechoso de error.
WITH VIP_Stats AS (
  SELECT
    user_id,
    SUM(amount)               AS total_gastat,
    COUNT(transaction_id)     AS num_compres,
    ROUND(AVG(amount), 2)     AS tiquet_mig,
    MAX(amount)               AS max_compra
  FROM `sprint3-analytics-sergi-pardo.sprint3_silver.transactions_clean`
  WHERE declined = 0
  GROUP BY user_id
  HAVING total_gastat > 500
)
SELECT COUNT(*) FROM VIP_Stats;

-- Comrpuebo directamente en transacctions sacando el MIN de compras.
SELECT COUNT(DISTINCT user_id), MIN(total), MAX(total) FROM (
  SELECT user_id, SUM(amount) AS total
  FROM `sprint3_silver.transactions_clean`
  WHERE declined = 0 GROUP BY user_id);

# Exercici 2
WITH vendes AS (
  SELECT
    sale_date AS Data,
    total_sales AS Vendes_Avui,
    LAG(total_sales) OVER (ORDER BY sale_date) AS Vendes_Ahir
  FROM `sprint3_gold.mv_daily_sales`
)
SELECT
  Data,
  ROUND(Vendes_Avui, 2) AS Vendes_Avui,
  ROUND(Vendes_Ahir, 2) AS Vendes_Ahir,
  ROUND(SAFE_DIVIDE(Vendes_Avui - Vendes_Ahir, Vendes_Ahir) * 100, 2) AS Diff_Percentual
FROM vendes
ORDER BY Data;

/*
0. FROM: lee la vista materializada, donde cada fila ya es un día con su total de ventas.
1 y 2. Cogen la fecha y las ventas del día y les ponen los alias del enunciado.
3. LAG … OVER (ORDER BY sale_date): ordena las filas por fecha y trae el total_sales de la fila anterior. El primer día da NULL.
4a. Numerador: ventas de hoy menos las de ayer, o sea la diferencia absoluta.
4b. Denominador: las ventas de ayer. Hay que repetir el LAG porque no se puede usar el alias Vendes_Ahir dentro del mismo SELECT donde se define.
5. SAFE_DIVIDE(a, b): hace a / b, pero devuelve NULL en lugar de error si b es 0 o NULL.
6. × 100 y ROUND(…, 2): lo pasa a porcentaje con 2 decimales.
7. ORDER BY: ordena el resultado final por fecha (es independiente del ORDER BY del OVER).

Fórmula: (Hoy − Ayer) / Ayer × 100

Pros y contras frente a la CTE:

✅ Es una sola consulta, sin bloques intermedios.
❌ Repite el LAG tres veces, así que es menos legible y si cambias la ventana tienes que tocarlo en tres sitios.
➖ El coste y la velocidad son los mismos, porque BigQuery calcula la ventana una sola vez.
*/
SELECT
  sale_date AS Data,
  total_sales AS Vendes_Avui,
  LAG(total_sales) OVER (ORDER BY sale_date) AS Vendes_Ahir,
  ROUND(
    SAFE_DIVIDE(
      total_sales - LAG(total_sales) OVER (ORDER BY sale_date),
      LAG(total_sales) OVER (ORDER BY sale_date)
    ) * 100, 2
  ) AS Diff_Percentual
FROM `sprint3_gold.mv_daily_sales`
ORDER BY Data;

# Exercici 3

SELECT
  sale_date AS Data,
  ROUND(total_sales, 2) AS Vendes_Dia,
  ROUND(
    SUM(total_sales) OVER (
      PARTITION BY EXTRACT(YEAR FROM sale_date)
      ORDER BY sale_date
      ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
    ), 2
  ) AS Vendes_Acumulades_YTD
FROM `sprint3_gold.mv_daily_sales`
ORDER BY Data;

# Exercici 4

WITH les_tres_primeres_compres AS (
  SELECT
    user_id,
    DATE(timestamp) AS data_compra,
    amount,
    ROW_NUMBER() OVER (PARTITION BY user_id ORDER BY timestamp) AS num_compra
  FROM `sprint3_silver.transactions_clean`  
  WHERE declined = 0                -- solo compras válidas
  QUALIFY num_compra <= 3               -- filtramos ANTES de agregar
),
resum AS (
  SELECT
    user_id,
    MAX(IF(num_compra = 3, data_compra, NULL)) AS data_3a_compra,
    MAX(IF(num_compra = 3, amount, NULL))      AS import_3a_compra,
    ROUND(AVG(amount), 2)                      AS mitjana_3_primeres
  FROM les_tres_primeres_compres
  GROUP BY user_id
  HAVING COUNT(*) = 3                   -- solo quien ha llegado a la 3a
)
SELECT
  r.user_id,
  CONCAT(u.name, ' ', u.surname) AS nom_complet,
  u.email,
  r.data_3a_compra,
  r.import_3a_compra,
  r.mitjana_3_primeres
FROM resum r
JOIN `sprint3_silver.users_combined` u USING (user_id)
ORDER BY r.mitjana_3_primeres DESC;

# Nivell 3

# Exercici 1

CREATE OR REPLACE TABLE `sprint3_silver.dim_transactions_flat` AS
SELECT
  t.transaction_id,
  DATE(t.timestamp)        AS timestamp,
  t.amount                 AS total_ticket,
  p.product_id             AS product_sku,
  p.name                   AS product_name,
  p.price                  AS product_price
FROM `sprint3_silver.transactions_clean` t
CROSS JOIN UNNEST(t.product_ids) AS pid
JOIN `sprint3_silver.products_clean` p
  ON pid = p.product_id
WHERE t.declined = 0;   -- solo transacciones realizadas

-- Comprobación

SELECT
  (SELECT SUM(ARRAY_LENGTH(product_ids))
   FROM `sprint3_silver.transactions_clean`
   WHERE declined = 0) AS productos_en_arrays,
  (SELECT COUNT(*) FROM `sprint3_silver.dim_transactions_flat`) AS filas_tabla_plana;

# Exercici 2

SELECT
  product_sku,
  product_name,
  COUNT(*) AS unitats_venudes,
  RANK() OVER (ORDER BY COUNT(*) DESC) AS posicio
FROM `sprint3_silver.dim_transactions_flat`
GROUP BY product_sku, product_name
QUALIFY posicio <= 5
ORDER BY posicio;

# Exercici 3

-- Creación de la UDF

CREATE OR REPLACE FUNCTION `sprint3_gold.calculate_tax`(amount FLOAT64)
RETURNS FLOAT64
AS (
  ROUND(amount * 1.21, 2)
);

-- Comprobación

SELECT `sprint3_gold.calculate_tax`(100.0) AS prueba;  -- debe dar 121.0

-- Modificación de la tabla añadiendo la columna para el IVA

CREATE OR REPLACE TABLE `sprint3_silver.dim_transactions_flat` AS
SELECT
  t.transaction_id,
  DATE(t.timestamp)                     AS timestamp,
  t.amount                              AS total_ticket,
  p.product_id                          AS product_sku,
  p.name                                AS product_name,
  p.price                               AS product_price,
  `sprint3_gold.calculate_tax`(p.price) AS product_price_tax_inc
FROM `sprint3_silver.transactions_clean` t
CROSS JOIN UNNEST(t.product_ids) AS pid
JOIN `sprint3_silver.products_clean` p
  ON pid = p.product_id
WHERE t.declined = 0;

-- Comprobación sobre la estacionalidad semanal en las ventas de la nueva tabla

SELECT
  FORMAT_DATE('%A', timestamp) AS dia_semana,
  EXTRACT(DAYOFWEEK FROM timestamp) AS orden,
  ROUND(SUM(product_price_tax_inc), 2) AS ingressos
FROM `sprint3_silver.dim_transactions_flat`
GROUP BY dia_semana, orden
ORDER BY orden;
