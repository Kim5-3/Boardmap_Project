-- =============================================================================
-- BoardMap - 09_present_sql_features.sql : guided demo for the rubric row
--   "SQL and Advanced Database Implementation" (15 points)
-- =============================================================================
-- One script, in the rubric's order: table creation -> data manipulation -> joins ->
-- subqueries -> CTE -> view -> function -> procedure -> trigger.
-- Every section prints a "SAY:" line (what to tell the panel), then runs the SQL.
--
-- SAFE: every statement that changes data runs inside BEGIN ... ROLLBACK, so nothing is
-- saved. Run it as often as you like, even on the live database.
--
-- Run in psql (SQL Shell), NOT pgAdmin's Query Tool (it does not understand \echo):
--   cd C:\Users\MyPc\Documents\Boardmap\Backend
--   & 'C:\Program Files\PostgreSQL\18\bin\psql.exe' -U boardmap_test_reader -d boardmap_db -f sql/09_present_sql_features.sql
-- Tip: add  -v pause=1  to stop after each step and press Enter to continue.
-- Needs 02_views.sql, 03_functions.sql and 04_triggers.sql to be installed.
-- =============================================================================

\set ON_ERROR_STOP off
\pset border 2
\pset null '-'
\if :{?pause}
\else
\set pause 0
\endif

-- Pick real rows to demo with (an admin, an approved listing, its owner, one of its rooms).
SELECT id AS admin_id FROM users WHERE role = 'admin' ORDER BY id LIMIT 1 \gset
SELECT bh.id AS listing_id, bh.owner_id AS owner_id
FROM boarding_houses bh WHERE bh.status IN ('Approved', 'Active') ORDER BY bh.id LIMIT 1 \gset
SELECT id AS room_id FROM listing_rooms WHERE boarding_house_id = :listing_id ORDER BY id LIMIT 1 \gset

\echo ''
\echo '############################################################################'
\echo ' SQL and Advanced Database Implementation - BoardMap'
\echo '############################################################################'

-- ---------------------------------------------------------------------------
\echo ''
\echo '=== STEP 1. TABLE CREATION =================================================='
\echo 'SAY: "Our schema has 13 tables. 01_schema.sql rebuilds all of them with primary keys,'
\echo '      foreign keys, UNIQUE and CHECK constraints, so the database does not depend on Python."'

SELECT table_name,
       (SELECT COUNT(*) FROM information_schema.columns c WHERE c.table_name = t.table_name AND c.table_schema = 'public') AS columns
FROM information_schema.tables t
WHERE table_schema = 'public' AND table_type = 'BASE TABLE' AND table_name NOT IN ('alembic_version', 'db_audit_log')
ORDER BY table_name;
\echo 'SAY: "Example: a room can never have negative free units - the database itself refuses it:"'
SELECT conname AS constraint_name, pg_get_constraintdef(oid) AS rule
FROM pg_constraint WHERE conrelid = 'listing_rooms'::regclass AND contype = 'c';
\if :pause
\prompt 'Press Enter for the next step...' _
\endif

-- ---------------------------------------------------------------------------
\echo ''
\echo '=== STEP 2. DATA MANIPULATION (INSERT, UPDATE, DELETE) ======================'
\echo 'SAY: "An owner adds an amenity, edits it, then removes it. I run it in a transaction and'
\echo '      roll back at the end, so the real data is not changed."'
BEGIN;
INSERT INTO listing_features (boarding_house_id, category, value, details, is_custom)
VALUES (:listing_id, 'amenity', 'Demo Rooftop Garden', 'added during the defense', true)
RETURNING id, boarding_house_id, category, value;
UPDATE listing_features SET details = 'open 6 AM to 9 PM'
WHERE boarding_house_id = :listing_id AND value = 'Demo Rooftop Garden'
RETURNING id, value, details;
DELETE FROM listing_features
WHERE boarding_house_id = :listing_id AND value = 'Demo Rooftop Garden'
RETURNING id, value;
ROLLBACK;
\echo 'SAY: "ROLLBACK undid all three, so nothing was saved."'
\if :pause
\prompt 'Press Enter for the next step...' _
\endif

-- ---------------------------------------------------------------------------
\echo ''
\echo '=== STEP 3. JOINS =========================================================='
\echo 'SAY: "A listing page needs data from three tables: the listing, its owner and its rooms.'
\echo '      JOIN connects them through the foreign keys owner_id and boarding_house_id."'
SELECT bh.name AS listing, u.full_name AS owner, r.room_type, r.available_units, r.monthly_price
FROM boarding_houses bh
JOIN users u          ON u.id = bh.owner_id
JOIN listing_rooms r  ON r.boarding_house_id = bh.id
WHERE bh.status IN ('Approved', 'Active')
ORDER BY bh.name, r.monthly_price
LIMIT 8;
\if :pause
\prompt 'Press Enter for the next step...' _
\endif

-- ---------------------------------------------------------------------------
\echo ''
\echo '=== STEP 4. SUBQUERY ======================================================='
\echo 'SAY: "Budget renters ask: which places are cheaper than average? The inner query computes the'
\echo '      average, the outer query keeps listings below it."'
SELECT name, price
FROM boarding_houses
WHERE status IN ('Approved', 'Active')
  AND price < (SELECT AVG(price) FROM boarding_houses WHERE status IN ('Approved', 'Active'))
ORDER BY price
LIMIT 8;
\if :pause
\prompt 'Press Enter for the next step...' _
\endif

-- ---------------------------------------------------------------------------
\echo ''
\echo '=== STEP 5. CTE (WITH) ===================================================='
\echo 'SAY: "For the admin report we need free units per barangay. The CTE first builds the public'
\echo '      rooms, then the main query groups them. It reads top to bottom like steps."'
WITH public_rooms AS (
    SELECT bh.barangay, r.available_units
    FROM listing_rooms r
    JOIN boarding_houses bh ON bh.id = r.boarding_house_id
    WHERE bh.status IN ('Approved', 'Active')
)
SELECT COALESCE(NULLIF(barangay, ''), '(not set)') AS barangay,
       COUNT(*)             AS room_types,
       SUM(available_units) AS free_units
FROM public_rooms
GROUP BY barangay
ORDER BY free_units DESC;
\if :pause
\prompt 'Press Enter for the next step...' _
\endif

-- ---------------------------------------------------------------------------
\echo ''
\echo '=== STEP 6. VIEW =========================================================='
\echo 'SAY: "Renters must never see Pending, Rejected or Suspended listings. The view v_public_listings'
\echo '      keeps only Approved ones, so any report or read-only user that uses it is safe."'
SELECT (SELECT COUNT(*) FROM boarding_houses)  AS all_listings,
       (SELECT COUNT(*) FROM v_public_listings) AS visible_to_renters;
SELECT listing_id, name, starting_price, units_available, photo_count
FROM v_public_listings ORDER BY starting_price NULLS LAST LIMIT 5;
\if :pause
\prompt 'Press Enter for the next step...' _
\endif

-- ---------------------------------------------------------------------------
\echo ''
\echo '=== STEP 7. FUNCTION ======================================================'
\echo 'SAY: "fn_owner_dashboard returns everything an owner checks daily - status, starting price,'
\echo '      free units and unread inquiries - in one call, for any owner id."'
SELECT * FROM fn_owner_dashboard(:owner_id);
\if :pause
\prompt 'Press Enter for the next step...' _
\endif

-- ---------------------------------------------------------------------------
\echo ''
\echo '=== STEP 8. STORED PROCEDURE =============================================='
\echo 'SAY: "Changing a listing status must do two things together: update the listing AND write the'
\echo '      moderation log. sp_set_listing_status does both in one transaction and checks the rules."'
\if :{?admin_id}
BEGIN;
CALL sp_set_listing_status(:listing_id, :admin_id, 'Suspended', 'Defense demo');
SELECT id, name, status, rejection_reason FROM boarding_houses WHERE id = :listing_id;
SELECT boarding_house_id, previous_status, status, reason
FROM listing_moderation_events WHERE boarding_house_id = :listing_id ORDER BY id DESC LIMIT 1;
ROLLBACK;
\echo 'SAY: "Both changes happened together. I rolled back, so the listing is still:"'
SELECT id, name, status FROM boarding_houses WHERE id = :listing_id;
\echo 'SAY: "And it enforces the business rules - an invalid status is refused (expect 1 ERROR):"'
CALL sp_set_listing_status(:listing_id, :admin_id, 'Banana', NULL);
\else
\echo '(No admin account exists, so the procedure demo is skipped.)'
\endif
\if :pause
\prompt 'Press Enter for the next step...' _
\endif

-- ---------------------------------------------------------------------------
\echo ''
\echo '=== STEP 9. TRIGGER ======================================================='
\echo 'SAY: "Every change of free units must be recorded, even if someone edits the table directly.'
\echo '      The trigger writes the history row by itself - watch db_audit_log."'
\if :{?room_id}
BEGIN;
UPDATE listing_rooms
SET available_units = CASE WHEN available_units > 0 THEN available_units - 1 ELSE available_units + 1 END
WHERE id = :room_id;
SELECT table_name, row_id, column_name, old_value, new_value, changed_at
FROM db_audit_log ORDER BY id DESC LIMIT 1;
ROLLBACK;
\echo 'SAY: "I only ran an UPDATE; the trigger created the log row. Rolled back, so nothing changed."'
\else
\echo '(The demo listing has no rooms, so the trigger demo is skipped.)'
\endif

\echo ''
\echo '############################################################################'
\echo ' Done. Nothing was saved: every change ran inside BEGIN ... ROLLBACK.'
\echo '############################################################################'
