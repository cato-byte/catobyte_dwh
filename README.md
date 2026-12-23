# catobyte_dwh

**A metadata-driven data-warehouse loading framework for Oracle, in PL/SQL.**

> 🚧 Work in progress. The first release is being built; see the [issues](../../issues) for the roadmap.

You *declare* your dimensions, facts and rules in metadata tables; the framework generates and
runs the loads. The same tested code handles the classic hard problems of data warehousing in
every project:

| Problem | Package |
|---|---|
| Slowly changing dimensions (type 1 and type 2) | `dwh_scd` |
| Facts that arrive before their dimension (inferred members) | `dwh_fact` |
| Linking a fact to the dimension version valid *at the event time* | `dwh_fact` |
| Re-running a failed load without duplicates (idempotent batches) | `dwh_run` (log in `dwh_run_log`) |
| Declarative data-quality rules and quarantine | `dwh_quality` |
| Reconciliation between source and warehouse | `dwh_recon` (log in `dwh_recon_log`) |
| Date dimension | `dwh_calendar` |

```sql
BEGIN
  dwh_meta.register_dimension(
    p_name         => 'DIM_CUSTOMER',
    p_source       => 'STG_CUSTOMER',
    p_business_key => 'CUSTOMER_ID',
    p_scd1_cols    => 'PHONE',
    p_scd2_cols    => 'SEGMENT,COUNTRY');
END;
/
```

## Stack

Oracle Database 23ai Free · PL/SQL · utPLSQL · GitHub Actions

## Used by

[catobyte_maritime_compliance](https://github.com/cato-byte/catobyte_maritime_compliance): real-time ship positions (AIS) into an Oracle data warehouse.
