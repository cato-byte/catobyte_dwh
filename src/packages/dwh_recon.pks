CREATE OR REPLACE PACKAGE dwh_recon AS
  -- Reconciliation: after a load, proves that the warehouse holds what the source said.
  -- Each check compares two numbers, records them in DWH_RECON_LOG, and fails the load if they differ.

  PROCEDURE compare(p_run_id NUMBER, p_check VARCHAR2, p_expected_sql VARCHAR2, p_actual_sql VARCHAR2);
END dwh_recon;
/
