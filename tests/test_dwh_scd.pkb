CREATE OR REPLACE PACKAGE BODY test_dwh_scd AS
  -- Shortcuts to the fixture.
  t1 CONSTANT TIMESTAMP := test_fixture.t1;
  t2 CONSTANT TIMESTAMP := test_fixture.t2;
  t3 CONSTANT TIMESTAMP := test_fixture.t3;

  FUNCTION versions(p_customer VARCHAR2) RETURN NUMBER IS
  BEGIN
    RETURN test_fixture.count_rows('t_dim_customer', 'customer_id = ''' || p_customer || '''');
  END versions;

  PROCEDURE reset IS
  BEGIN
    test_fixture.reset;
  END reset;

  PROCEDURE first_load IS
  BEGIN
    test_fixture.add_customer('alice', 'Alice', 'Retail', 'CH', t1);
    test_fixture.add_customer('bob', 'Bob', 'Private', 'FR', t1);

    dwh_run.load('T_DIM_CUSTOMER');

    ut.expect(test_fixture.count_rows('t_dim_customer', 'is_current = ''Y''')).to_equal(2);
    ut.expect(test_fixture.count_rows('t_dim_customer',
      'valid_from = dwh_meta.start_of_time() AND valid_to = dwh_meta.end_of_time()')).to_equal(2);
    ut.expect(dwh_run.last_run('T_DIM_CUSTOMER').status).to_equal('OK');
    ut.expect(dwh_run.last_run('T_DIM_CUSTOMER').rows_inserted).to_equal(2);
  END first_load;

  PROCEDURE type2_change_opens_a_version IS
  BEGIN
    test_fixture.add_customer('alice', 'Alice', 'Retail', 'CH', t1);
    dwh_run.load('T_DIM_CUSTOMER');
    test_fixture.clear_staging;
    test_fixture.add_customer('alice', 'Alice', 'Private', 'CH', t2);

    dwh_run.load('T_DIM_CUSTOMER');

    ut.expect(versions('alice')).to_equal(2);
    ut.expect(test_fixture.count_rows('t_dim_customer',
      'segment = ''Retail'' AND is_current = ''N'' AND valid_to = TIMESTAMP ''2026-02-01 00:00:00''')).to_equal(1);
    ut.expect(test_fixture.count_rows('t_dim_customer',
      'segment = ''Private'' AND is_current = ''Y'' AND valid_from = TIMESTAMP ''2026-02-01 00:00:00''')).to_equal(1);
  END type2_change_opens_a_version;

  PROCEDURE type1_change_overwrites_history IS
  BEGIN
    test_fixture.add_customer('alice', 'Alice', 'Retail', 'CH', t1);
    dwh_run.load('T_DIM_CUSTOMER');
    test_fixture.clear_staging;
    test_fixture.add_customer('alice', 'Alice', 'Private', 'CH', t2);
    dwh_run.load('T_DIM_CUSTOMER');
    test_fixture.clear_staging;
    test_fixture.add_customer('alice', 'Alice Martin', 'Private', 'CH', t3);

    dwh_run.load('T_DIM_CUSTOMER');

    ut.expect(versions('alice')).to_equal(2);
    ut.expect(test_fixture.count_rows('t_dim_customer', 'name = ''Alice Martin''')).to_equal(2);
  END type1_change_overwrites_history;

  PROCEDURE reload_is_idempotent IS
  BEGIN
    test_fixture.add_customer('alice', 'Alice', 'Retail', 'CH', t1);
    test_fixture.add_customer('bob', 'Bob', 'Private', 'FR', t1);
    dwh_run.load('T_DIM_CUSTOMER');

    dwh_run.load('T_DIM_CUSTOMER');

    ut.expect(test_fixture.count_rows('t_dim_customer')).to_equal(2);
    ut.expect(dwh_run.last_run('T_DIM_CUSTOMER').rows_inserted).to_equal(0);
    ut.expect(dwh_run.last_run('T_DIM_CUSTOMER').rows_updated).to_equal(0);
  END reload_is_idempotent;

  PROCEDURE backdated_change_is_warned IS
  BEGIN
    test_fixture.add_customer('alice', 'Alice', 'Retail', 'CH', t1);
    dwh_run.load('T_DIM_CUSTOMER');
    test_fixture.clear_staging;
    test_fixture.add_customer('alice', 'Alice', 'Private', 'CH', t3);
    dwh_run.load('T_DIM_CUSTOMER');
    test_fixture.clear_staging;
    test_fixture.add_customer('alice', 'Alice', 'Corporate', 'CH', t2);

    dwh_run.load('T_DIM_CUSTOMER');

    ut.expect(versions('alice')).to_equal(2);
    ut.expect(test_fixture.count_rows('t_dim_customer', 'segment = ''Corporate''')).to_equal(0);
    ut.expect(dwh_run.last_run('T_DIM_CUSTOMER').rows_warned).to_equal(1);
  END backdated_change_is_warned;

  PROCEDURE inferred_member_is_completed IS
  BEGIN
    test_fixture.add_sale('s1', 'carol', t2, 10);
    dwh_run.load('T_FACT_SALE');
    ut.expect(test_fixture.count_rows('t_dim_customer', 'customer_id = ''carol'' AND is_inferred = ''Y''')).to_equal(1);

    test_fixture.add_customer('carol', 'Carol', 'Retail', 'IT', t3);
    dwh_run.load('T_DIM_CUSTOMER');

    ut.expect(versions('carol')).to_equal(1);
    ut.expect(test_fixture.count_rows('t_dim_customer',
      'customer_id = ''carol'' AND is_inferred = ''N'' AND name = ''Carol'' AND is_current = ''Y''')).to_equal(1);
  END inferred_member_is_completed;

END test_dwh_scd;
/
