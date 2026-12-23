CREATE OR REPLACE PACKAGE dwh_util AS
  -- Small helpers that build pieces of SQL from lists of column names.

  TYPE names_t IS TABLE OF VARCHAR2(128);

  -- 'customer_id, name' -> ('CUSTOMER_ID', 'NAME'); every name is checked to be a plain SQL name.
  FUNCTION split(p_list VARCHAR2) RETURN names_t;

  -- ('A', 'B') with prefix 's' -> 's.A, s.B'
  FUNCTION join_list(p_names names_t, p_prefix VARCHAR2 DEFAULT NULL) RETURN VARCHAR2;

  -- l.A = r.A AND l.B = r.B
  FUNCTION equal_cond(p_names names_t, p_left VARCHAR2, p_right VARCHAR2) RETURN VARCHAR2;

  -- True when any column differs, NULLs included: DECODE(l.A, r.A, 0, 1) = 1 OR ...
  FUNCTION diff_cond(p_names names_t, p_left VARCHAR2, p_right VARCHAR2) RETURN VARCHAR2;

  -- l.A = r.A, l.B = r.B (for UPDATE SET)
  FUNCTION set_list(p_names names_t, p_left VARCHAR2, p_right VARCHAR2) RETURN VARCHAR2;

  -- All names of the first list, then those of the second not already there.
  FUNCTION union_names(p_first names_t, p_second names_t) RETURN names_t;

  -- Names of p_all that are not in p_remove.
  FUNCTION minus_names(p_all names_t, p_remove names_t) RETURN names_t;

  -- The SQL type of a column, as it would be written in CREATE TABLE: VARCHAR2(50 CHAR), NUMBER(10,2)...
  FUNCTION column_type(p_table VARCHAR2, p_column VARCHAR2) RETURN VARCHAR2;

  FUNCTION table_exists(p_table VARCHAR2) RETURN BOOLEAN;

  FUNCTION column_exists(p_table VARCHAR2, p_column VARCHAR2) RETURN BOOLEAN;
END dwh_util;
/
