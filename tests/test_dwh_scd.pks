CREATE OR REPLACE PACKAGE test_dwh_scd AS
  --%suite(Slowly changing dimensions)
  --%rollback(manual)

  --%beforeeach
  PROCEDURE reset;

  --%test(First load: one current version per key, valid since the start of time)
  PROCEDURE first_load;

  --%test(A type 2 change closes the current version and opens a new one)
  PROCEDURE type2_change_opens_a_version;

  --%test(A type 1 change overwrites every version and opens none)
  PROCEDURE type1_change_overwrites_history;

  --%test(Loading the same source twice changes nothing)
  PROCEDURE reload_is_idempotent;

  --%test(A change dated before the current version is not applied and is counted as a warning)
  PROCEDURE backdated_change_is_warned;

  --%test(A member inferred by a fact is completed in place when the dimension is loaded)
  PROCEDURE inferred_member_is_completed;
END test_dwh_scd;
/
