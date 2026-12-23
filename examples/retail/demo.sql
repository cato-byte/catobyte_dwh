-- A complete example: a small retail star schema, declared in a few lines and loaded twice.
--   sqlplus user/password@//host/service @examples/retail/demo.sql   (after src/install.sql)
WHENEVER SQLERROR EXIT FAILURE
SET SERVEROUTPUT ON
SET FEEDBACK OFF
SET LINESIZE 160
SET PAGESIZE 50

-- 0. Start from scratch.
BEGIN
  dwh_meta.unregister('FACT_SALE');
  dwh_meta.unregister('DIM_CUSTOMER');
  dwh_meta.unregister('DIM_PRODUCT');
  FOR t IN (SELECT table_name FROM user_tables
             WHERE table_name IN ('FACT_SALE', 'DIM_CUSTOMER', 'DIM_PRODUCT', 'DIM_DATE',
                                  'STG_SALE', 'STG_CUSTOMER', 'STG_PRODUCT')) LOOP
    EXECUTE IMMEDIATE 'DROP TABLE ' || t.table_name || ' PURGE';
  END LOOP;
END;
/

-- 1. Staging tables, as an extraction would fill them.
CREATE TABLE stg_customer (customer_id VARCHAR2(10), name VARCHAR2(50), segment VARCHAR2(20),
                           country VARCHAR2(2), updated_at TIMESTAMP);
CREATE TABLE stg_product  (sku VARCHAR2(10), label VARCHAR2(50), category VARCHAR2(20));
CREATE TABLE stg_sale     (sale_id VARCHAR2(10), customer_id VARCHAR2(10), sku VARCHAR2(10),
                           sold_at TIMESTAMP, date_key NUMBER(8), quantity NUMBER(6), amount NUMBER(10,2));

-- 2. Declarations: this is all the project-specific code.
BEGIN
  dwh_meta.register_dimension(
    p_name => 'DIM_CUSTOMER', p_source => 'STG_CUSTOMER', p_business_key => 'CUSTOMER_ID',
    p_scd1_cols => 'NAME', p_scd2_cols => 'SEGMENT, COUNTRY', p_effective_col => 'UPDATED_AT');
  dwh_meta.register_dimension(
    p_name => 'DIM_PRODUCT', p_source => 'STG_PRODUCT', p_business_key => 'SKU',
    p_scd1_cols => 'LABEL', p_scd2_cols => 'CATEGORY');
  dwh_meta.register_fact(
    p_name => 'FACT_SALE', p_source => 'STG_SALE', p_grain => 'SALE_ID',
    p_measures => 'QUANTITY, AMOUNT', p_event_time_col => 'SOLD_AT',
    p_attributes => 'DATE_KEY');   -- copied as is: it joins DIM_DATE directly
  dwh_meta.add_lookup('FACT_SALE', 'DIM_CUSTOMER');
  dwh_meta.add_lookup('FACT_SALE', 'DIM_PRODUCT');
  dwh_quality.add_rule('STG_SALE', 'positive quantity', 'QUANTITY > 0');
  dwh_calendar.build_date_dimension(DATE '2026-01-01', DATE '2026-12-31');
END;
/

-- 3. A first extraction, and a load.
INSERT INTO stg_customer VALUES ('C1', 'Alice', 'Retail',  'CH', TIMESTAMP '2026-01-01 00:00:00');
INSERT INTO stg_customer VALUES ('C2', 'Bob',   'Private', 'FR', TIMESTAMP '2026-01-01 00:00:00');
INSERT INTO stg_product  VALUES ('P1', 'Coffee beans 1 kg', 'Coffee');
INSERT INTO stg_product  VALUES ('P2', 'Espresso cups',     'Accessories');
INSERT INTO stg_sale VALUES ('S1', 'C1', 'P1', TIMESTAMP '2026-02-10 10:00:00', 20260210, 2, 36.00);
INSERT INTO stg_sale VALUES ('S2', 'C2', 'P2', TIMESTAMP '2026-02-11 15:30:00', 20260211, 1, 12.50);
INSERT INTO stg_sale VALUES ('S3', 'C3', 'P1', TIMESTAMP '2026-02-12 09:00:00', 20260212, 1, 18.00);
INSERT INTO stg_sale VALUES ('S4', 'C1', 'P1', TIMESTAMP '2026-02-12 11:00:00', 20260212, 0, 0);
EXEC dwh_run.load_all

-- 4. A second extraction: Alice moves to the Private segment in March; C3 is now known.
DELETE FROM stg_customer;
DELETE FROM stg_sale;
INSERT INTO stg_customer VALUES ('C1', 'Alice', 'Private', 'CH', TIMESTAMP '2026-03-01 00:00:00');
INSERT INTO stg_customer VALUES ('C3', 'Carla', 'Retail',  'IT', TIMESTAMP '2026-03-01 00:00:00');
INSERT INTO stg_sale VALUES ('S5', 'C1', 'P2', TIMESTAMP '2026-03-05 16:00:00', 20260305, 3, 37.50);
EXEC dwh_run.load_all

PROMPT
PROMPT Customer versions (SCD type 2; C3 was inferred from a sale, then completed):
SELECT customer_id, name, segment, TO_CHAR(valid_from, 'YYYY-MM-DD') AS valid_from,
       TO_CHAR(valid_to, 'YYYY-MM-DD') AS valid_to, is_current, is_inferred
  FROM dim_customer ORDER BY customer_id, valid_from;

PROMPT Sales by segment at the time of the sale (S4 was quarantined: quantity 0):
SELECT c.segment, d.month_name, SUM(f.amount) AS amount, COUNT(*) AS sales
  FROM fact_sale f
  JOIN dim_customer c ON c.dim_customer_sk = f.dim_customer_sk
  JOIN dim_date d ON d.date_key = f.date_key
 GROUP BY c.segment, d.month, d.month_name ORDER BY d.month, c.segment;

PROMPT Load log:
COLUMN entity_name FORMAT A14
COLUMN status FORMAT A7
SELECT entity_name, status, rows_read AS "READ", rows_inserted AS inserted, rows_updated AS updated,
       rows_quarantined AS quarantined, rows_warned AS warned
  FROM dwh_run_log
 WHERE entity_name IN ('DIM_CUSTOMER', 'DIM_PRODUCT', 'FACT_SALE')
   AND run_id > (SELECT NVL(MAX(run_id), 0) - 6 FROM dwh_run_log)
 ORDER BY run_id;
