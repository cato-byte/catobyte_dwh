CREATE OR REPLACE PACKAGE BODY dwh_fact AS

  -- How a source row finds its row in dimension d: d.KEY = <source>.COL ...
  FUNCTION key_match(p_dim_key dwh_util.names_t, p_source_cols dwh_util.names_t,
                     p_source VARCHAR2 DEFAULT 's') RETURN VARCHAR2 IS
    l_sql VARCHAR2(4000);
  BEGIN
    FOR i IN 1 .. p_dim_key.COUNT LOOP
      l_sql := l_sql || CASE WHEN i > 1 THEN ' AND ' END
                     || 'd.' || p_dim_key(i) || ' = ' || p_source || '.' || p_source_cols(i);
    END LOOP;
    RETURN l_sql;
  END key_match;

  -- Creates placeholder members for keys the dimension does not know yet.
  PROCEDURE add_inferred_members(p_dim dwh_entity%ROWTYPE, p_source_cols dwh_util.names_t,
                                 p_src VARCHAR2, p_run_id NUMBER) IS
    l_key dwh_util.names_t := dwh_util.split(p_dim.business_key);
    l_not_null VARCHAR2(4000);
  BEGIN
    FOR i IN 1 .. p_source_cols.COUNT LOOP
      l_not_null := l_not_null || ' AND s.' || p_source_cols(i) || ' IS NOT NULL';
    END LOOP;
    EXECUTE IMMEDIATE
      'INSERT INTO ' || p_dim.entity_name || ' (' || dwh_util.join_list(l_key)
      || ', valid_from, valid_to, is_current, is_inferred, run_id)'
      || ' SELECT DISTINCT ' || dwh_util.join_list(p_source_cols, 's')
      || ', dwh_meta.start_of_time(), dwh_meta.end_of_time(), ''Y'', ''Y'', :run_id'
      || ' FROM ' || p_src || ' s WHERE 1 = 1' || l_not_null
      || ' AND NOT EXISTS (SELECT 1 FROM ' || p_dim.entity_name || ' d WHERE ' || key_match(l_key, p_source_cols) || ')'
      USING p_run_id;
  END add_inferred_members;

  PROCEDURE load_fact(p_entity VARCHAR2, p_run_id NUMBER) IS
    e          dwh_entity%ROWTYPE := dwh_meta.entity(p_entity);
    l_fact     VARCHAR2(128) := e.entity_name;
    l_grain    dwh_util.names_t := dwh_util.split(e.grain_cols);
    l_measures dwh_util.names_t := dwh_util.split(e.measure_cols);
    l_columns  dwh_util.names_t := dwh_util.union_names(dwh_util.union_names(
                 dwh_util.union_names(l_grain, dwh_util.split(e.event_time_col)), l_measures),
                 dwh_util.split(e.attribute_cols));
    l_other    dwh_util.names_t;
    l_sks      dwh_util.names_t := dwh_util.names_t();
    l_sk_exprs VARCHAR2(32767);
    l_valid    VARCHAR2(32767);
    l_src      VARCHAR2(32767);
    l_rows     NUMBER;
    l_before   NUMBER;
    l_after    NUMBER;
    l_when     VARCHAR2(400);
    l_merge    VARCHAR2(32767);
  BEGIN
    l_valid := dwh_quality.check_source(e.source_table, p_run_id, l_grain);

    -- Dimensions that forbid inferred members: facts with an unknown key are quarantined.
    -- The source is always aliased x, so the condition also works in the queries below.
    FOR l IN (SELECT k.source_cols, d.entity_name, d.business_key
                FROM dwh_fact_lookup k JOIN dwh_entity d ON d.entity_name = k.dimension_name
               WHERE k.fact_name = l_fact AND d.allow_inferred = 'N') LOOP
      DECLARE
        l_known VARCHAR2(4000) := 'EXISTS (SELECT 1 FROM ' || l.entity_name || ' d WHERE '
          || key_match(dwh_util.split(l.business_key), dwh_util.split(l.source_cols), 'x') || ')';
      BEGIN
        EXECUTE IMMEDIATE
          'INSERT INTO dwh_quarantine (run_id, source_table, rule_name, row_data)'
          || ' SELECT :run_id, :source, :rule, JSON_OBJECT(* RETURNING CLOB) FROM ' || e.source_table
          || ' x WHERE ' || l_valid || ' AND NOT ' || l_known
          USING p_run_id, e.source_table, 'UNKNOWN ' || l.entity_name;
        dwh_run.count_quarantined(SQL%ROWCOUNT);
        l_valid := l_valid || ' AND ' || l_known;
      END;
    END LOOP;

    -- The source as one row per grain.
    l_src := '(SELECT * FROM (SELECT x.*, ROW_NUMBER() OVER (PARTITION BY ' || dwh_util.join_list(l_grain, 'x')
             || ' ORDER BY ' || NVL(e.event_time_col, 'ROWID') || ' DESC) AS dwh_rn FROM ' || e.source_table
             || ' x WHERE ' || l_valid || ') WHERE dwh_rn = 1)';
    EXECUTE IMMEDIATE 'SELECT COUNT(*) FROM ' || l_src INTO l_rows;
    dwh_run.count_read(l_rows);

    -- One surrogate key per dimension: the version valid when the fact happened.
    l_when := CASE WHEN e.event_time_col IS NULL THEN 'd.is_current = ''Y'''
                   ELSE 'CAST(s.' || e.event_time_col || ' AS TIMESTAMP) >= d.valid_from'
                        || ' AND CAST(s.' || e.event_time_col || ' AS TIMESTAMP) < d.valid_to' END;
    FOR l IN (SELECT k.source_cols, k.sk_col, d.*
                FROM dwh_fact_lookup k JOIN dwh_entity d ON d.entity_name = k.dimension_name
               WHERE k.fact_name = l_fact ORDER BY k.dimension_name) LOOP
      IF l.allow_inferred = 'Y' THEN
        add_inferred_members(dwh_meta.entity(l.entity_name), dwh_util.split(l.source_cols), l_src, p_run_id);
      END IF;
      l_sks.EXTEND;
      l_sks(l_sks.LAST) := l.sk_col;
      l_sk_exprs := l_sk_exprs || ', (SELECT d.' || dwh_meta.sk_column(l.entity_name) || ' FROM ' || l.entity_name
                    || ' d WHERE ' || key_match(dwh_util.split(l.business_key), dwh_util.split(l.source_cols))
                    || ' AND ' || l_when || ') AS ' || l.sk_col;
    END LOOP;

    -- Merge on the grain: insert new facts, correct changed ones.
    l_other := dwh_util.union_names(dwh_util.minus_names(l_columns, l_grain), l_sks);
    EXECUTE IMMEDIATE 'SELECT COUNT(*) FROM ' || l_fact INTO l_before;
    l_merge := 'MERGE INTO ' || l_fact || ' f USING (SELECT ' || dwh_util.join_list(l_columns, 's') || l_sk_exprs
      || ' FROM ' || l_src || ' s) x ON (' || dwh_util.equal_cond(l_grain, 'f', 'x') || ')'
      || CASE WHEN l_other.COUNT > 0 THEN
           ' WHEN MATCHED THEN UPDATE SET ' || dwh_util.set_list(l_other, 'f', 'x') || ', f.run_id = :run_id'
           || ' WHERE ' || dwh_util.diff_cond(l_other, 'f', 'x') END
      || ' WHEN NOT MATCHED THEN INSERT (' || dwh_util.join_list(dwh_util.union_names(l_columns, l_sks)) || ', run_id)'
      || ' VALUES (' || dwh_util.join_list(dwh_util.union_names(l_columns, l_sks), 'x') || ', :run_id)';
    IF l_other.COUNT > 0 THEN
      EXECUTE IMMEDIATE l_merge USING p_run_id, p_run_id;
    ELSE
      EXECUTE IMMEDIATE l_merge USING p_run_id;
    END IF;
    l_rows := SQL%ROWCOUNT;
    EXECUTE IMMEDIATE 'SELECT COUNT(*) FROM ' || l_fact INTO l_after;
    dwh_run.count_inserted(l_after - l_before);
    dwh_run.count_updated(l_rows - (l_after - l_before));

    -- Reconciliation: nothing lost, every measure adds up.
    dwh_recon.compare(p_run_id, 'every source fact is loaded',
      'SELECT COUNT(*) FROM ' || l_src,
      'SELECT COUNT(*) FROM ' || l_src || ' s WHERE EXISTS (SELECT 1 FROM ' || l_fact || ' f WHERE '
      || dwh_util.equal_cond(l_grain, 'f', 's') || ')');
    FOR i IN 1 .. l_measures.COUNT LOOP
      dwh_recon.compare(p_run_id, 'sum of ' || l_measures(i),
        'SELECT SUM(s.' || l_measures(i) || ') FROM ' || l_src || ' s',
        'SELECT SUM(f.' || l_measures(i) || ') FROM ' || l_fact || ' f WHERE EXISTS (SELECT 1 FROM ' || l_src
        || ' s WHERE ' || dwh_util.equal_cond(l_grain, 'f', 's') || ')');
    END LOOP;
  END load_fact;

END dwh_fact;
/
