-- =============================================================================
-- BoardMap - 02_views.sql : reporting views
-- =============================================================================
-- Views are saved SELECT queries. They store no data and the FastAPI app does not
-- use them, so creating them cannot change how BoardMap behaves. They exist for:
--   * reports and the defense demo (one SELECT instead of a 4-table join),
--   * security: the read-only role in 06_security.sql may read these views but
--     not the raw tables (so it never sees password hashes or unapproved listings).
--
-- Safe to run more than once (each view is dropped and re-created).
-- Run as the app role that owns the tables:
--   psql -U boardmap_test_reader -d boardmap_db -f 02_views.sql
-- =============================================================================

\set ON_ERROR_STOP on
BEGIN;

-- -----------------------------------------------------------------------------
-- v_public_listings: what a renter can see. Only Approved (or legacy Active)
-- listings, with owner name, cheapest room price, rooms still available,
-- approved photo count and how many renters saved it.
-- Requirement: renters must never see Pending/Rejected/Suspended listings.
-- -----------------------------------------------------------------------------
DROP VIEW IF EXISTS v_public_listings;
CREATE VIEW v_public_listings AS
SELECT
    bh.id                                             AS listing_id,
    bh.name,
    bh.property_type,
    bh.barangay,
    bh.location,
    bh.gender_policy,
    u.full_name                                       AS owner_name,
    COALESCE(r.min_room_price, bh.price)              AS starting_price,
    COALESCE(r.units_available, bh.available_rooms)   AS units_available,
    COALESCE(img.photo_count, 0)                      AS photo_count,
    COALESCE(fav.saved_count, 0)                      AS saved_count,
    bh.latitude,
    bh.longitude,
    bh.approved_at
FROM boarding_houses bh
JOIN users u ON u.id = bh.owner_id
LEFT JOIN (
    SELECT boarding_house_id,
           MIN(monthly_price)   AS min_room_price,
           SUM(available_units) AS units_available
    FROM listing_rooms
    GROUP BY boarding_house_id
) r   ON r.boarding_house_id = bh.id
LEFT JOIN (
    SELECT boarding_house_id, COUNT(*) AS photo_count
    FROM house_images
    WHERE approved
    GROUP BY boarding_house_id
) img ON img.boarding_house_id = bh.id
LEFT JOIN (
    SELECT boarding_house_id, COUNT(*) AS saved_count
    FROM favorites
    GROUP BY boarding_house_id
) fav ON fav.boarding_house_id = bh.id
WHERE bh.status IN ('Approved', 'Active');

COMMENT ON VIEW v_public_listings IS
    'Renter-visible listings (Approved/Active) with owner, starting price, availability, photos and saves.';

-- -----------------------------------------------------------------------------
-- v_owner_inquiry_summary: one row per listing with its inquiry workload.
-- Requirement: owners see which listings have unanswered renter questions.
-- -----------------------------------------------------------------------------
DROP VIEW IF EXISTS v_owner_inquiry_summary;
CREATE VIEW v_owner_inquiry_summary AS
SELECT
    bh.owner_id,
    bh.id                                                        AS listing_id,
    bh.name                                                      AS listing_name,
    COUNT(i.id)                                                  AS total_inquiries,
    COUNT(i.id) FILTER (WHERE i.status IN ('open', 'answered', 'accepted')) AS active_inquiries,
    COUNT(i.id) FILTER (WHERE i.owner_unread)                    AS unread_for_owner,
    MAX(i.updated_at)                                            AS last_activity
FROM boarding_houses bh
LEFT JOIN inquiries i ON i.boarding_house_id = bh.id
GROUP BY bh.owner_id, bh.id, bh.name;

COMMENT ON VIEW v_owner_inquiry_summary IS
    'Per-listing inquiry counts for the owner dashboard: total, active and unread.';

-- -----------------------------------------------------------------------------
-- v_issue_report_summary: admin overview of issue reports by status.
-- Requirement: administrators track how many reports are open and how fast
-- they are resolved.
-- -----------------------------------------------------------------------------
DROP VIEW IF EXISTS v_issue_report_summary;
CREATE VIEW v_issue_report_summary AS
SELECT
    status,
    COUNT(*)                                                         AS reports,
    MIN(created_at)                                                  AS oldest_report,
    ROUND(AVG(EXTRACT(EPOCH FROM (resolved_at - created_at)) / 3600.0)::numeric, 1)
                                                                     AS avg_hours_to_resolve
FROM issue_reports
GROUP BY status;

COMMENT ON VIEW v_issue_report_summary IS
    'Issue reports per status with the average hours taken to resolve.';

COMMIT;

\echo '02_views.sql: created v_public_listings, v_owner_inquiry_summary, v_issue_report_summary'
