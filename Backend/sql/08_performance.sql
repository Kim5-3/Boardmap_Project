-- =============================================================================
-- BoardMap - 08_performance.sql : indexes, EXPLAIN ANALYZE and maintenance
-- =============================================================================
--   Part A  EXPLAIN ANALYZE of real BoardMap queries on the real tables.
--   Part B  Before/after an index on a TEMPORARY table with 200,000 generated rows.
--           With only ~14 real listings PostgreSQL correctly prefers a sequential
--           scan (reading 1 page is cheaper than using an index), so the benefit is
--           shown at realistic city scale. TEMP tables vanish when the session ends:
--           nothing is added to the real database.
--   Part C  Index usage and table health (dead rows, last vacuum/analyze).
--
-- Read-only for the real tables. Run as the app role:
--   psql -U boardmap_test_reader -d boardmap_db -f 08_performance.sql
-- =============================================================================

\set ON_ERROR_STOP on
\pset border 2

\echo '\n=== Indexes that exist on the main tables ==='
SELECT tablename, indexname, indexdef
FROM pg_indexes
WHERE schemaname = 'public'
  AND tablename IN ('boarding_houses', 'listing_rooms', 'listing_features', 'notifications', 'inquiries', 'favorites')
ORDER BY tablename, indexname;

-- ---------------------------------------------------------------------------
\echo '\n=== Part A1: public listings in one barangay (filter on indexed status/barangay) ==='
EXPLAIN (ANALYZE, BUFFERS)
SELECT id, name, price
FROM boarding_houses
WHERE status = 'Approved' AND barangay = 'Poblacion'
ORDER BY price;

\echo '\n=== Part A2: a user''s newest notifications (composite index recipient_id, created_at) ==='
EXPLAIN (ANALYZE, BUFFERS)
SELECT id, title, created_at
FROM notifications
WHERE recipient_id = 1
ORDER BY created_at DESC
LIMIT 20;

\echo '\n=== Part A3: amenity filter (composite index category, value) ==='
EXPLAIN (ANALYZE, BUFFERS)
SELECT DISTINCT boarding_house_id
FROM listing_features
WHERE category = 'amenity' AND value = 'Wi-Fi';

-- ---------------------------------------------------------------------------
\echo '\n=== Part B: 200,000 generated listings in a TEMP table ==='
CREATE TEMP TABLE perf_listings AS
SELECT g AS id,
       (ARRAY['Poblacion 1','Poblacion 2','La Union','Mabini','Comagascas','Sanghan','Bayabas','Calamba'])[1 + g % 8] AS barangay,
       (ARRAY['Approved','Pending','Rejected','Approved','Approved'])[1 + g % 5]                                    AS status,
       (1500 + (g * 37) % 6500)::numeric(10,2)                                                                     AS price
FROM generate_series(1, 200000) AS g;
ANALYZE perf_listings;

\echo '\n--- BEFORE index: expect "Seq Scan" over all 200,000 rows ---'
EXPLAIN (ANALYZE, BUFFERS)
SELECT id, price FROM perf_listings
WHERE barangay = 'Mabini' AND status = 'Approved'
ORDER BY price
LIMIT 20;

CREATE INDEX ix_perf_barangay_status_price ON perf_listings (barangay, status, price);
ANALYZE perf_listings;

\echo '\n--- AFTER index: expect "Index Scan using ix_perf_barangay_status_price", far lower time ---'
EXPLAIN (ANALYZE, BUFFERS)
SELECT id, price FROM perf_listings
WHERE barangay = 'Mabini' AND status = 'Approved'
ORDER BY price
LIMIT 20;

\echo 'Why this index: the query filters on barangay and status and sorts by price. An index on'
\echo '(barangay, status, price) finds the matching rows already in price order, so PostgreSQL'
\echo 'reads only the first 20 entries instead of scanning and sorting every row.'

DROP TABLE perf_listings;

-- ---------------------------------------------------------------------------
\echo '\n=== Part C1: how often each index has been used since statistics were reset ==='
SELECT relname AS table_name, indexrelname AS index_name, idx_scan AS times_used
FROM pg_stat_user_indexes
WHERE schemaname = 'public'
ORDER BY idx_scan DESC, relname
LIMIT 15;

\echo '\n=== Part C2: table health (dead rows are cleaned by autovacuum) ==='
SELECT relname AS table_name, n_live_tup AS live_rows, n_dead_tup AS dead_rows,
       last_autovacuum, last_autoanalyze, last_analyze
FROM pg_stat_user_tables
WHERE schemaname = 'public'
ORDER BY n_live_tup DESC;

\echo '\nMaintenance: autovacuum is on by default. After a large import, run:  VACUUM (ANALYZE);'
\echo '08_performance.sql: done (the temporary table was dropped; real tables unchanged).'
