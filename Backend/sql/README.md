# BoardMap SQL scripts (IT 108)

Everything here is **additive and tested**: no script changes or deletes the app's tables or rows, and
the FastAPI app works the same before and after. Every script was run on a restored copy of the real
database, then the real API was exercised against that copy (29/29 workflow checks passed) and the
46 backend tests passed on PostgreSQL.

## Install once (before the defense)

From the `Backend` folder, with PostgreSQL running:

```powershell
powershell -ExecutionPolicy Bypass -File .\sql\apply_rubric_sql.ps1
```

It reads the app's connection from `Backend\.env`, asks you to confirm, runs `02`, `03`, `04` as the
app role, then asks for the **postgres** password and runs `06`. Running it again is safe.

Back up and prove the restore works:

```powershell
powershell -ExecutionPolicy Bypass -File .\sql\backup_restore.ps1
```

## During the defense

Open psql (`& 'C:\Program Files\PostgreSQL\18\bin\psql.exe' -U boardmap_test_reader -d boardmap_db`) and run:

| To show | Command in psql |
| --- | --- |
| **SQL and Advanced row, guided in rubric order (start here)** | `\i sql/09_present_sql_features.sql` |
| Joins, subqueries, CTE, window function, UNION ALL | `\i sql/05_queries.sql` |
| COMMIT, ROLLBACK, SAVEPOINT, constraints | `\i sql/07_transactions.sql` |
| Indexes and EXPLAIN ANALYZE before/after | `\i sql/08_performance.sql` |
| Roles, GRANT/REVOKE, denied access (run as **postgres**) | `\i sql/06_security.sql` |

Use forward slashes in `\i` paths, and start psql from the `Backend` folder. Red `ERROR` lines in 06 and
07 are expected; each one is labelled in the output (they prove access is denied or a constraint works).
`07_transactions.sql` puts the data back exactly as it was.

## Files

| File | Rubric criterion | What it contains | Changes data? |
| --- | --- | --- | --- |
| `01_schema.sql` | Database Design, SQL | Full DDL of all 13 tables: keys, constraints, indexes. Refuses to run on a database that already has the tables. | Only on a new empty database |
| `02_views.sql` | SQL and Advanced | 3 views: public listings, owner inquiry summary, report summary | Adds views |
| `03_functions.sql` | SQL and Advanced | 3 functions + procedure `sp_set_listing_status` | Adds functions |
| `04_triggers.sql` | SQL and Advanced | `db_audit_log` + 2 AFTER UPDATE audit triggers | Adds a table and triggers |
| `05_queries.sql` | SQL and Advanced | 9 example queries (all SELECT) | No |
| `06_security.sql` | Database Security | 3 least-privilege roles, column-level GRANT, REVOKE, denied-access and injection demos | Adds roles/privileges |
| `07_transactions.sql` | Integrity and Transactions | COMMIT, failed ROLLBACK, explicit ROLLBACK, SAVEPOINT, two-session locking guide | Restores itself |
| `08_performance.sql` | Query Performance | Index list, EXPLAIN ANALYZE, before/after index on a TEMP table, index usage, table health | No (temp table only) |
| `09_present_sql_features.sql` | SQL and Advanced | Guided 9-step demo in rubric order, with a "SAY:" line per step | No (everything rolled back) |
| `backup_restore.ps1` | Backup and Recovery | pg_dump + files zip, restore into `boardmap_restore_test`, row-count comparison | Creates backup files and a separate test database |
| `apply_rubric_sql.ps1` | | Installs 02, 03, 04, 06 in order | Adds objects |

Documentation (ERD, data dictionary, normalization, security, backup plan): [`docs/DATABASE.md`](../../docs/DATABASE.md).

## If something goes wrong

- **`psql.exe` not found**: PostgreSQL is installed elsewhere; edit `$PgBin` in `sql\_pg_common.ps1`.
- **Password prompt fails for postgres**: use the password you chose when installing PostgreSQL.
- **Remove the triggers** (the app keeps working without them): see the UNINSTALL block at the end of
  `04_triggers.sql`.
- **Backups are private**: `Backend/backups/` and `*.dump` are in `.gitignore` because they contain
  password hashes and personal data. Never upload them.
