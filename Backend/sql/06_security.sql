-- =============================================================================
-- BoardMap - 06_security.sql : roles, GRANT / REVOKE, and access demos
-- =============================================================================
-- Principle of least privilege: each role gets only what its job needs.
--
--   Role                  Login  Can do
--   boardmap_test_reader  yes    The FastAPI app's role. Owns the tables (SELECT/INSERT/
--                                UPDATE/DELETE). NOT changed by this script, so the app
--                                keeps working exactly as before.
--   boardmap_readonly     no     Reports: SELECT on the 3 views, and on users(id,
--                                full_name, role, created_at) only - never password_hash.
--   boardmap_auditor      no     Reads the history tables (audit log, moderation events,
--                                report history). Cannot change anything.
--   boardmap_admin_ops    no     May CALL sp_set_listing_status (revoked from PUBLIC).
--
-- The new roles are NOLOGIN group roles: a real person would get a LOGIN role that is
-- a member of one of them (GRANT boardmap_readonly TO some_user;).
--
-- Must run as a superuser (creating roles needs it):
--   psql -U postgres -d boardmap_db -f 06_security.sql
-- Needs 02, 03 and 04 first. Safe to run more than once.
-- Part 2 shows DENIED operations on purpose: those red ERROR lines are expected.
-- =============================================================================

-- ---------------------------------------------------------------------------
-- Part 1: create roles and grant privileges (stops on any unexpected error)
-- ---------------------------------------------------------------------------
\set ON_ERROR_STOP on
BEGIN;

DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'boardmap_readonly') THEN
        CREATE ROLE boardmap_readonly NOLOGIN;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'boardmap_auditor') THEN
        CREATE ROLE boardmap_auditor NOLOGIN;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'boardmap_admin_ops') THEN
        CREATE ROLE boardmap_admin_ops NOLOGIN;
    END IF;
END
$$;

GRANT USAGE ON SCHEMA public TO boardmap_readonly, boardmap_auditor, boardmap_admin_ops;

-- Read-only reporting: views, plus safe columns of users (column-level privilege).
GRANT SELECT ON v_public_listings, v_owner_inquiry_summary, v_issue_report_summary TO boardmap_readonly;
GRANT SELECT (id, full_name, role, created_at) ON users TO boardmap_readonly;
GRANT EXECUTE ON FUNCTION fn_search_public_listings(text, numeric) TO boardmap_readonly;

-- Auditing: history tables only.
GRANT SELECT ON db_audit_log, listing_moderation_events, issue_report_history TO boardmap_auditor;

-- Admin operations: only this role (and the owner) may run the status procedure.
REVOKE EXECUTE ON PROCEDURE sp_set_listing_status(integer, integer, varchar, text) FROM PUBLIC;
GRANT EXECUTE ON PROCEDURE sp_set_listing_status(integer, integer, varchar, text) TO boardmap_admin_ops;

-- Nobody but the owner may write the audit log directly.
REVOKE ALL ON db_audit_log FROM PUBLIC;

COMMIT;

\echo '\n06_security.sql part 1: roles and privileges are set.'
\pset border 2

\echo '\n--- Who has which privileges on the views and history tables ---'
SELECT grantee, table_name, string_agg(privilege_type, ', ' ORDER BY privilege_type) AS privileges
FROM information_schema.role_table_grants
WHERE grantee IN ('boardmap_readonly', 'boardmap_auditor')
GROUP BY grantee, table_name
ORDER BY grantee, table_name;

-- ---------------------------------------------------------------------------
-- Part 2: demonstrations. Errors below are EXPECTED (they prove access is denied).
-- Every denied statement targets id = -1, so even if it were allowed it would
-- change no rows.
-- ---------------------------------------------------------------------------
\set ON_ERROR_STOP off

\echo '\n=== Demo A: boardmap_readonly can read the public view ==='
SET ROLE boardmap_readonly;
SELECT COUNT(*) AS public_listings FROM v_public_listings;
SELECT id, full_name, role FROM users ORDER BY id LIMIT 3;

\echo '\n=== Demo B: boardmap_readonly is DENIED password hashes, raw tables and changes (expect 4 ERRORs) ==='
SELECT password_hash FROM users LIMIT 1;
SELECT * FROM boarding_houses LIMIT 1;
UPDATE boarding_houses SET status = 'Approved' WHERE id = -1;
DELETE FROM users WHERE id = -1;
RESET ROLE;

\echo '\n=== Demo C: REVOKE takes a privilege away (expect 1 ERROR), then GRANT gives it back ==='
REVOKE SELECT ON v_issue_report_summary FROM boardmap_readonly;
SET ROLE boardmap_readonly;
SELECT * FROM v_issue_report_summary;
RESET ROLE;
GRANT SELECT ON v_issue_report_summary TO boardmap_readonly;
SET ROLE boardmap_readonly;
SELECT * FROM v_issue_report_summary ORDER BY status;
RESET ROLE;

\echo '\n=== Demo D: boardmap_auditor reads history but cannot call the admin procedure (expect 1 ERROR) ==='
SET ROLE boardmap_auditor;
SELECT table_name, row_id, column_name, old_value, new_value, changed_at
FROM db_audit_log ORDER BY changed_at DESC LIMIT 5;
CALL sp_set_listing_status(-1, -1, 'Approved', NULL);
RESET ROLE;

\echo '\n=== Demo E: parameterized query - an injection attempt is treated as plain text ==='
PREPARE find_user_by_email(text) AS
    SELECT id, username, role FROM users WHERE email = $1;
EXECUTE find_user_by_email($$' OR '1'='1$$);   -- returns 0 rows: no injection
DEALLOCATE find_user_by_email;

\echo '\n06_security.sql: done. The ERRORs in demos B, C and D were expected.'
