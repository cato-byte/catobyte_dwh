CREATE OR REPLACE PACKAGE BODY dwh_recon AS

  PROCEDURE compare(p_run_id NUMBER, p_check VARCHAR2, p_expected_sql VARCHAR2, p_actual_sql VARCHAR2) IS
    l_expected NUMBER;
    l_actual   NUMBER;
    l_ok       CHAR(1);
  BEGIN
    EXECUTE IMMEDIATE p_expected_sql INTO l_expected;
    EXECUTE IMMEDIATE p_actual_sql INTO l_actual;
    l_ok := CASE WHEN DECODE(l_expected, l_actual, 1, 0) = 1 THEN 'Y' ELSE 'N' END;
    INSERT INTO dwh_recon_log (run_id, check_name, expected, actual, ok)
    VALUES (p_run_id, SUBSTR(p_check, 1, 200), l_expected, l_actual, l_ok);
    IF l_ok = 'N' THEN
      RAISE_APPLICATION_ERROR(-20020, 'Reconciliation failed: ' || p_check
                                      || ' (expected ' || l_expected || ', found ' || l_actual || ')');
    END IF;
  END compare;

END dwh_recon;
/
