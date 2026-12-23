CREATE OR REPLACE PACKAGE BODY dwh_scd AS

  PROCEDURE run(p_sql VARCHAR2, p_run_id NUMBER, p_rows OUT NUMBER) IS
  BEGIN
    EXECUTE IMMEDIATE p_sql USING p_run_id;
    p_rows := SQL%ROWCOUNT;
  END run;

  PROCEDURE load_dimension(p_entity VARCHAR2, p_run_id NUMBER) IS
    e       dwh_entity%ROWTYPE := dwh_meta.entity(p_entity);
    l_dim   VARCHAR2(128) := e.entity_name;
    l_key   dwh_util.names_t := dwh_util.split(e.business_key);
    l_scd1  dwh_util.names_t := dwh_util.split(e.scd1_cols);
    l_scd2  dwh_util.names_t := dwh_util.split(e.scd2_cols);
    l_attrs dwh_util.names_t := dwh_util.union_names(l_scd1, l_scd2);
    l_valid VARCHAR2(32767);
    l_src   VARCHAR2(32767);
    l_rows  NUMBER;
    l_effective VARCHAR2(400);
    l_key_match VARCHAR2(4000) := dwh_util.equal_cond(l_key, 'd', 's');
  BEGIN
    l_valid := dwh_quality.check_source(e.source_table, p_run_id, l_key);
    l_effective := CASE WHEN e.effective_col IS NULL THEN 'dwh_run.current_time()'
                        ELSE 'CAST(x.' || e.effective_col || ' AS TIMESTAMP)' END;

    -- The source as one row per key (the latest change if a key appears more than once).
    l_src := '(SELECT * FROM (SELECT x.*, ' || l_effective || ' AS dwh_effective, ROW_NUMBER() OVER ('
             || 'PARTITION BY ' || dwh_util.join_list(l_key, 'x') || ' ORDER BY ' || l_effective || ' DESC) AS dwh_rn'
             || ' FROM ' || e.source_table || ' x WHERE ' || l_valid || ') WHERE dwh_rn = 1)';

    EXECUTE IMMEDIATE 'SELECT COUNT(*) FROM ' || l_src INTO l_rows;
    dwh_run.count_read(l_rows);

    -- 1. Inferred members: complete them in place, no new version.
    IF l_attrs.COUNT > 0 THEN
      run('UPDATE ' || l_dim || ' d SET (' || dwh_util.join_list(l_attrs) || ') = ('
          || 'SELECT ' || dwh_util.join_list(l_attrs, 's') || ' FROM ' || l_src || ' s WHERE ' || l_key_match || '),'
          || ' d.is_inferred = ''N'', d.run_id = :run_id'
          || ' WHERE d.is_inferred = ''Y'' AND EXISTS (SELECT 1 FROM ' || l_src || ' s WHERE ' || l_key_match || ')',
          p_run_id, l_rows);
      dwh_run.count_updated(l_rows);
    END IF;

    -- 2. Type 1: overwrite in every version.
    IF l_scd1.COUNT > 0 THEN
      run('MERGE INTO ' || l_dim || ' d USING ' || l_src || ' s ON (' || l_key_match || ')'
          || ' WHEN MATCHED THEN UPDATE SET ' || dwh_util.set_list(l_scd1, 'd', 's') || ', d.run_id = :run_id'
          || ' WHERE ' || dwh_util.diff_cond(l_scd1, 'd', 's'),
          p_run_id, l_rows);
      dwh_run.count_updated(l_rows);
    END IF;

    -- 3. Type 2: close the current version when a tracked column changed.
    IF l_scd2.COUNT > 0 THEN
      EXECUTE IMMEDIATE
        'SELECT COUNT(*) FROM ' || l_src || ' s JOIN ' || l_dim || ' d ON ' || l_key_match
        || ' AND d.is_current = ''Y'' AND d.is_inferred = ''N'''
        || ' WHERE ' || dwh_util.diff_cond(l_scd2, 'd', 's') || ' AND s.dwh_effective <= d.valid_from'
        INTO l_rows;
      dwh_run.count_warned(l_rows);

      run('UPDATE ' || l_dim || ' d SET d.valid_to = ('
          || 'SELECT s.dwh_effective FROM ' || l_src || ' s WHERE ' || l_key_match || '),'
          || ' d.is_current = ''N'', d.run_id = :run_id'
          || ' WHERE d.is_current = ''Y'' AND d.is_inferred = ''N'' AND EXISTS (SELECT 1 FROM ' || l_src || ' s'
          || ' WHERE ' || l_key_match || ' AND ' || dwh_util.diff_cond(l_scd2, 'd', 's')
          || ' AND s.dwh_effective > d.valid_from)',
          p_run_id, l_rows);
      dwh_run.count_updated(l_rows);
    END IF;

    -- 4. Open a version for every key without a current one: new keys and keys just closed.
    run('INSERT INTO ' || l_dim || ' (' || dwh_util.join_list(dwh_util.union_names(l_key, l_attrs))
        || ', valid_from, valid_to, is_current, is_inferred, run_id)'
        || ' SELECT ' || dwh_util.join_list(dwh_util.union_names(l_key, l_attrs), 's') || ','
        || ' CASE WHEN EXISTS (SELECT 1 FROM ' || l_dim || ' h WHERE ' || dwh_util.equal_cond(l_key, 'h', 's') || ')'
        || ' THEN s.dwh_effective ELSE dwh_meta.start_of_time() END,'
        || ' dwh_meta.end_of_time(), ''Y'', ''N'', :run_id'
        || ' FROM ' || l_src || ' s WHERE NOT EXISTS (SELECT 1 FROM ' || l_dim || ' d'
        || ' WHERE ' || l_key_match || ' AND d.is_current = ''Y'')',
        p_run_id, l_rows);
    dwh_run.count_inserted(l_rows);

    dwh_recon.compare(p_run_id, 'every source key has a current version',
      'SELECT COUNT(*) FROM ' || l_src,
      'SELECT COUNT(*) FROM ' || l_src || ' s WHERE EXISTS (SELECT 1 FROM ' || l_dim || ' d'
      || ' WHERE ' || l_key_match || ' AND d.is_current = ''Y'')');
  END load_dimension;

END dwh_scd;
/
