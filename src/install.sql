-- Installs catobyte_dwh in the current schema. Safe to run again (upgrades the packages).
--   sqlplus user/password@//host/service @src/install.sql
WHENEVER SQLERROR EXIT FAILURE
SET DEFINE OFF
SET FEEDBACK OFF

@@tables.sql

@@packages/dwh_util.pks
@@packages/dwh_meta.pks
@@packages/dwh_run.pks
@@packages/dwh_quality.pks
@@packages/dwh_recon.pks
@@packages/dwh_scd.pks
@@packages/dwh_fact.pks
@@packages/dwh_calendar.pks

@@packages/dwh_util.pkb
@@packages/dwh_meta.pkb
@@packages/dwh_run.pkb
@@packages/dwh_quality.pkb
@@packages/dwh_recon.pkb
@@packages/dwh_scd.pkb
@@packages/dwh_fact.pkb
@@packages/dwh_calendar.pkb

-- A package with errors is still "created": stop here if anything did not compile.
SET PAGESIZE 100 LINESIZE 200
COLUMN name FORMAT A20
COLUMN text FORMAT A140
SELECT name, type, line, text FROM user_errors WHERE name LIKE 'DWH\_%' ESCAPE '\' ORDER BY name, type, sequence;
DECLARE
  l_errors NUMBER;
BEGIN
  SELECT COUNT(*) INTO l_errors FROM user_errors WHERE name LIKE 'DWH\_%' ESCAPE '\';
  IF l_errors > 0 THEN
    RAISE_APPLICATION_ERROR(-20000, l_errors || ' compilation error(s) in catobyte_dwh, see above');
  END IF;
  -- A script that could not be opened leaves no error behind: check that every package is there.
  SELECT COUNT(*) INTO l_errors FROM user_objects
   WHERE object_type IN ('PACKAGE', 'PACKAGE BODY') AND status = 'VALID'
     AND object_name IN ('DWH_UTIL', 'DWH_META', 'DWH_RUN', 'DWH_QUALITY',
                         'DWH_RECON', 'DWH_SCD', 'DWH_FACT', 'DWH_CALENDAR');
  IF l_errors <> 16 THEN
    RAISE_APPLICATION_ERROR(-20001, 'catobyte_dwh is incomplete: ' || l_errors || ' of 16 package parts are valid');
  END IF;
END;
/
PROMPT catobyte_dwh installed.
