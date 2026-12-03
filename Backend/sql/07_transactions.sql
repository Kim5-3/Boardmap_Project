-- =============================================================================
-- BoardMap - 07_transactions.sql : COMMIT, ROLLBACK, SAVEPOINT and constraints
-- =============================================================================
-- Story: a renter reserves one unit in a room, so available_units goes down by 1.
--
--   Demo 1  COMMIT    : the reservation is saved permanently (and the trigger logs it).
--   Demo 2  ROLLBACK  : a transaction breaks a CHECK constraint, so ALL of its steps
--                       are undone - including the step that had succeeded (atomicity).
--   Demo 3  ROLLBACK  : an explicit ROLLBACK cancels a mass delete of favorites.
--   Demo 4  SAVEPOINT : a duplicate favorite violates UNIQUE; only that step is undone.
--   Cleanup           : the unit reserved in Demo 1 is given back, so running this
--                       script leaves the data exactly as it was.
--
-- Run as the app role:  psql -U boardmap_test_reader -d boardmap_db -f 07_transactions.sql
-- Red ERROR lines in demos 2 and 4 are EXPECTED (they are the constraint doing its job).
-- =============================================================================

\set ON_ERROR_STOP off
\pset border 2

-- Pick a room that has at least one free unit.
SELECT id AS demo_room, available_units AS start_units
FROM listing_rooms WHERE available_units > 0 ORDER BY id LIMIT 1 \gset

\if :{?demo_room}
\else
    \echo 'No room with a free unit exists, so the demo cannot run. Add availability to a room first.'
    \quit
\endif

\echo '\nRoom used for the demo:' :demo_room ' starting units:' :start_units

-- ---------------------------------------------------------------------------
\echo '\n=== Demo 1: COMMIT - reserve one unit ==='
BEGIN;
UPDATE listing_rooms SET available_units = available_units - 1 WHERE id = :demo_room;
COMMIT;
SELECT id, available_units AS units_after_commit FROM listing_rooms WHERE id = :demo_room;
\echo 'Trigger evidence (latest audit row):'
SELECT table_name, row_id, old_value, new_value, changed_at
FROM db_audit_log WHERE table_name = 'listing_rooms' AND row_id = :demo_room
ORDER BY id DESC LIMIT 1;

-- ---------------------------------------------------------------------------
\echo '\n=== Demo 2: failed transaction is ROLLED BACK (expect 1 ERROR: check constraint) ==='
BEGIN;
UPDATE listing_rooms SET available_units = available_units - 1 WHERE id = :demo_room;  -- succeeds...
UPDATE listing_rooms SET available_units = -1 WHERE id = :demo_room;                    -- ...this violates CHECK
ROLLBACK;
SELECT id, available_units AS units_after_rollback FROM listing_rooms WHERE id = :demo_room;
\echo 'Same value as after Demo 1: the first UPDATE was undone too (atomicity).'

-- ---------------------------------------------------------------------------
\echo '\n=== Demo 3: explicit ROLLBACK cancels a mistake ==='
SELECT COUNT(*) AS favorites_before FROM favorites;
BEGIN;
DELETE FROM favorites;
SELECT COUNT(*) AS favorites_inside_transaction FROM favorites;
ROLLBACK;
SELECT COUNT(*) AS favorites_after_rollback FROM favorites;

-- ---------------------------------------------------------------------------
\echo '\n=== Demo 4: SAVEPOINT - a duplicate favorite violates UNIQUE (expect 1 ERROR if a favorite exists) ==='
BEGIN;
SAVEPOINT before_duplicate;
INSERT INTO favorites (user_id, boarding_house_id, created_at)
SELECT user_id, boarding_house_id, now() FROM favorites ORDER BY id LIMIT 1;
ROLLBACK TO SAVEPOINT before_duplicate;
SELECT COUNT(*) AS favorites_still_valid FROM favorites;
COMMIT;

-- ---------------------------------------------------------------------------
\echo '\n=== Cleanup: give back the unit reserved in Demo 1 (COMMIT) ==='
BEGIN;
UPDATE listing_rooms SET available_units = available_units + 1 WHERE id = :demo_room;
COMMIT;
SELECT id, available_units AS units_restored, :start_units AS original_units
FROM listing_rooms WHERE id = :demo_room;

-- ---------------------------------------------------------------------------
-- Conflicting operations (do this live with TWO psql windows):
--   Window A:  BEGIN;
--              SELECT available_units FROM listing_rooms WHERE id = <room> FOR UPDATE;
--   Window B:  UPDATE listing_rooms SET available_units = available_units - 1 WHERE id = <room>;
--              -- B WAITS: A holds a row lock.
--   Window A:  UPDATE listing_rooms SET available_units = available_units - 1 WHERE id = <room>;
--              COMMIT;            -- now B continues and subtracts from the NEW value
--   Result: two reservations, two units removed, no lost update. If only one unit was
--   left, B's UPDATE fails the CHECK (available_units >= 0) instead of overbooking.
--   Then give the units back:  UPDATE listing_rooms SET available_units = available_units + 2 WHERE id = <room>;
-- ---------------------------------------------------------------------------

\echo '\n07_transactions.sql: done. Data is back to its original state.'
