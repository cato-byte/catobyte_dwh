CREATE OR REPLACE PACKAGE BODY dwh_calendar AS

  PROCEDURE build_date_dimension(p_from DATE, p_to DATE, p_table VARCHAR2 DEFAULT 'DIM_DATE') IS
    l_table VARCHAR2(128) := UPPER(DBMS_ASSERT.SIMPLE_SQL_NAME(p_table));
  BEGIN
    IF NOT dwh_util.table_exists(l_table) THEN
      EXECUTE IMMEDIATE 'CREATE TABLE ' || l_table || ' ('
        || ' date_key NUMBER(8) PRIMARY KEY, calendar_date DATE NOT NULL UNIQUE,'
        || ' year NUMBER(4) NOT NULL, quarter NUMBER(1) NOT NULL, month NUMBER(2) NOT NULL,'
        || ' month_name VARCHAR2(10) NOT NULL, iso_week NUMBER(2) NOT NULL,'
        || ' day_of_week NUMBER(1) NOT NULL, day_name VARCHAR2(10) NOT NULL, is_weekend CHAR(1) NOT NULL)';
    END IF;
    EXECUTE IMMEDIATE
      'MERGE INTO ' || l_table || ' t USING ('
      || ' SELECT d, TO_NUMBER(TO_CHAR(d, ''YYYYMMDD'')) AS date_key, d - TRUNC(d, ''IW'') + 1 AS dow FROM ('
      || '   SELECT TRUNC(:from_date) + LEVEL - 1 AS d FROM dual'
      || '   CONNECT BY LEVEL <= TRUNC(:to_date) - TRUNC(:from_date2) + 1)) s'
      || ' ON (t.date_key = s.date_key)'
      || ' WHEN NOT MATCHED THEN INSERT (date_key, calendar_date, year, quarter, month, month_name,'
      || '   iso_week, day_of_week, day_name, is_weekend)'
      || ' VALUES (s.date_key, s.d, EXTRACT(YEAR FROM s.d), TO_NUMBER(TO_CHAR(s.d, ''Q'')), EXTRACT(MONTH FROM s.d),'
      || '   TO_CHAR(s.d, ''FMMonth'', ''NLS_DATE_LANGUAGE=ENGLISH''), TO_NUMBER(TO_CHAR(s.d, ''IW'')), s.dow,'
      || '   TO_CHAR(s.d, ''FMDay'', ''NLS_DATE_LANGUAGE=ENGLISH''), CASE WHEN s.dow >= 6 THEN ''Y'' ELSE ''N'' END)'
      USING p_from, p_to, p_from;
    COMMIT;
  END build_date_dimension;

END dwh_calendar;
/
