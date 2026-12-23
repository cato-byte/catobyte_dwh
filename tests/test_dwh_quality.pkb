CREATE OR REPLACE PACKAGE BODY test_dwh_quality AS
  t2 CONSTANT TIMESTAMP := test_fixture.t2;

  PROCEDURE reset IS
  BEGIN
    test_fixture.reset;
  END reset;

  PROCEDURE quarantine_rule IS
    l_run_id NUMBER;
  BEGIN
    dwh_quality.add_rule('T_STG_SALE', 'positive amount', 'AMOUNT > 0');
    test_fixture.add_sale('good', 'alice', t2, 10);
    test_fixture.add_sale('bad', 'alice', t2, -5);

    dwh_run.load('T_FACT_SALE');

    l_run_id := dwh_run.last_run('T_FACT_SALE').run_id;
    ut.expect(test_fixture.count_rows('t_fact_sale')).to_equal(1);
    ut.expect(dwh_run.last_run('T_FACT_SALE').rows_quarantined).to_equal(1);
    ut.expect(test_fixture.scalar('SELECT JSON_VALUE(row_data, ''$.SALE_ID'') FROM dwh_quarantine'
      || ' WHERE run_id = ' || l_run_id || ' AND rule_name = ''positive amount''')).to_equal('bad');
  END quarantine_rule;

  PROCEDURE missing_key_is_quarantined IS
  BEGIN
    test_fixture.add_sale('good', 'alice', t2, 10);
    test_fixture.add_sale(NULL, 'alice', t2, 20);

    dwh_run.load('T_FACT_SALE');

    ut.expect(test_fixture.count_rows('t_fact_sale')).to_equal(1);
    ut.expect(test_fixture.count_rows('dwh_quarantine', 'run_id = ' || dwh_run.last_run('T_FACT_SALE').run_id
      || ' AND rule_name = ''REQUIRED SALE_ID''')).to_equal(1);
  END missing_key_is_quarantined;

  PROCEDURE warn_rule IS
  BEGIN
    dwh_quality.add_rule('T_STG_SALE', 'small amount', 'AMOUNT < 1000', 'WARN');
    test_fixture.add_sale('s1', 'alice', t2, 10);
    test_fixture.add_sale('s2', 'alice', t2, 5000);

    dwh_run.load('T_FACT_SALE');

    ut.expect(test_fixture.count_rows('t_fact_sale')).to_equal(2);
    ut.expect(dwh_run.last_run('T_FACT_SALE').rows_warned).to_equal(1);
  END warn_rule;

  PROCEDURE fail_rule IS
    l_error NUMBER := 0;
  BEGIN
    dwh_quality.add_rule('T_STG_SALE', 'known customer', 'CUSTOMER_ID IS NOT NULL', 'FAIL');
    test_fixture.add_sale('s1', 'alice', t2, 10);
    test_fixture.add_sale('s2', NULL, t2, 20);

    BEGIN
      dwh_run.load('T_FACT_SALE');
    EXCEPTION
      WHEN OTHERS THEN
        l_error := SQLCODE;
    END;

    ut.expect(l_error).to_equal(-20010);
    ut.expect(test_fixture.count_rows('t_fact_sale')).to_equal(0);
    ut.expect(dwh_run.last_run('T_FACT_SALE').status).to_equal('FAILED');
  END fail_rule;

END test_dwh_quality;
/
