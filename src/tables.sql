-- Metadata and run-log tables of catobyte_dwh. Safe to run again: existing tables are kept.

-- One row per dimension or fact the framework loads.
CREATE TABLE IF NOT EXISTS dwh_entity (
  entity_name     VARCHAR2(128)  PRIMARY KEY,
  entity_type     VARCHAR2(10)   NOT NULL CHECK (entity_type IN ('DIMENSION', 'FACT')),
  source_table    VARCHAR2(128)  NOT NULL,
  -- Dimensions
  business_key    VARCHAR2(4000),
  scd1_cols       VARCHAR2(4000),
  scd2_cols       VARCHAR2(4000),
  effective_col   VARCHAR2(128),
  allow_inferred  CHAR(1)        DEFAULT 'Y' NOT NULL CHECK (allow_inferred IN ('Y', 'N')),
  -- Facts
  grain_cols      VARCHAR2(4000),
  measure_cols    VARCHAR2(4000),
  attribute_cols  VARCHAR2(4000),
  event_time_col  VARCHAR2(128),
  load_order      NUMBER         DEFAULT 100 NOT NULL,
  registered_at   TIMESTAMP      DEFAULT SYSTIMESTAMP NOT NULL
);

-- How a fact finds its dimension rows: which source columns hold the dimension's business key.
CREATE TABLE IF NOT EXISTS dwh_fact_lookup (
  fact_name       VARCHAR2(128)  NOT NULL REFERENCES dwh_entity,
  dimension_name  VARCHAR2(128)  NOT NULL REFERENCES dwh_entity,
  source_cols     VARCHAR2(4000) NOT NULL,
  sk_col          VARCHAR2(128)  NOT NULL,
  CONSTRAINT dwh_fact_lookup_pk PRIMARY KEY (fact_name, dimension_name)
);

-- Data-quality rules: a condition every valid source row must meet.
CREATE TABLE IF NOT EXISTS dwh_quality_rule (
  rule_id         NUMBER         GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  source_table    VARCHAR2(128)  NOT NULL,
  rule_name       VARCHAR2(128)  NOT NULL,
  condition       VARCHAR2(4000) NOT NULL,
  action          VARCHAR2(10)   DEFAULT 'QUARANTINE' NOT NULL CHECK (action IN ('QUARANTINE', 'WARN', 'FAIL')),
  CONSTRAINT dwh_quality_rule_uk UNIQUE (source_table, rule_name)
);

-- One row per load: what happened, kept even when the load fails.
CREATE TABLE IF NOT EXISTS dwh_run_log (
  run_id            NUMBER         GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  entity_name       VARCHAR2(128)  NOT NULL,
  status            VARCHAR2(10)   NOT NULL CHECK (status IN ('RUNNING', 'OK', 'FAILED')),
  started_at        TIMESTAMP      NOT NULL,
  ended_at          TIMESTAMP,
  rows_read         NUMBER,
  rows_inserted     NUMBER,
  rows_updated      NUMBER,
  rows_quarantined  NUMBER,
  rows_warned       NUMBER,
  message           VARCHAR2(4000)
);

-- Source rows set aside by a quality rule, as JSON, with the rule that rejected them.
CREATE TABLE IF NOT EXISTS dwh_quarantine (
  quarantine_id   NUMBER         GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  run_id          NUMBER         NOT NULL REFERENCES dwh_run_log,
  source_table    VARCHAR2(128)  NOT NULL,
  rule_name       VARCHAR2(128)  NOT NULL,
  row_data        CLOB           CHECK (row_data IS JSON),
  quarantined_at  TIMESTAMP      DEFAULT SYSTIMESTAMP NOT NULL
);

-- Reconciliation checks of each load: what the source says against what the warehouse holds.
CREATE TABLE IF NOT EXISTS dwh_recon_log (
  run_id          NUMBER         NOT NULL REFERENCES dwh_run_log,
  check_name      VARCHAR2(200)  NOT NULL,
  expected        NUMBER,
  actual          NUMBER,
  ok              CHAR(1)        NOT NULL CHECK (ok IN ('Y', 'N')),
  CONSTRAINT dwh_recon_pk PRIMARY KEY (run_id, check_name)
);
