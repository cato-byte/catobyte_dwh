CREATE OR REPLACE PACKAGE BODY dwh_util AS

  FUNCTION split(p_list VARCHAR2) RETURN names_t IS
    l_names names_t := names_t();
    l_name  VARCHAR2(4000);
    i       PLS_INTEGER := 1;
  BEGIN
    LOOP
      l_name := TRIM(REGEXP_SUBSTR(p_list, '[^,]+', 1, i));
      EXIT WHEN l_name IS NULL;
      l_names.EXTEND;
      l_names(l_names.LAST) := UPPER(DBMS_ASSERT.SIMPLE_SQL_NAME(l_name));
      i := i + 1;
    END LOOP;
    RETURN l_names;
  END split;

  FUNCTION join_list(p_names names_t, p_prefix VARCHAR2 DEFAULT NULL) RETURN VARCHAR2 IS
    l_sql VARCHAR2(32767);
  BEGIN
    FOR i IN 1 .. p_names.COUNT LOOP
      l_sql := l_sql || CASE WHEN i > 1 THEN ', ' END
                     || CASE WHEN p_prefix IS NOT NULL THEN p_prefix || '.' END || p_names(i);
    END LOOP;
    RETURN l_sql;
  END join_list;

  FUNCTION equal_cond(p_names names_t, p_left VARCHAR2, p_right VARCHAR2) RETURN VARCHAR2 IS
    l_sql VARCHAR2(32767);
  BEGIN
    FOR i IN 1 .. p_names.COUNT LOOP
      l_sql := l_sql || CASE WHEN i > 1 THEN ' AND ' END
                     || p_left || '.' || p_names(i) || ' = ' || p_right || '.' || p_names(i);
    END LOOP;
    RETURN NVL(l_sql, '1 = 1');
  END equal_cond;

  FUNCTION diff_cond(p_names names_t, p_left VARCHAR2, p_right VARCHAR2) RETURN VARCHAR2 IS
    l_sql VARCHAR2(32767);
  BEGIN
    FOR i IN 1 .. p_names.COUNT LOOP
      l_sql := l_sql || CASE WHEN i > 1 THEN ' OR ' END
                     || 'DECODE(' || p_left || '.' || p_names(i) || ', ' || p_right || '.' || p_names(i) || ', 0, 1) = 1';
    END LOOP;
    RETURN CASE WHEN l_sql IS NULL THEN '1 = 0' ELSE '(' || l_sql || ')' END;
  END diff_cond;

  FUNCTION set_list(p_names names_t, p_left VARCHAR2, p_right VARCHAR2) RETURN VARCHAR2 IS
    l_sql VARCHAR2(32767);
  BEGIN
    FOR i IN 1 .. p_names.COUNT LOOP
      l_sql := l_sql || CASE WHEN i > 1 THEN ', ' END
                     || p_left || '.' || p_names(i) || ' = ' || p_right || '.' || p_names(i);
    END LOOP;
    RETURN l_sql;
  END set_list;

  FUNCTION union_names(p_first names_t, p_second names_t) RETURN names_t IS
    l_all names_t := p_first;
  BEGIN
    FOR i IN 1 .. p_second.COUNT LOOP
      IF p_second(i) NOT MEMBER OF l_all THEN
        l_all.EXTEND;
        l_all(l_all.LAST) := p_second(i);
      END IF;
    END LOOP;
    RETURN l_all;
  END union_names;

  FUNCTION minus_names(p_all names_t, p_remove names_t) RETURN names_t IS
    l_kept names_t := names_t();
  BEGIN
    FOR i IN 1 .. p_all.COUNT LOOP
      IF p_all(i) NOT MEMBER OF p_remove THEN
        l_kept.EXTEND;
        l_kept(l_kept.LAST) := p_all(i);
      END IF;
    END LOOP;
    RETURN l_kept;
  END minus_names;

  FUNCTION column_type(p_table VARCHAR2, p_column VARCHAR2) RETURN VARCHAR2 IS
    l_type user_tab_columns.data_type%TYPE;
    l_char_length user_tab_columns.char_length%TYPE;
    l_char_used user_tab_columns.char_used%TYPE;
    l_precision user_tab_columns.data_precision%TYPE;
    l_scale user_tab_columns.data_scale%TYPE;
  BEGIN
    SELECT data_type, char_length, char_used, data_precision, data_scale
      INTO l_type, l_char_length, l_char_used, l_precision, l_scale
      FROM user_tab_columns
     WHERE table_name = UPPER(p_table) AND column_name = UPPER(p_column);
    RETURN CASE
      WHEN l_type IN ('VARCHAR2', 'NVARCHAR2', 'CHAR', 'NCHAR') THEN
        l_type || '(' || l_char_length || CASE l_char_used WHEN 'C' THEN ' CHAR' ELSE ' BYTE' END || ')'
      WHEN l_type = 'NUMBER' AND l_precision IS NOT NULL THEN
        'NUMBER(' || l_precision || ',' || NVL(l_scale, 0) || ')'
      ELSE l_type
    END;
  EXCEPTION
    WHEN NO_DATA_FOUND THEN
      RAISE_APPLICATION_ERROR(-20001, 'Column ' || p_table || '.' || p_column || ' does not exist');
  END column_type;

  FUNCTION table_exists(p_table VARCHAR2) RETURN BOOLEAN IS
    l_count PLS_INTEGER;
  BEGIN
    SELECT COUNT(*) INTO l_count FROM user_tables WHERE table_name = UPPER(p_table);
    RETURN l_count > 0;
  END table_exists;

  FUNCTION column_exists(p_table VARCHAR2, p_column VARCHAR2) RETURN BOOLEAN IS
    l_count PLS_INTEGER;
  BEGIN
    SELECT COUNT(*) INTO l_count FROM user_tab_columns
     WHERE table_name = UPPER(p_table) AND column_name = UPPER(p_column);
    RETURN l_count > 0;
  END column_exists;

END dwh_util;
/
