CREATE OR REPLACE PACKAGE BODY dwh_run AS

  g_time        TIMESTAMP;
  g_read        NUMBER;
  g_inserted    NUMBER;
  g_updated     NUMBER;
  g_quarantined NUMBER;
  g_warned      NUMBER;

  FUNCTION current_time RETURN TIMESTAMP IS
  BEGIN
    RETURN NVL(g_time, SYSTIMESTAMP);
  END current_time;

  PROCEDURE count_read(p_rows NUMBER) IS BEGIN g_read := g_read + p_rows; END;
  PROCEDURE count_inserted(p_rows NUMBER) IS BEGIN g_inserted := g_inserted + p_rows; END;
  PROCEDURE count_updated(p_rows NUMBER) IS BEGIN g_updated := g_updated + p_rows; END;
  PROCEDURE count_quarantined(p_rows NUMBER) IS BEGIN g_quarantined := g_quarantined + p_rows; END;
  PROCEDURE count_warned(p_rows NUMBER) IS BEGIN g_warned := g_warned + p_rows; END;

  -- The log is written in its own transaction, so it survives the rollback of a failed load.
  FUNCTION start_run(p_entity VARCHAR2) RETURN NUMBER IS
    PRAGMA AUTONOMOUS_TRANSACTION;
    l_run_id NUMBER;
  BEGIN
    g_time := SYSTIMESTAMP;
    g_read := 0; g_inserted := 0; g_updated := 0; g_quarantined := 0; g_warned := 0;
    INSERT INTO dwh_run_log (entity_name, status, started_at)
    VALUES (p_entity, 'RUNNING', g_time)
    RETURNING run_id INTO l_run_id;
    COMMIT;
    RETURN l_run_id;
  END start_run;

  PROCEDURE finish_run(p_run_id NUMBER, p_status VARCHAR2, p_message VARCHAR2 DEFAULT NULL) IS
    PRAGMA AUTONOMOUS_TRANSACTION;
  BEGIN
    UPDATE dwh_run_log
       SET status = p_status, ended_at = SYSTIMESTAMP, message = SUBSTR(p_message, 1, 4000),
           rows_read = g_read, rows_inserted = g_inserted, rows_updated = g_updated,
           rows_quarantined = g_quarantined, rows_warned = g_warned
     WHERE run_id = p_run_id;
    COMMIT;
    g_time := NULL;
  END finish_run;

  PROCEDURE load(p_entity VARCHAR2, p_commit BOOLEAN DEFAULT TRUE) IS
    l_entity dwh_entity%ROWTYPE := dwh_meta.entity(p_entity);
    l_run_id NUMBER := start_run(l_entity.entity_name);
  BEGIN
    SAVEPOINT before_load;
    IF l_entity.entity_type = 'DIMENSION' THEN
      dwh_scd.load_dimension(l_entity.entity_name, l_run_id);
    ELSE
      dwh_fact.load_fact(l_entity.entity_name, l_run_id);
    END IF;
    IF p_commit THEN
      COMMIT;
    END IF;
    finish_run(l_run_id, 'OK');
  EXCEPTION
    WHEN OTHERS THEN
      ROLLBACK TO before_load;
      finish_run(l_run_id, 'FAILED', SQLERRM || CHR(10) || DBMS_UTILITY.FORMAT_ERROR_BACKTRACE);
      RAISE;
  END load;

  PROCEDURE load_all IS
  BEGIN
    FOR e IN (SELECT entity_name FROM dwh_entity
               ORDER BY CASE entity_type WHEN 'DIMENSION' THEN 1 ELSE 2 END, load_order, entity_name) LOOP
      load(e.entity_name);
    END LOOP;
  END load_all;

  FUNCTION last_run(p_entity VARCHAR2) RETURN dwh_run_log%ROWTYPE IS
    l_run dwh_run_log%ROWTYPE;
  BEGIN
    SELECT * INTO l_run FROM dwh_run_log
     WHERE entity_name = UPPER(p_entity)
     ORDER BY run_id DESC FETCH FIRST 1 ROW ONLY;
    RETURN l_run;
  END last_run;

END dwh_run;
/
