-- =============================================================================
-- BoardMap - 04_triggers.sql : audit triggers
-- =============================================================================
-- Two AFTER UPDATE triggers record important changes in a separate audit table:
--   trg_listing_status_audit      boarding_houses.status changes   (Pending -> Approved ...)
--   trg_room_availability_audit   listing_rooms.available_units changes
--
-- Why: the database itself keeps a history that no code path can skip, even an
-- UPDATE typed directly in psql. Requirement: admins can see who/when a listing's
-- status or room availability changed.
--
-- Safety for the running app:
--   * AFTER triggers only ADD a row to db_audit_log; they never modify the app's
--     tables or the row being saved, so API responses are unchanged.
--   * They fire only when the value really changed (WHEN ... IS DISTINCT FROM ...).
--   * The trigger functions are SECURITY DEFINER, so they always have permission to
--     write the audit table, whichever role made the change.
--
-- Safe to run more than once. Run as the app role that owns the tables:
--   psql -U boardmap_test_reader -d boardmap_db -f 04_triggers.sql
-- To remove completely:  see the "UNINSTALL" block at the end of this file.
-- =============================================================================

\set ON_ERROR_STOP on
BEGIN;

CREATE TABLE IF NOT EXISTS db_audit_log (
    id           bigserial    PRIMARY KEY,
    table_name   varchar(63)  NOT NULL,
    row_id       integer      NOT NULL,
    column_name  varchar(63)  NOT NULL,
    old_value    text,
    new_value    text,
    db_user      varchar(63)  NOT NULL DEFAULT session_user,
    changed_at   timestamptz  NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS ix_db_audit_log_table_row ON db_audit_log (table_name, row_id, changed_at);

COMMENT ON TABLE db_audit_log IS
    'Change history written by triggers: listing status and room availability.';

-- Listing status changes ------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_audit_listing_status()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
    INSERT INTO db_audit_log (table_name, row_id, column_name, old_value, new_value)
    VALUES ('boarding_houses', NEW.id, 'status', OLD.status, NEW.status);
    RETURN NULL;  -- AFTER trigger: return value is ignored
END;
$$;

DROP TRIGGER IF EXISTS trg_listing_status_audit ON boarding_houses;
CREATE TRIGGER trg_listing_status_audit
    AFTER UPDATE OF status ON boarding_houses
    FOR EACH ROW
    WHEN (OLD.status IS DISTINCT FROM NEW.status)
    EXECUTE FUNCTION fn_audit_listing_status();

-- Room availability changes ---------------------------------------------------
CREATE OR REPLACE FUNCTION fn_audit_room_availability()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
    INSERT INTO db_audit_log (table_name, row_id, column_name, old_value, new_value)
    VALUES ('listing_rooms', NEW.id, 'available_units', OLD.available_units::text, NEW.available_units::text);
    RETURN NULL;
END;
$$;

DROP TRIGGER IF EXISTS trg_room_availability_audit ON listing_rooms;
CREATE TRIGGER trg_room_availability_audit
    AFTER UPDATE OF available_units ON listing_rooms
    FOR EACH ROW
    WHEN (OLD.available_units IS DISTINCT FROM NEW.available_units)
    EXECUTE FUNCTION fn_audit_room_availability();

COMMIT;

\echo '04_triggers.sql: created db_audit_log, trg_listing_status_audit, trg_room_availability_audit'

-- UNINSTALL (only if you ever want to remove the triggers; keeps the app working):
--   DROP TRIGGER IF EXISTS trg_listing_status_audit ON boarding_houses;
--   DROP TRIGGER IF EXISTS trg_room_availability_audit ON listing_rooms;
--   DROP FUNCTION IF EXISTS fn_audit_listing_status();
--   DROP FUNCTION IF EXISTS fn_audit_room_availability();
--   DROP TABLE IF EXISTS db_audit_log;
