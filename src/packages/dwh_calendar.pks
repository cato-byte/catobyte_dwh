CREATE OR REPLACE PACKAGE dwh_calendar AS
  -- Builds a date dimension, one row per day; running it again only adds missing days.
  -- DATE_KEY is the date as a number, 20261224, so facts can join on it without a lookup.
  PROCEDURE build_date_dimension(p_from DATE, p_to DATE, p_table VARCHAR2 DEFAULT 'DIM_DATE');
END dwh_calendar;
/
