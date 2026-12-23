# catobyte_dwh

**A metadata-driven data-warehouse loading framework for Oracle, in PL/SQL.**

[![ci](https://github.com/cato-byte/catobyte_dwh/actions/workflows/ci.yml/badge.svg)](https://github.com/cato-byte/catobyte_dwh/actions/workflows/ci.yml)

You *declare* your dimensions, facts and quality rules; the framework creates the tables, generates
the SQL and runs the loads. The same tested code solves the classic hard problems of a star schema
in every project, so the project-specific code is a few declarations.

| Problem | How it is solved | Package |
|---|---|---|
| Keeping history of dimensions | SCD type 1 (overwrite) and type 2 (new version) per column, from an effective date | `dwh_scd` |
| A fact arrives before its dimension member | An *inferred* member is created, then completed in place when the dimension arrives; or the fact is quarantined, if the dimension forbids it | `dwh_fact`, `dwh_scd` |
| Linking a fact to the right version | Point-in-time lookup: the surrogate key of the version valid **when the fact happened** | `dwh_fact` |
| Re-running a load | Facts are merged on their grain, dimensions compare before writing: loading twice changes nothing | `dwh_fact`, `dwh_scd` |
| A failed load leaves half the data | One transaction per load: all or nothing. The log is written in an autonomous transaction, so failures are logged too | `dwh_run` |
| Dirty source data | Declarative rules: `QUARANTINE` (row kept as JSON, not loaded), `WARN` (loaded, counted), `FAIL` (load stopped) | `dwh_quality` |
| Proving the load is right | Reconciliation after every fact load: row count and sum of each measure, source vs warehouse | `dwh_recon` |
| Late changes | A change dated before the current version started is not applied blindly: it is counted as a warning | `dwh_scd` |
| Date dimension | One row per day, ISO weeks, weekends, integer `DATE_KEY` | `dwh_calendar` |
| SQL injection through metadata | Every declared table and column name is checked with `DBMS_ASSERT` before it reaches dynamic SQL | `dwh_util` |

## A star schema in a few lines

From [examples/retail/demo.sql](examples/retail/demo.sql):

```sql
BEGIN
  dwh_meta.register_dimension(
    p_name => 'DIM_CUSTOMER', p_source => 'STG_CUSTOMER', p_business_key => 'CUSTOMER_ID',
    p_scd1_cols => 'NAME', p_scd2_cols => 'SEGMENT, COUNTRY', p_effective_col => 'UPDATED_AT');
  dwh_meta.register_dimension(
    p_name => 'DIM_PRODUCT', p_source => 'STG_PRODUCT', p_business_key => 'SKU',
    p_scd1_cols => 'LABEL', p_scd2_cols => 'CATEGORY');
  dwh_meta.register_fact(
    p_name => 'FACT_SALE', p_source => 'STG_SALE', p_grain => 'SALE_ID',
    p_measures => 'QUANTITY, AMOUNT', p_event_time_col => 'SOLD_AT', p_attributes => 'DATE_KEY');
  dwh_meta.add_lookup('FACT_SALE', 'DIM_CUSTOMER');
  dwh_meta.add_lookup('FACT_SALE', 'DIM_PRODUCT');
  dwh_quality.add_rule('STG_SALE', 'positive quantity', 'QUANTITY > 0');
  dwh_calendar.build_date_dimension(DATE '2026-01-01', DATE '2026-12-31');
END;
/
EXEC dwh_run.load_all
```

The demo loads two extractions. A sale arrives for customer `C3` before `C3` exists, and
customer `C1` changes segment in March. The result, as printed by the CI run:

```
CUSTOMER_I NAME   SEGMENT  VALID_FROM VALID_TO   CURRENT INFERRED
C1         Alice  Retail   1900-01-01 2026-03-01 N       N
C1         Alice  Private  2026-03-01 9999-12-31 Y       N
C2         Bob    Private  1900-01-01 9999-12-31 Y       N
C3         Carla  Retail   1900-01-01 9999-12-31 Y       N        <- inferred by a sale, then completed

SEGMENT  MONTH     AMOUNT  SALES                                  <- each sale is counted in the segment
Private  February    12.5      1                                     the customer had at that time
Retail   February      54      2
Private  March       37.5      1
```

Sale `S4` (quantity 0) is in `DWH_QUARANTINE` as JSON, with the name of the rule that rejected it.

## Installation

Download the zip from the [latest release](https://github.com/cato-byte/catobyte_dwh/releases)
(also published on GitHub Packages as `co.catobyte.dwh:catobyte-dwh`, type `zip`), then, in the
schema that will hold the warehouse:

```bash
sqlplus user/password@//host/service @src/install.sql
```

The script is safe to run again: tables are created only if missing, packages are replaced. It
stops if anything fails to compile or is missing.

The schema needs **direct** grants, because registering an entity creates its table and stored
PL/SQL ignores privileges that come from roles:

```sql
GRANT CREATE TABLE, CREATE SEQUENCE, CREATE VIEW, CREATE PROCEDURE TO dwh;
ALTER USER dwh QUOTA UNLIMITED ON users;
```

Needs Oracle Database 23ai or later (`CREATE TABLE IF NOT EXISTS`, `JSON_OBJECT(*)`).

## How a load works

```
dwh_run.load('FACT_SALE')
  ├─ log the run (autonomous transaction)                 DWH_RUN_LOG
  ├─ dwh_quality.check_source                              DWH_QUARANTINE
  │    required columns not null, QUARANTINE / WARN / FAIL rules
  ├─ dwh_fact.load_fact
  │    unknown keys: inferred member, or quarantine
  │    one row per grain (latest event wins)
  │    surrogate key of the version valid at the event time
  │    MERGE on the grain
  ├─ dwh_recon.compare: count and sum of each measure      DWH_RECON_LOG
  └─ commit, or roll back everything and log the error
```

Metadata lives in `DWH_ENTITY`, `DWH_FACT_LOOKUP` and `DWH_QUALITY_RULE`; every run in
`DWH_RUN_LOG` with its counters (read, inserted, updated, quarantined, warned).

Dimension versions run from `VALID_FROM` (included) to `VALID_TO` (excluded); the first version
starts at `dwh_meta.start_of_time`, so that older facts still find a member.

## API

| Call | Does |
|---|---|
| `dwh_meta.register_dimension(name, source, business_key, scd1_cols, scd2_cols, effective_col, allow_inferred, load_order)` | Declares a dimension and creates its table |
| `dwh_meta.register_fact(name, source, grain, measures, event_time_col, attributes, load_order)` | Declares a fact and creates its table |
| `dwh_meta.add_lookup(fact, dimension, source_cols, sk_col)` | Links a fact to a dimension (adds `<DIMENSION>_SK`) |
| `dwh_meta.unregister(name)` | Removes a declaration (keeps the table and its data) |
| `dwh_quality.add_rule(source, name, condition, action)` / `remove_rule` | Quality rules on a source table |
| `dwh_run.load(entity)` / `dwh_run.load_all` | Runs one load, or all of them, dimensions first |
| `dwh_run.last_run(entity)` | The last `DWH_RUN_LOG` row of an entity |
| `dwh_calendar.build_date_dimension(from, to, table)` | Builds or extends a date dimension |

Each package specification in [src/packages](src/packages) documents its behaviour.

## Tests

16 [utPLSQL](https://utplsql.org) tests, one per behaviour: SCD types 1 and 2, idempotent reloads,
late changes, inferred members, point-in-time lookups, quarantine, warnings, failing rules,
reconciliation and the date dimension. [tools/test.sh](tools/test.sh) starts Oracle Database Free
in Docker, installs utPLSQL and the kit, runs the retail example, then the tests. CI runs it on every
push and pull request.

```bash
tools/test.sh          # KEEP=1 tools/test.sh leaves the database running
```

Oracle Database Free needs x86-64. On some ARM machines it does not start (its shared memory
allocation fails), so run the tests in CI or on an x86-64 machine.

## Releases

Pushing a tag `vX.Y.Z` (on `main`, matching `dwh_meta.c_version`, with notes in
[CHANGELOG.md](CHANGELOG.md)) runs the tests, then publishes the zip and its SHA-256 checksum to
GitHub Packages and to a GitHub release.

## Roadmap

See the [issues](https://github.com/cato-byte/catobyte_dwh/issues): bitemporal tables, partition
lifecycle and purge, SCD types 3 and 6, historised hierarchies, VPD and redaction, materialized
views with query rewrite, a web console over the metadata.

## Used by

[catobyte_maritime_compliance](https://github.com/cato-byte/catobyte_maritime_compliance): real-time
ship positions (AIS) into an Oracle data warehouse.

## Stack

Oracle Database 23ai Free · PL/SQL · utPLSQL · Docker · GitHub Actions · GitHub Packages
