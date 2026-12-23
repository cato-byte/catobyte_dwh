CREATE OR REPLACE PACKAGE test_fixture AS
  -- A small retail warehouse used by the tests: customers (a dimension) and sales (a fact).
  --   T_STG_CUSTOMER -> T_DIM_CUSTOMER  key CUSTOMER_ID, type 1: NAME, type 2: SEGMENT, COUNTRY
  --   T_STG_SALE     -> T_FACT_SALE     grain SALE_ID, measure AMOUNT, event time SALE_TS

  t1 CONSTANT TIMESTAMP := TIMESTAMP '2026-01-01 00:00:00';
  t2 CONSTANT TIMESTAMP := TIMESTAMP '2026-02-01 00:00:00';
  t3 CONSTANT TIMESTAMP := TIMESTAMP '2026-03-01 00:00:00';
  t4 CONSTANT TIMESTAMP := TIMESTAMP '2026-04-01 00:00:00';

  -- Drops and recreates every test table and declaration.
  PROCEDURE reset;
  PROCEDURE clear_staging;
  PROCEDURE add_customer(p_id VARCHAR2, p_name VARCHAR2, p_segment VARCHAR2, p_country VARCHAR2, p_updated_at TIMESTAMP);
  PROCEDURE add_sale(p_id VARCHAR2, p_customer VARCHAR2, p_at TIMESTAMP, p_amount NUMBER);

  -- The first column of the first row of a query.
  FUNCTION scalar(p_sql VARCHAR2) RETURN VARCHAR2;
  FUNCTION count_rows(p_table VARCHAR2, p_where VARCHAR2 DEFAULT '1 = 1') RETURN NUMBER;
END test_fixture;
/
