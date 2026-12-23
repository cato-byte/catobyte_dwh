CREATE OR REPLACE PACKAGE dwh_quality AS
  -- Declarative data-quality rules, checked on the source table before every load.
  --
  -- A rule is a SQL condition that every valid row meets, e.g. 'AMOUNT >= 0'. What happens to the
  -- rows that do not:
  --   QUARANTINE  they are not loaded, and saved as JSON in DWH_QUARANTINE with the rule's name
  --   WARN        they are loaded and counted in DWH_RUN_LOG.ROWS_WARNED
  --   FAIL        the whole load stops and nothing is loaded

  PROCEDURE add_rule(p_source VARCHAR2, p_name VARCHAR2, p_condition VARCHAR2,
                     p_action VARCHAR2 DEFAULT 'QUARANTINE');

  PROCEDURE remove_rule(p_source VARCHAR2, p_name VARCHAR2);

  -- Applies the rules of p_source, plus "not null" on p_required columns, for one load.
  -- Returns a condition that selects the valid rows of the source (alias: none).
  FUNCTION check_source(p_source VARCHAR2, p_run_id NUMBER, p_required dwh_util.names_t) RETURN VARCHAR2;
END dwh_quality;
/
