CREATE OR REPLACE PACKAGE dwh_fact AS
  -- Loads a fact table from its source table. Called by dwh_run.load.
  --
  --   1. A business key unknown to a dimension creates a placeholder (inferred) member, completed
  --      later when the dimension is loaded, or, if the dimension forbids it, the row is quarantined.
  --   2. Each fact gets the surrogate key of the dimension version valid at the fact's event time
  --      (without an event-time column, the current version).
  --   3. Facts are merged on their grain: a fact loaded again is corrected, never duplicated.
  --   4. Reconciliation: every source fact is in the table, and each measure adds up.

  PROCEDURE load_fact(p_entity VARCHAR2, p_run_id NUMBER);
END dwh_fact;
/
