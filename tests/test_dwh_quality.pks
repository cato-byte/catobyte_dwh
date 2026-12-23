CREATE OR REPLACE PACKAGE test_dwh_quality AS
  --%suite(Data quality)
  --%rollback(manual)

  --%beforeeach
  PROCEDURE reset;

  --%test(A row breaking a QUARANTINE rule is not loaded and is kept as JSON)
  PROCEDURE quarantine_rule;

  --%test(A row without its grain or business key is quarantined)
  PROCEDURE missing_key_is_quarantined;

  --%test(A row breaking a WARN rule is loaded and counted)
  PROCEDURE warn_rule;

  --%test(A FAIL rule stops the load, loads nothing, and the run is logged as FAILED)
  PROCEDURE fail_rule;
END test_dwh_quality;
/
