-- =============================================================================
-- BoardMap - 03_functions.sql : functions and a stored procedure
-- =============================================================================
-- These are database-side helpers for reports, the admin and the defense demo.
-- The FastAPI app does not call them, so adding them cannot change app behaviour.
--
--   fn_listing_starting_price(listing_id)        scalar SQL function
--   fn_owner_dashboard(owner_id)                 table-returning function
--   fn_search_public_listings(barangay, budget)  parameterized search (uses the view)
--   sp_set_listing_status(listing, admin, status, reason)
--                                                stored PROCEDURE: validates, updates the
--                                                listing and writes the moderation log in
--                                                one transaction
--
-- Safe to run more than once (CREATE OR REPLACE). Needs 02_views.sql first.
-- Run as the app role that owns the tables:
--   psql -U boardmap_test_reader -d boardmap_db -f 03_functions.sql
-- =============================================================================

\set ON_ERROR_STOP on
BEGIN;

-- Cheapest monthly price of a listing: the cheapest room if rooms have prices,
-- otherwise the listing's own price. STABLE = reads data, never writes it.
CREATE OR REPLACE FUNCTION fn_listing_starting_price(p_listing_id integer)
RETURNS numeric
LANGUAGE sql
STABLE
AS $$
    SELECT COALESCE(
        (SELECT MIN(r.monthly_price) FROM listing_rooms r WHERE r.boarding_house_id = p_listing_id),
        (SELECT bh.price FROM boarding_houses bh WHERE bh.id = p_listing_id)
    );
$$;

COMMENT ON FUNCTION fn_listing_starting_price(integer) IS
    'Cheapest monthly price of a listing (cheapest room, else the listing price).';

-- Everything an owner needs on one screen: each listing with status, rooms left
-- and unread inquiries. Returns a table, so it can be used like one:
--   SELECT * FROM fn_owner_dashboard(2);
CREATE OR REPLACE FUNCTION fn_owner_dashboard(p_owner_id integer)
RETURNS TABLE (
    listing_id       integer,
    listing_name     varchar,
    status           varchar,
    starting_price   numeric,
    units_available  bigint,
    unread_inquiries bigint
)
LANGUAGE sql
STABLE
AS $$
    SELECT bh.id,
           bh.name,
           bh.status,
           fn_listing_starting_price(bh.id),
           COALESCE((SELECT SUM(r.available_units) FROM listing_rooms r WHERE r.boarding_house_id = bh.id),
                    bh.available_rooms),
           (SELECT COUNT(*) FROM inquiries i WHERE i.boarding_house_id = bh.id AND i.owner_unread)
    FROM boarding_houses bh
    WHERE bh.owner_id = p_owner_id
    ORDER BY bh.created_at DESC;
$$;

COMMENT ON FUNCTION fn_owner_dashboard(integer) IS
    'Owner dashboard: listings with status, starting price, units available and unread inquiries.';

-- Parameterized search over public listings. The barangay and budget are passed as
-- parameters, never glued into the SQL text, so input like  x'' OR 1=1 --  is just
-- a barangay name that matches nothing (no SQL injection).
--   SELECT * FROM fn_search_public_listings('Poblacion', 3000);
CREATE OR REPLACE FUNCTION fn_search_public_listings(p_barangay text, p_max_price numeric)
RETURNS TABLE (
    listing_id      integer,
    name            varchar,
    barangay        varchar,
    starting_price  numeric,
    units_available bigint
)
LANGUAGE sql
STABLE
AS $$
    SELECT v.listing_id, v.name, v.barangay, v.starting_price, v.units_available
    FROM v_public_listings v
    WHERE (p_barangay IS NULL OR v.barangay ILIKE p_barangay)
      AND (p_max_price IS NULL OR v.starting_price <= p_max_price)
    ORDER BY v.starting_price NULLS LAST, v.name;
$$;

COMMENT ON FUNCTION fn_search_public_listings(text, numeric) IS
    'Public listings filtered by barangay and maximum monthly price (parameterized).';

-- Stored procedure: an administrator changes a listing's status.
-- Steps run as ONE transaction: if any check fails, nothing is changed.
--   1. the moderator must exist and be an admin
--   2. the status must be one of the allowed values
--   3. update the listing (approved_at / rejection_reason)
--   4. write the audit row in listing_moderation_events
--   CALL sp_set_listing_status(5, 1, 'Approved', NULL);
-- Note: the web app does the same through its API (plus notifications); this
-- procedure shows the same business rule enforced inside the database.
CREATE OR REPLACE PROCEDURE sp_set_listing_status(
    p_listing_id integer,
    p_admin_id   integer,
    p_new_status varchar,
    p_reason     text DEFAULT NULL
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_role       varchar;
    v_old_status varchar;
BEGIN
    SELECT role INTO v_role FROM users WHERE id = p_admin_id;
    IF v_role IS DISTINCT FROM 'admin' THEN
        RAISE EXCEPTION 'User % is not an administrator', p_admin_id USING ERRCODE = 'insufficient_privilege';
    END IF;

    IF p_new_status NOT IN ('Pending', 'Approved', 'Rejected', 'Suspended', 'Unavailable') THEN
        RAISE EXCEPTION 'Invalid listing status: %', p_new_status USING ERRCODE = 'check_violation';
    END IF;

    IF p_new_status IN ('Rejected', 'Suspended') AND COALESCE(btrim(p_reason), '') = '' THEN
        RAISE EXCEPTION 'A reason is required to % a listing', lower(p_new_status) USING ERRCODE = 'check_violation';
    END IF;

    -- FOR UPDATE locks the row so two admins cannot change it at the same moment.
    SELECT status INTO v_old_status FROM boarding_houses WHERE id = p_listing_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Listing % does not exist', p_listing_id USING ERRCODE = 'no_data_found';
    END IF;

    UPDATE boarding_houses
    SET status           = p_new_status,
        rejection_reason = CASE WHEN p_new_status IN ('Rejected', 'Suspended') THEN p_reason END,
        approved_at      = CASE WHEN p_new_status = 'Approved' THEN now() ELSE approved_at END,
        updated_at       = now()
    WHERE id = p_listing_id;

    INSERT INTO listing_moderation_events (boarding_house_id, moderator_id, previous_status, status, reason, created_at)
    VALUES (p_listing_id, p_admin_id, v_old_status, p_new_status, p_reason, now());
END;
$$;

COMMENT ON PROCEDURE sp_set_listing_status(integer, integer, varchar, text) IS
    'Admin changes a listing status; validates role and status, updates the listing and logs the event atomically.';

COMMIT;

\echo '03_functions.sql: created fn_listing_starting_price, fn_owner_dashboard, fn_search_public_listings, sp_set_listing_status'
