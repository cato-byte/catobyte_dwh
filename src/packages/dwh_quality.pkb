CREATE OR REPLACE PACKAGE BODY dwh_quality AS

  PROCEDURE add_rule(p_source VARCHAR2, p_name VARCHAR2, p_condition VARCHAR2,
                     p_action VARCHAR2 DEFAULT 'QUARANTINE') IS
  BEGIN
    MERGE INTO dwh_quality_rule r
    USING (SELECT UPPER(p_source) AS source_table, p_name AS rule_name FROM dual) n
       ON (r.source_table = n.source_table AND r.rule_name = n.rule_name)
     WHEN MATCHED THEN UPDATE SET condition = p_condition, action = UPPER(p_action)
     WHEN NOT MATCHED THEN INSERT (source_table, rule_name, condition, action)
          VALUES (UPPER(p_source), p_name, p_condition, UPPER(p_action));
    COMMIT;
  END add_rule;

  PROCEDURE remove_rule(p_source VARCHAR2, p_name VARCHAR2) IS
  BEGIN
    DELETE FROM dwh_quality_rule WHERE source_table = UPPER(p_source) AND rule_name = p_name;
    COMMIT;
  END remove_rule;

  FUNCTION count_where(p_source VARCHAR2, p_condition VARCHAR2) RETURN NUMBER IS
    l_count NUMBER;
  BEGIN
    EXECUTE IMMEDIATE 'SELECT COUNT(*) FROM ' || p_source || ' WHERE ' || p_condition INTO l_count;
    RETURN l_count;
  END count_where;

  -- One rule: rows that break it are quarantined, counted, or stop the load.
  PROCEDURE apply_rule(p_source VARCHAR2, p_run_id NUMBER, p_name VARCHAR2, p_condition VARCHAR2,
                       p_action VARCHAR2, p_valid IN OUT VARCHAR2) IS
    l_meets  VARCHAR2(4000) := 'CASE WHEN (' || p_condition || ') THEN 1 ELSE 0 END = 1';
    l_breaks VARCHAR2(4000) := 'CASE WHEN (' || p_condition || ') THEN 1 ELSE 0 END = 0';
    l_count  NUMBER := count_where(p_source, l_breaks);
  BEGIN
    IF l_count = 0 THEN
      RETURN;
    END IF;
    CASE p_action
      WHEN 'FAIL' THEN
        RAISE_APPLICATION_ERROR(-20010, 'Quality rule "' || p_name || '" failed on ' || l_count
                                        || ' row(s) of ' || p_source);
      WHEN 'WARN' THEN
        dwh_run.count_warned(l_count);
      ELSE
        EXECUTE IMMEDIATE
          'INSERT INTO dwh_quarantine (run_id, source_table, rule_name, row_data) '
          || 'SELECT :run_id, :source, :rule, JSON_OBJECT(* RETURNING CLOB) FROM ' || p_source
          || ' WHERE ' || l_breaks
          USING p_run_id, p_source, p_name;
        p_valid := p_valid || ' AND ' || l_meets;
    END CASE;
  END apply_rule;

  FUNCTION check_source(p_source VARCHAR2, p_run_id NUMBER, p_required dwh_util.names_t) RETURN VARCHAR2 IS
    l_source VARCHAR2(128) := UPPER(DBMS_ASSERT.SIMPLE_SQL_NAME(p_source));
    l_valid  VARCHAR2(32767) := '1 = 1';
  BEGIN
    FOR i IN 1 .. p_required.COUNT LOOP
      apply_rule(l_source, p_run_id, 'REQUIRED ' || p_required(i), p_required(i) || ' IS NOT NULL',
                 'QUARANTINE', l_valid);
    END LOOP;
    FOR r IN (SELECT rule_name, condition, action FROM dwh_quality_rule
               WHERE source_table = l_source ORDER BY rule_id) LOOP
      apply_rule(l_source, p_run_id, r.rule_name, r.condition, r.action, l_valid);
    END LOOP;
    dwh_run.count_quarantined(count_where(l_source, '1 = 1') - count_where(l_source, l_valid));
    RETURN l_valid;
  END check_source;

END dwh_quality;
/
