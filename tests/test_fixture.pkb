CREATE OR REPLACE PACKAGE BODY test_fixture AS

  PROCEDURE drop_table(p_table VARCHAR2) IS
  BEGIN
    IF dwh_util.table_exists(p_table) THEN
      EXECUTE IMMEDIATE 'DROP TABLE ' || p_table || ' PURGE';
    END IF;
  END drop_table;

  PROCEDURE reset IS
  BEGIN
    dwh_meta.unregister('T_FACT_SALE');
    dwh_meta.unregister('T_DIM_CUSTOMER');
    DELETE FROM dwh_quality_rule WHERE source_table IN ('T_STG_CUSTOMER', 'T_STG_SALE');
    COMMIT;
    FOR t IN (SELECT column_value AS name FROM TABLE(sys.odcivarchar2list(
                'T_FACT_SALE', 'T_DIM_CUSTOMER', 'T_STG_SALE', 'T_STG_CUSTOMER', 'T_DIM_DATE'))) LOOP
      drop_table(t.name);
    END LOOP;

    EXECUTE IMMEDIATE 'CREATE TABLE t_stg_customer (customer_id VARCHAR2(10), name VARCHAR2(50),'
                      || ' segment VARCHAR2(20), country VARCHAR2(2), updated_at TIMESTAMP)';
    EXECUTE IMMEDIATE 'CREATE TABLE t_stg_sale (sale_id VARCHAR2(10), customer_id VARCHAR2(10),'
                      || ' sale_ts TIMESTAMP, amount NUMBER(10,2))';

    dwh_meta.register_dimension(
      p_name          => 'T_DIM_CUSTOMER',
      p_source        => 'T_STG_CUSTOMER',
      p_business_key  => 'CUSTOMER_ID',
      p_scd1_cols     => 'NAME',
      p_scd2_cols     => 'SEGMENT, COUNTRY',
      p_effective_col => 'UPDATED_AT');
    dwh_meta.register_fact(
      p_name           => 'T_FACT_SALE',
      p_source         => 'T_STG_SALE',
      p_grain          => 'SALE_ID',
      p_measures       => 'AMOUNT',
      p_event_time_col => 'SALE_TS');
    dwh_meta.add_lookup('T_FACT_SALE', 'T_DIM_CUSTOMER');
  END reset;

  PROCEDURE clear_staging IS
  BEGIN
    EXECUTE IMMEDIATE 'DELETE FROM t_stg_customer';
    EXECUTE IMMEDIATE 'DELETE FROM t_stg_sale';
  END clear_staging;

  PROCEDURE add_customer(p_id VARCHAR2, p_name VARCHAR2, p_segment VARCHAR2, p_country VARCHAR2, p_updated_at TIMESTAMP) IS
  BEGIN
    EXECUTE IMMEDIATE 'INSERT INTO t_stg_customer VALUES (:1, :2, :3, :4, :5)'
      USING p_id, p_name, p_segment, p_country, p_updated_at;
  END add_customer;

  PROCEDURE add_sale(p_id VARCHAR2, p_customer VARCHAR2, p_at TIMESTAMP, p_amount NUMBER) IS
  BEGIN
    EXECUTE IMMEDIATE 'INSERT INTO t_stg_sale VALUES (:1, :2, :3, :4)' USING p_id, p_customer, p_at, p_amount;
  END add_sale;

  FUNCTION scalar(p_sql VARCHAR2) RETURN VARCHAR2 IS
    l_value VARCHAR2(4000);
  BEGIN
    EXECUTE IMMEDIATE p_sql INTO l_value;
    RETURN l_value;
  END scalar;

  FUNCTION count_rows(p_table VARCHAR2, p_where VARCHAR2 DEFAULT '1 = 1') RETURN NUMBER IS
  BEGIN
    RETURN TO_NUMBER(scalar('SELECT COUNT(*) FROM ' || p_table || ' WHERE ' || p_where));
  END count_rows;

END test_fixture;
/
