CREATE OR REPLACE PACKAGE BODY dwh_meta AS

  FUNCTION start_of_time RETURN TIMESTAMP DETERMINISTIC IS
  BEGIN
    RETURN TIMESTAMP '1900-01-01 00:00:00';
  END start_of_time;

  FUNCTION end_of_time RETURN TIMESTAMP DETERMINISTIC IS
  BEGIN
    RETURN TIMESTAMP '9999-12-31 00:00:00';
  END end_of_time;

  FUNCTION sk_column(p_dimension VARCHAR2) RETURN VARCHAR2 IS
  BEGIN
    RETURN UPPER(p_dimension) || '_SK';
  END sk_column;

  FUNCTION name_of(p_name VARCHAR2) RETURN VARCHAR2 IS
  BEGIN
    RETURN UPPER(DBMS_ASSERT.SIMPLE_SQL_NAME(TRIM(p_name)));
  END name_of;

  -- "COL TYPE, COL TYPE" for the columns of a source table, to create a warehouse table like it.
  FUNCTION column_definitions(p_source VARCHAR2, p_cols dwh_util.names_t, p_not_null BOOLEAN) RETURN VARCHAR2 IS
    l_sql VARCHAR2(32767);
  BEGIN
    FOR i IN 1 .. p_cols.COUNT LOOP
      l_sql := l_sql || p_cols(i) || ' ' || dwh_util.column_type(p_source, p_cols(i))
                     || CASE WHEN p_not_null THEN ' NOT NULL' END || ',' || CHR(10) || '  ';
    END LOOP;
    RETURN l_sql;
  END column_definitions;

  PROCEDURE create_dimension_table(p_name VARCHAR2, p_source VARCHAR2, p_key dwh_util.names_t,
                                   p_attributes dwh_util.names_t) IS
  BEGIN
    IF dwh_util.table_exists(p_name) THEN
      RETURN;
    END IF;
    EXECUTE IMMEDIATE
      'CREATE TABLE ' || p_name || ' (' || CHR(10) || '  '
      || sk_column(p_name) || ' NUMBER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,' || CHR(10) || '  '
      || column_definitions(p_source, p_key, TRUE)
      || column_definitions(p_source, p_attributes, FALSE)
      || 'VALID_FROM TIMESTAMP NOT NULL,' || CHR(10)
      || '  VALID_TO TIMESTAMP NOT NULL,' || CHR(10)
      || '  IS_CURRENT CHAR(1) NOT NULL,' || CHR(10)
      || '  IS_INFERRED CHAR(1) NOT NULL,' || CHR(10)
      || '  RUN_ID NUMBER)';
    EXECUTE IMMEDIATE 'CREATE INDEX ' || p_name || '_BK_IX ON ' || p_name
      || ' (' || dwh_util.join_list(p_key) || ', VALID_FROM)';
  END create_dimension_table;

  PROCEDURE create_fact_table(p_name VARCHAR2, p_source VARCHAR2, p_grain dwh_util.names_t,
                              p_other dwh_util.names_t) IS
  BEGIN
    IF dwh_util.table_exists(p_name) THEN
      RETURN;
    END IF;
    EXECUTE IMMEDIATE
      'CREATE TABLE ' || p_name || ' (' || CHR(10) || '  '
      || column_definitions(p_source, p_grain, TRUE)
      || column_definitions(p_source, p_other, FALSE)
      || 'RUN_ID NUMBER,' || CHR(10)
      || '  CONSTRAINT ' || SUBSTR(p_name, 1, 125) || '_PK PRIMARY KEY (' || dwh_util.join_list(p_grain) || '))';
  END create_fact_table;

  PROCEDURE register_dimension(
    p_name           VARCHAR2,
    p_source         VARCHAR2,
    p_business_key   VARCHAR2,
    p_scd1_cols      VARCHAR2 DEFAULT NULL,
    p_scd2_cols      VARCHAR2 DEFAULT NULL,
    p_effective_col  VARCHAR2 DEFAULT NULL,
    p_allow_inferred BOOLEAN  DEFAULT TRUE,
    p_load_order     NUMBER   DEFAULT 10)
  IS
    l_name   VARCHAR2(128) := name_of(p_name);
    l_source VARCHAR2(128) := name_of(p_source);
    l_key    dwh_util.names_t := dwh_util.split(p_business_key);
    l_scd1   dwh_util.names_t := dwh_util.split(p_scd1_cols);
    l_scd2   dwh_util.names_t := dwh_util.split(p_scd2_cols);
    l_key_list  VARCHAR2(4000);
    l_scd1_list VARCHAR2(4000);
    l_scd2_list VARCHAR2(4000);
    l_effective VARCHAR2(128);
    l_inferred  CHAR(1);
  BEGIN
    IF l_key.COUNT = 0 THEN
      RAISE_APPLICATION_ERROR(-20002, 'A dimension needs a business key');
    END IF;
    -- Plain values first: SQL cannot call this package's private functions or take its collections.
    l_key_list  := dwh_util.join_list(l_key);
    l_scd1_list := dwh_util.join_list(l_scd1);
    l_scd2_list := dwh_util.join_list(l_scd2);
    l_effective := CASE WHEN p_effective_col IS NOT NULL THEN name_of(p_effective_col) END;
    l_inferred  := CASE WHEN p_allow_inferred THEN 'Y' ELSE 'N' END;
    MERGE INTO dwh_entity e
    USING (SELECT l_name AS entity_name FROM dual) n
       ON (e.entity_name = n.entity_name)
     WHEN MATCHED THEN UPDATE SET
          entity_type = 'DIMENSION', source_table = l_source, business_key = l_key_list,
          scd1_cols = l_scd1_list, scd2_cols = l_scd2_list, effective_col = l_effective,
          allow_inferred = l_inferred, load_order = p_load_order,
          grain_cols = NULL, measure_cols = NULL, attribute_cols = NULL, event_time_col = NULL
     WHEN NOT MATCHED THEN INSERT
          (entity_name, entity_type, source_table, business_key, scd1_cols, scd2_cols, effective_col,
           allow_inferred, load_order)
          VALUES (l_name, 'DIMENSION', l_source, l_key_list, l_scd1_list, l_scd2_list, l_effective,
                  l_inferred, p_load_order);
    COMMIT;
    create_dimension_table(l_name, l_source, l_key, dwh_util.union_names(l_scd1, l_scd2));
  END register_dimension;

  PROCEDURE register_fact(
    p_name           VARCHAR2,
    p_source         VARCHAR2,
    p_grain          VARCHAR2,
    p_measures       VARCHAR2,
    p_event_time_col VARCHAR2 DEFAULT NULL,
    p_attributes     VARCHAR2 DEFAULT NULL,
    p_load_order     NUMBER   DEFAULT 100)
  IS
    l_name     VARCHAR2(128) := name_of(p_name);
    l_source   VARCHAR2(128) := name_of(p_source);
    l_grain    dwh_util.names_t := dwh_util.split(p_grain);
    l_measures dwh_util.names_t := dwh_util.split(p_measures);
    l_attrs    dwh_util.names_t := dwh_util.split(p_attributes);
    l_other    dwh_util.names_t;
    l_grain_list   VARCHAR2(4000);
    l_measure_list VARCHAR2(4000);
    l_attr_list    VARCHAR2(4000);
    l_event_time   VARCHAR2(128);
  BEGIN
    IF l_grain.COUNT = 0 THEN
      RAISE_APPLICATION_ERROR(-20003, 'A fact needs a grain');
    END IF;
    l_other := dwh_util.minus_names(
                 dwh_util.union_names(dwh_util.union_names(dwh_util.split(p_event_time_col), l_measures), l_attrs),
                 l_grain);
    l_grain_list   := dwh_util.join_list(l_grain);
    l_measure_list := dwh_util.join_list(l_measures);
    l_attr_list    := dwh_util.join_list(l_attrs);
    l_event_time   := CASE WHEN p_event_time_col IS NOT NULL THEN name_of(p_event_time_col) END;
    MERGE INTO dwh_entity e
    USING (SELECT l_name AS entity_name FROM dual) n
       ON (e.entity_name = n.entity_name)
     WHEN MATCHED THEN UPDATE SET
          entity_type = 'FACT', source_table = l_source, grain_cols = l_grain_list,
          measure_cols = l_measure_list, attribute_cols = l_attr_list, event_time_col = l_event_time,
          load_order = p_load_order,
          business_key = NULL, scd1_cols = NULL, scd2_cols = NULL, effective_col = NULL
     WHEN NOT MATCHED THEN INSERT
          (entity_name, entity_type, source_table, grain_cols, measure_cols, attribute_cols, event_time_col,
           load_order)
          VALUES (l_name, 'FACT', l_source, l_grain_list, l_measure_list, l_attr_list, l_event_time, p_load_order);
    COMMIT;
    create_fact_table(l_name, l_source, l_grain, l_other);
  END register_fact;

  PROCEDURE add_lookup(
    p_fact        VARCHAR2,
    p_dimension   VARCHAR2,
    p_source_cols VARCHAR2 DEFAULT NULL,
    p_sk_col      VARCHAR2 DEFAULT NULL)
  IS
    l_fact      dwh_entity%ROWTYPE := entity(p_fact);
    l_dimension dwh_entity%ROWTYPE := entity(p_dimension);
    l_cols      dwh_util.names_t := dwh_util.split(NVL(p_source_cols, l_dimension.business_key));
    l_sk_col    VARCHAR2(128) := name_of(NVL(p_sk_col, sk_column(l_dimension.entity_name)));
    l_cols_list VARCHAR2(4000);
  BEGIN
    IF l_fact.entity_type <> 'FACT' OR l_dimension.entity_type <> 'DIMENSION' THEN
      RAISE_APPLICATION_ERROR(-20004, 'add_lookup links a fact to a dimension');
    END IF;
    IF l_cols.COUNT <> dwh_util.split(l_dimension.business_key).COUNT THEN
      RAISE_APPLICATION_ERROR(-20005, 'The source columns must match the business key of ' || l_dimension.entity_name);
    END IF;
    l_cols_list := dwh_util.join_list(l_cols);
    MERGE INTO dwh_fact_lookup l
    USING (SELECT l_fact.entity_name AS fact_name, l_dimension.entity_name AS dimension_name FROM dual) n
       ON (l.fact_name = n.fact_name AND l.dimension_name = n.dimension_name)
     WHEN MATCHED THEN UPDATE SET source_cols = l_cols_list, sk_col = l_sk_col
     WHEN NOT MATCHED THEN INSERT (fact_name, dimension_name, source_cols, sk_col)
          VALUES (l_fact.entity_name, l_dimension.entity_name, l_cols_list, l_sk_col);
    COMMIT;
    IF NOT dwh_util.column_exists(l_fact.entity_name, l_sk_col) THEN
      EXECUTE IMMEDIATE 'ALTER TABLE ' || l_fact.entity_name || ' ADD (' || l_sk_col || ' NUMBER)';
    END IF;
  END add_lookup;

  PROCEDURE unregister(p_name VARCHAR2) IS
    l_name VARCHAR2(128) := name_of(p_name);
  BEGIN
    DELETE FROM dwh_fact_lookup WHERE fact_name = l_name OR dimension_name = l_name;
    DELETE FROM dwh_entity WHERE entity_name = l_name;
    COMMIT;
  END unregister;

  FUNCTION entity(p_name VARCHAR2) RETURN dwh_entity%ROWTYPE IS
    l_entity dwh_entity%ROWTYPE;
  BEGIN
    SELECT * INTO l_entity FROM dwh_entity WHERE entity_name = UPPER(TRIM(p_name));
    RETURN l_entity;
  EXCEPTION
    WHEN NO_DATA_FOUND THEN
      RAISE_APPLICATION_ERROR(-20006, p_name || ' is not registered');
  END entity;

END dwh_meta;
/
