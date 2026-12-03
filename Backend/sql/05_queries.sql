-- =============================================================================
-- BoardMap - 05_queries.sql : example queries for the defense (READ-ONLY)
-- =============================================================================
-- Every statement here is a SELECT. Nothing is changed, so it is safe to run on the
-- live database at any time. Each query answers a real question the system has.
--   psql -U boardmap_test_reader -d boardmap_db -f 05_queries.sql
-- Needs 02_views.sql and 03_functions.sql for the last section.
-- =============================================================================

\pset border 2
\pset null '-'

\echo '\n=== 1. INNER JOIN: approved listings with their owner ==='
SELECT bh.id, bh.name, bh.barangay, bh.status, u.full_name AS owner
FROM boarding_houses bh
JOIN users u ON u.id = bh.owner_id
WHERE bh.status IN ('Approved', 'Active')
ORDER BY bh.name;

\echo '\n=== 2. LEFT JOIN + GROUP BY: rooms per listing (listings with no rooms still appear) ==='
SELECT bh.id, bh.name, COUNT(r.id) AS room_types, COALESCE(SUM(r.available_units), 0) AS units_available
FROM boarding_houses bh
LEFT JOIN listing_rooms r ON r.boarding_house_id = bh.id
GROUP BY bh.id, bh.name
ORDER BY units_available DESC, bh.name;

\echo '\n=== 3. GROUP BY + HAVING: barangays with 2 or more public listings ==='
SELECT barangay, COUNT(*) AS listings, ROUND(AVG(price), 2) AS avg_listed_price
FROM boarding_houses
WHERE status IN ('Approved', 'Active') AND barangay <> ''
GROUP BY barangay
HAVING COUNT(*) >= 2
ORDER BY listings DESC;

\echo '\n=== 4. Subquery in WHERE: listings cheaper than the average public listing ==='
SELECT id, name, price
FROM boarding_houses
WHERE status IN ('Approved', 'Active')
  AND price < (SELECT AVG(price) FROM boarding_houses WHERE status IN ('Approved', 'Active'))
ORDER BY price;

\echo '\n=== 5. Correlated subquery + EXISTS: owners who have at least one unanswered inquiry ==='
SELECT u.id, u.full_name,
       (SELECT COUNT(*) FROM boarding_houses bh WHERE bh.owner_id = u.id) AS listings
FROM users u
WHERE u.role = 'owner'
  AND EXISTS (
      SELECT 1
      FROM inquiries i
      JOIN boarding_houses bh ON bh.id = i.boarding_house_id
      WHERE bh.owner_id = u.id AND i.owner_unread
  );

\echo '\n=== 6. CTE (WITH): amenity popularity among public listings ==='
WITH public_listings AS (
    SELECT id FROM boarding_houses WHERE status IN ('Approved', 'Active')
),
amenity_counts AS (
    SELECT f.value AS amenity, COUNT(DISTINCT f.boarding_house_id) AS listings
    FROM listing_features f
    JOIN public_listings p ON p.id = f.boarding_house_id
    WHERE f.category = 'amenity'
    GROUP BY f.value
)
SELECT amenity, listings,
       ROUND(100.0 * listings / NULLIF((SELECT COUNT(*) FROM public_listings), 0), 1) AS percent_of_listings
FROM amenity_counts
ORDER BY listings DESC, amenity
LIMIT 10;

\echo '\n=== 7. Window function: price rank of each listing inside its barangay ==='
SELECT barangay, name, price,
       RANK() OVER (PARTITION BY barangay ORDER BY price) AS price_rank_in_barangay
FROM boarding_houses
WHERE status IN ('Approved', 'Active') AND barangay <> ''
ORDER BY barangay, price_rank_in_barangay;

\echo '\n=== 8. UNION ALL: one activity timeline from two tables (same idea as the admin feed) ==='
SELECT 'listing' AS kind, e.created_at, bh.name AS subject, e.previous_status || ' -> ' || e.status AS change
FROM listing_moderation_events e
JOIN boarding_houses bh ON bh.id = e.boarding_house_id
UNION ALL
SELECT 'report', h.created_at, r.subject, COALESCE(h.previous_status, 'new') || ' -> ' || h.new_status
FROM issue_report_history h
JOIN issue_reports r ON r.id = h.report_id
ORDER BY created_at DESC
LIMIT 10;

\echo '\n=== 9. Using the views and functions from 02 and 03 ==='
SELECT listing_id, name, barangay, starting_price, units_available, photo_count, saved_count
FROM v_public_listings
ORDER BY starting_price NULLS LAST
LIMIT 10;

SELECT * FROM v_issue_report_summary ORDER BY status;

SELECT * FROM fn_search_public_listings(NULL, 5000) LIMIT 10;

\echo '\n05_queries.sql: done (read-only, nothing was changed)'
