CREATE OR REPLACE PACKAGE dwh_scd AS
  -- Loads a slowly changing dimension from its source table. Called by dwh_run.load.
  --
  -- For each business key in the (valid, deduplicated) source:
  --   1. a placeholder member created by a fact (inferred) is completed in place;
  --   2. type 1 columns are overwritten in every version;
  --   3. if a type 2 column changed, the current version is closed at the effective time
  --      and a new version is opened;
  --   4. a new key gets its first version, valid from the start of time.
  -- A change dated before the current version started cannot be placed in history: it is not
  -- applied, and counted as a warning. Loading the same source twice changes nothing.

  PROCEDURE load_dimension(p_entity VARCHAR2, p_run_id NUMBER);
END dwh_scd;
/
