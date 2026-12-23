CREATE OR REPLACE PACKAGE test_dwh_fact AS
  --%suite(Facts)
  --%rollback(manual)

  --%beforeeach
  PROCEDURE reset;

  --%test(Each fact points to the dimension version valid when it happened)
  PROCEDURE points_to_the_version_valid_at_event_time;

  --%test(Loading facts again corrects them and never duplicates them)
  PROCEDURE reload_corrects_without_duplicates;

  --%test(Every load is reconciled: count of facts and sum of each measure)
  PROCEDURE load_is_reconciled;

  --%test(An unknown key is quarantined when the dimension forbids inferred members)
  PROCEDURE unknown_key_quarantined_when_inferred_forbidden;
END test_dwh_fact;
/
