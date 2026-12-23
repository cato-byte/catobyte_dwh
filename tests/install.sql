-- Installs the test packages (after src/install.sql).
WHENEVER SQLERROR EXIT FAILURE
SET DEFINE OFF
SET FEEDBACK OFF
@@test_fixture.pks
@@test_fixture.pkb
@@test_dwh_scd.pks
@@test_dwh_scd.pkb
@@test_dwh_fact.pks
@@test_dwh_fact.pkb
@@test_dwh_quality.pks
@@test_dwh_quality.pkb
@@test_dwh_calendar.pks
@@test_dwh_calendar.pkb
SET PAGESIZE 100 LINESIZE 200
COLUMN name FORMAT A20
COLUMN text FORMAT A140
SELECT name, type, line, text FROM user_errors WHERE name LIKE 'TEST\_%' ESCAPE '\' ORDER BY name, type, sequence;
DECLARE
  l_errors NUMBER;
BEGIN
  SELECT COUNT(*) INTO l_errors FROM user_errors WHERE name LIKE 'TEST\_%' ESCAPE '\';
  IF l_errors > 0 THEN
    RAISE_APPLICATION_ERROR(-20000, l_errors || ' compilation error(s) in the tests, see above');
  END IF;
END;
/
