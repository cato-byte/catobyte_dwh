CREATE OR REPLACE PACKAGE dwh_run AS
  -- Runs loads and keeps a log of each one in DWH_RUN_LOG, even when it fails.

  -- Loads one dimension or fact, in one transaction: all of it or nothing.
  PROCEDURE load(p_entity VARCHAR2, p_commit BOOLEAN DEFAULT TRUE);

  -- Loads every registered entity: dimensions first, then facts, each by load order.
  PROCEDURE load_all;

  FUNCTION last_run(p_entity VARCHAR2) RETURN dwh_run_log%ROWTYPE;

  -- The time of the load in progress: changes without an effective column are dated with it.
  FUNCTION current_time RETURN TIMESTAMP;

  -- Counters the loaders fill in while a load runs.
  PROCEDURE count_read(p_rows NUMBER);
  PROCEDURE count_inserted(p_rows NUMBER);
  PROCEDURE count_updated(p_rows NUMBER);
  PROCEDURE count_quarantined(p_rows NUMBER);
  PROCEDURE count_warned(p_rows NUMBER);
END dwh_run;
/
