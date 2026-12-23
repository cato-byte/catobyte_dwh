CREATE OR REPLACE PACKAGE dwh_meta AS
  -- Declares dimensions and facts. Registering creates the warehouse table from the source table.

  c_version CONSTANT VARCHAR2(20) := '0.1.0';

  -- Dimension versions run from valid_from (included) to valid_to (excluded).
  FUNCTION start_of_time RETURN TIMESTAMP DETERMINISTIC;
  FUNCTION end_of_time RETURN TIMESTAMP DETERMINISTIC;

  -- p_name          the dimension table to load, e.g. DIM_CUSTOMER (created if missing)
  -- p_source        the staging table it is loaded from
  -- p_business_key  column(s) identifying a member in the source, e.g. 'CUSTOMER_ID'
  -- p_scd1_cols     columns overwritten in every version when they change (type 1)
  -- p_scd2_cols     columns whose change starts a new version (type 2)
  -- p_effective_col source column telling when a change happened; without it, the load time
  -- p_allow_inferred whether a fact may create a placeholder member for an unknown key
  PROCEDURE register_dimension(
    p_name           VARCHAR2,
    p_source         VARCHAR2,
    p_business_key   VARCHAR2,
    p_scd1_cols      VARCHAR2 DEFAULT NULL,
    p_scd2_cols      VARCHAR2 DEFAULT NULL,
    p_effective_col  VARCHAR2 DEFAULT NULL,
    p_allow_inferred BOOLEAN  DEFAULT TRUE,
    p_load_order     NUMBER   DEFAULT 10);

  -- p_name           the fact table, e.g. FACT_SALE (created if missing)
  -- p_grain          column(s) identifying one fact; a fact loaded again is updated, not duplicated
  -- p_measures       numeric columns copied from the source, and reconciled
  -- p_event_time_col when the fact happened: used to pick the dimension version valid at that time
  -- p_attributes     other columns copied as they are, e.g. a DATE_KEY or an order number
  PROCEDURE register_fact(
    p_name           VARCHAR2,
    p_source         VARCHAR2,
    p_grain          VARCHAR2,
    p_measures       VARCHAR2,
    p_event_time_col VARCHAR2 DEFAULT NULL,
    p_attributes     VARCHAR2 DEFAULT NULL,
    p_load_order     NUMBER   DEFAULT 100);

  -- Links a fact to a dimension: adds the surrogate-key column (<dimension>_SK by default) to the fact.
  -- p_source_cols: the fact source columns holding the dimension's business key (default: same names).
  PROCEDURE add_lookup(
    p_fact        VARCHAR2,
    p_dimension   VARCHAR2,
    p_source_cols VARCHAR2 DEFAULT NULL,
    p_sk_col      VARCHAR2 DEFAULT NULL);

  -- Removes the declarations (not the tables or their data).
  PROCEDURE unregister(p_name VARCHAR2);

  FUNCTION entity(p_name VARCHAR2) RETURN dwh_entity%ROWTYPE;

  -- The surrogate-key column of a dimension: <DIMENSION>_SK.
  FUNCTION sk_column(p_dimension VARCHAR2) RETURN VARCHAR2;
END dwh_meta;
/
