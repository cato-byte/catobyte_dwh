CREATE OR REPLACE PACKAGE BODY test_dwh_calendar AS

  PROCEDURE reset IS
  BEGIN
    test_fixture.reset;
  END reset;

  PROCEDURE one_row_per_day IS
  BEGIN
    dwh_calendar.build_date_dimension(DATE '2024-01-01', DATE '2024-12-31', 'T_DIM_DATE');

    ut.expect(test_fixture.count_rows('t_dim_date')).to_equal(366);
    ut.expect(test_fixture.scalar('SELECT day_name || '' '' || day_of_week || '' '' || is_weekend || '' '' || iso_week'
      || ' FROM t_dim_date WHERE date_key = 20241224')).to_equal('Tuesday 2 N 52');
    ut.expect(test_fixture.scalar('SELECT is_weekend FROM t_dim_date WHERE date_key = 20241228')).to_equal('Y');
  END one_row_per_day;

  PROCEDURE rebuild_adds_missing_days IS
  BEGIN
    dwh_calendar.build_date_dimension(DATE '2024-01-01', DATE '2024-01-31', 'T_DIM_DATE');

    dwh_calendar.build_date_dimension(DATE '2024-01-15', DATE '2024-02-29', 'T_DIM_DATE');

    ut.expect(test_fixture.count_rows('t_dim_date')).to_equal(60);
  END rebuild_adds_missing_days;

END test_dwh_calendar;
/
