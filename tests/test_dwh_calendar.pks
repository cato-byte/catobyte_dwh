CREATE OR REPLACE PACKAGE test_dwh_calendar AS
  --%suite(Date dimension)
  --%rollback(manual)

  --%beforeeach
  PROCEDURE reset;

  --%test(One row per day, with ISO weeks and weekends)
  PROCEDURE one_row_per_day;

  --%test(Building it again adds only the missing days)
  PROCEDURE rebuild_adds_missing_days;
END test_dwh_calendar;
/
