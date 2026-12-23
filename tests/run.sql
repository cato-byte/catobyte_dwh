-- Runs every test suite of the current schema.
SET SERVEROUTPUT ON SIZE UNLIMITED
SET FEEDBACK OFF
SET LINESIZE 200
BEGIN
  ut.run(USER, a_color_console => FALSE);
END;
/
EXIT
