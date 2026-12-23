CREATE OR REPLACE PACKAGE BODY test_dwh_fact AS
  t1 CONSTANT TIMESTAMP := test_fixture.t1;
  t2 CONSTANT TIMESTAMP := test_fixture.t2;
  t3 CONSTANT TIMESTAMP := test_fixture.t3;
  t4 CONSTANT TIMESTAMP := test_fixture.t4;

  FUNCTION segment_of_sale(p_sale VARCHAR2) RETURN VARCHAR2 IS
  BEGIN
    RETURN test_fixture.scalar('SELECT d.segment FROM t_fact_sale f JOIN t_dim_customer d'
      || ' ON d.t_dim_customer_sk = f.t_dim_customer_sk WHERE f.sale_id = ''' || p_sale || '''');
  END segment_of_sale;

  PROCEDURE reset IS
  BEGIN
    test_fixture.reset;
  END reset;

  PROCEDURE points_to_the_version_valid_at_event_time IS
  BEGIN
    test_fixture.add_customer('alice', 'Alice', 'Retail', 'CH', t1);
    dwh_run.load('T_DIM_CUSTOMER');
    test_fixture.clear_staging;
    test_fixture.add_customer('alice', 'Alice', 'Private', 'CH', t3);
    dwh_run.load('T_DIM_CUSTOMER');
    test_fixture.add_sale('before', 'alice', t2, 10);
    test_fixture.add_sale('after', 'alice', t4, 20);

    dwh_run.load('T_FACT_SALE');

    ut.expect(segment_of_sale('before')).to_equal('Retail');
    ut.expect(segment_of_sale('after')).to_equal('Private');
  END points_to_the_version_valid_at_event_time;

  PROCEDURE reload_corrects_without_duplicates IS
  BEGIN
    test_fixture.add_customer('alice', 'Alice', 'Retail', 'CH', t1);
    dwh_run.load('T_DIM_CUSTOMER');
    test_fixture.add_sale('s1', 'alice', t2, 10);
    test_fixture.add_sale('s2', 'alice', t2, 20);
    dwh_run.load('T_FACT_SALE');
    EXECUTE IMMEDIATE 'UPDATE t_stg_sale SET amount = 15 WHERE sale_id = ''s1''';

    dwh_run.load('T_FACT_SALE');

    ut.expect(test_fixture.count_rows('t_fact_sale')).to_equal(2);
    ut.expect(test_fixture.scalar('SELECT amount FROM t_fact_sale WHERE sale_id = ''s1''')).to_equal('15');
    ut.expect(dwh_run.last_run('T_FACT_SALE').rows_inserted).to_equal(0);
    ut.expect(dwh_run.last_run('T_FACT_SALE').rows_updated).to_equal(1);
  END reload_corrects_without_duplicates;

  PROCEDURE load_is_reconciled IS
    l_run_id NUMBER;
  BEGIN
    test_fixture.add_sale('s1', 'alice', t2, 10);
    test_fixture.add_sale('s2', 'bob', t2, 32.5);

    dwh_run.load('T_FACT_SALE');

    l_run_id := dwh_run.last_run('T_FACT_SALE').run_id;
    ut.expect(test_fixture.count_rows('dwh_recon_log', 'run_id = ' || l_run_id || ' AND ok = ''Y''')).to_equal(2);
    ut.expect(test_fixture.scalar('SELECT actual FROM dwh_recon_log WHERE run_id = ' || l_run_id
      || ' AND check_name = ''sum of AMOUNT''')).to_equal('42.5');
  END load_is_reconciled;

  PROCEDURE unknown_key_quarantined_when_inferred_forbidden IS
  BEGIN
    dwh_meta.register_dimension(
      p_name => 'T_DIM_CUSTOMER', p_source => 'T_STG_CUSTOMER', p_business_key => 'CUSTOMER_ID',
      p_scd1_cols => 'NAME', p_scd2_cols => 'SEGMENT, COUNTRY', p_effective_col => 'UPDATED_AT',
      p_allow_inferred => FALSE);
    test_fixture.add_customer('alice', 'Alice', 'Retail', 'CH', t1);
    dwh_run.load('T_DIM_CUSTOMER');
    test_fixture.add_sale('s1', 'alice', t2, 10);
    test_fixture.add_sale('s2', 'zed', t2, 99);

    dwh_run.load('T_FACT_SALE');

    ut.expect(test_fixture.count_rows('t_fact_sale')).to_equal(1);
    ut.expect(test_fixture.count_rows('t_dim_customer', 'customer_id = ''zed''')).to_equal(0);
    ut.expect(test_fixture.count_rows('dwh_quarantine', 'run_id = ' || dwh_run.last_run('T_FACT_SALE').run_id
      || ' AND rule_name = ''UNKNOWN T_DIM_CUSTOMER''')).to_equal(1);
  END unknown_key_quarantined_when_inferred_forbidden;

END test_dwh_fact;
/
