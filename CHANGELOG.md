# Changelog

All notable changes to this project. Versions follow [semantic versioning](https://semver.org).

## [0.1.0] - 2026-12-23

First release.

### Added
- Declarations: `dwh_meta.register_dimension`, `register_fact`, `add_lookup`, `unregister`; tables
  created from the source table's column types.
- Slowly changing dimensions, types 1 and 2 per column, dated by an effective column or the load time;
  changes dated before the current version are counted as warnings.
- Inferred members for facts that arrive before their dimension, completed in place later; or
  quarantine, for dimensions that forbid them.
- Point-in-time surrogate-key lookup at the fact's event time; facts merged on their grain.
- Data-quality rules: `QUARANTINE` (row saved as JSON), `WARN`, `FAIL`; required columns checked.
- Reconciliation after each fact load: row count and sum of each measure.
- Run log in an autonomous transaction, one transaction per load, `dwh_run.load_all` in load order.
- Date dimension builder.
- Retail example, 16 utPLSQL tests on Oracle Database Free in CI, releases to GitHub Packages.
