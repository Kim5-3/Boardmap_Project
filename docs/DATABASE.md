# BoardMap database documentation (IT 108)

PostgreSQL 18 · 13 tables · 141 columns · 24 foreign keys · Alembic revision `0007_structured_listings`.
The data dictionary below is generated from the live database, so types and keys match it exactly.

SQL scripts live in [`Backend/sql/`](../Backend/sql/README.md): full schema, views, functions,
triggers, queries, security, transactions, performance and backup/restore.

## 1. Entity-relationship diagram

GitHub draws this diagram automatically. For a picture with every column, open pgAdmin, right-click
`boardmap_db` › **ERD For Database**, and export it as PNG.

```mermaid
erDiagram
    users ||--o{ boarding_houses : owns
    boarding_houses ||--o{ listing_rooms : offers
    boarding_houses ||--o{ listing_features : has
    boarding_houses ||--o{ house_images : shows
    users ||--o{ house_images : uploads
    users ||--o{ favorites : saves
    boarding_houses ||--o{ favorites : "saved in"
    users ||--o{ inquiries : sends
    boarding_houses ||--o{ inquiries : receives
    listing_rooms |o--o{ inquiries : "asked about"
    inquiries ||--o{ inquiry_messages : contains
    users ||--o{ inquiry_messages : writes
    boarding_houses ||--o{ listing_moderation_events : "moderated in"
    users ||--o{ listing_moderation_events : moderates
    users ||--o{ issue_reports : files
    boarding_houses |o--o{ issue_reports : "reported in"
    issue_reports ||--o{ issue_report_messages : contains
    users ||--o{ issue_report_messages : writes
    issue_reports ||--o{ issue_report_history : tracks
    users ||--o{ issue_report_history : changes
    users ||--o{ notifications : receives
    issue_reports |o--o{ notifications : about
    boarding_houses |o--o{ notifications : about
    inquiries |o--o{ notifications : about

    users {
        int id PK
        varchar username UK
        varchar email UK
        varchar password_hash
        varchar role
    }
    boarding_houses {
        int id PK
        int owner_id FK
        varchar name
        varchar barangay
        varchar status
        numeric price
        json pending_changes
    }
    listing_rooms {
        int id PK
        int boarding_house_id FK
        varchar room_type
        int total_units
        int available_units
        numeric monthly_price
    }
    listing_features {
        int id PK
        int boarding_house_id FK
        varchar category
        varchar value
    }
    house_images {
        int id PK
        int boarding_house_id FK
        int uploaded_by FK
        varchar relative_path UK
    }
    favorites {
        int id PK
        int user_id FK
        int boarding_house_id FK
    }
    inquiries {
        int id PK
        int boarding_house_id FK
        int renter_id FK
        int room_id FK
        varchar status
    }
    inquiry_messages {
        int id PK
        int inquiry_id FK
        int sender_id FK
    }
    listing_moderation_events {
        int id PK
        int boarding_house_id FK
        int moderator_id FK
        varchar status
    }
    issue_reports {
        int id PK
        varchar reference_number UK
        int user_id FK
        int boarding_house_id FK
        varchar status
    }
    issue_report_messages {
        int id PK
        int report_id FK
        int sender_id FK
    }
    issue_report_history {
        int id PK
        int report_id FK
        int changed_by FK
        varchar new_status
    }
    notifications {
        int id PK
        int recipient_id FK
        int report_id FK
        int boarding_house_id FK
        int inquiry_id FK
    }
```

Reading the notation: `||--o{` = one to many (a user owns zero or more listings);
`|o--o{` = optional one to many (an inquiry may be about one room type, or none).

## 2. Data dictionary

PK = primary key, FK = foreign key (with its ON DELETE rule), UQ = unique, index = has an index.
Every table also has `id` (PK) and timestamps in UTC.

### users

Every account. `role` decides what the person can do: renter, owner or admin.

| Column | Type | Null | Key | Description |
| --- | --- | --- | --- | --- |
| id | integer | no | PK | Surrogate primary key (auto-increment). |
| full_name | varchar(120) | no |  | Person's display name. |
| username | varchar(40) | no | index | Unique login name. |
| email | varchar(254) | no | index | Unique email; can also be used to log in. |
| password_hash | varchar(255) | no |  | Argon2 hash of the password. The password itself is never stored. |
| role | varchar(16) | no |  | renter, owner or admin. |
| created_at | timestamptz | no |  | When the row was created (UTC). |
| contact_number | varchar(32) | yes |  | Optional phone number. |
| profile_photo_path | varchar(300) | yes |  | Path of the profile photo file, if uploaded. |

### boarding_houses

One listing (boarding house, dormitory, apartment...). Owned by a user with role owner.

| Column | Type | Null | Key | Description |
| --- | --- | --- | --- | --- |
| id | integer | no | PK | Surrogate primary key (auto-increment). |
| owner_id | integer | no | FK -> users (CASCADE) | Owner account of the listing. |
| name | varchar(160) | no | index | Listing name shown to renters. |
| location | varchar(240) | no | index | Street / purok address text. |
| description | text | no |  | Free-text description. |
| price | numeric(10,2) | no |  | Lowest monthly price (kept equal to the cheapest room). |
| available_rooms | integer | no |  | Total free units (sum of the rooms' available units). |
| room_type | varchar(40) | no |  | Legacy single room type (before listing_rooms existed). |
| amenities | text | no |  | Legacy comma-separated amenities (new data uses listing_features). |
| rules | text | no |  | Legacy house rules text (new data uses listing_features). |
| curfew_details | text | no |  | Curfew rules text. |
| safety_features | text | no |  | Legacy safety text (new data uses listing_features). |
| utility_details | text | no |  | Legacy utilities text (new data uses listing_features). |
| gender_policy | varchar(100) | no |  | Who may stay: Male Only, Female Only, Mixed... |
| deposit_terms | text | no |  | Deposit and advance terms as text. |
| campus_distance_km | numeric(8,2) | yes |  | Owner-reported distance to campus in km. |
| status | varchar(20) | no | index | Draft, Pending, Approved, Rejected, Suspended or Unavailable. |
| latitude | numeric(10,7) | yes |  | Map latitude (WGS84). |
| longitude | numeric(10,7) | yes |  | Map longitude (WGS84). |
| created_at | timestamptz | no |  | When the row was created (UTC). |
| rejection_reason | text | yes |  | Admin's reason when Rejected or Suspended. |
| property_type | varchar(60) | no |  | Boarding House, Dormitory, Apartment, Bedspace... |
| management_type | varchar(60) | no |  | Owner-managed, caretaker... |
| barangay | varchar(80) | no | index | Barangay of Cabadbaran City (used for filtering). |
| landmark | varchar(200) | no |  | Nearby landmark to help renters find it. |
| contact_person | varchar(120) | no |  | Contact name for renters. |
| contact_number | varchar(32) | no |  | Contact phone for renters. |
| contact_email | varchar(254) | no |  | Contact email for renters. |
| weekly_rent | numeric(10,2) | yes |  | Optional weekly rate. |
| daily_rent | numeric(10,2) | yes |  | Optional daily rate. |
| security_deposit | numeric(10,2) | yes |  | Security deposit amount. |
| advance_payment | numeric(10,2) | yes |  | Advance payment amount. |
| other_charges | text | no |  | Other fees as text. |
| search_text | text | no |  | Derived: normalized text of the listing for fast search (rebuilt on save). |
| type_keys | varchar(400) | no |  | Derived: canonical room-type keys for search (rebuilt on save). |
| pending_changes | json | yes |  | JSON of an owner's edits waiting for admin review. |
| pending_changes_submitted_at | timestamptz | yes |  | When the pending edits were submitted. |
| approved_at | timestamptz | yes |  | When an admin last approved the listing. |
| updated_at | timestamptz | yes |  | When the row was last changed (UTC). |
| availability_confirmed_at | timestamptz | yes |  | When the owner last confirmed availability. |

### listing_rooms

Room types offered by a listing, each with its own units, price and availability.

| Column | Type | Null | Key | Description |
| --- | --- | --- | --- | --- |
| id | integer | no | PK | Surrogate primary key (auto-increment). |
| boarding_house_id | integer | no | FK -> boarding_houses (CASCADE) | Listing this room type belongs to. |
| room_type | varchar(60) | no |  | Room type name, e.g. Private Room, Dormitory Bed. |
| unit | varchar(10) | no |  | Whether units are rooms or beds. |
| total_units | integer | yes |  | How many units exist (optional). |
| available_units | integer | no |  | Free units now. CHECK: >= 0 and <= total_units. |
| max_occupants | integer | yes |  | Maximum people per unit. |
| monthly_price | numeric(10,2) | yes |  | Monthly price per unit. |
| bed_arrangement | varchar(120) | no |  | e.g. Double-deck beds. |
| bathroom_arrangement | varchar(120) | no |  | e.g. Shared Bathroom. |
| availability_status | varchar(20) | no |  | Available, Limited, Full or Not Available. |
| sort_order | integer | no |  | Display order. |

### listing_features

Amenities, utilities, rules and safety features of a listing, one row per feature.

| Column | Type | Null | Key | Description |
| --- | --- | --- | --- | --- |
| id | integer | no | PK | Surrogate primary key (auto-increment). |
| boarding_house_id | integer | no | FK -> boarding_houses (CASCADE) | Listing the feature belongs to. |
| category | varchar(20) | no | UQ | amenity, bathroom, utility, safety, rule or accessibility. |
| value | varchar(80) | no | UQ | Feature name, e.g. Wi-Fi. UNIQUE per listing and category. |
| details | varchar(300) | no |  | Extra details, e.g. 'Submeter, PHP 15/kWh'. |
| amount | numeric(10,2) | yes |  | Optional amount in PHP. |
| is_custom | boolean | no |  | True if typed by the owner instead of chosen from the list. |

### house_images

Photos of a listing. The file is on disk; the row stores its path and order.

| Column | Type | Null | Key | Description |
| --- | --- | --- | --- | --- |
| id | integer | no | PK | Surrogate primary key (auto-increment). |
| boarding_house_id | integer | no | FK -> boarding_houses (CASCADE) | Listing the photo belongs to. |
| uploaded_by | integer | no | FK -> users (CASCADE) | User who uploaded it. |
| relative_path | varchar(300) | no | UQ | File path under uploads/ (unique). |
| content_type | varchar(40) | no |  | MIME type, e.g. image/jpeg. |
| created_at | timestamptz | no |  | When the row was created (UTC). |
| sort_order | integer | no |  | Display order; 0 is the cover photo. |
| kind | varchar(20) | no |  | property or room photo. |
| caption | varchar(120) | no |  | Short caption. |
| approved | boolean | no |  | False while a photo added to a live listing waits for review. |

### favorites

Listings a renter saved. One row per (renter, listing) pair.

| Column | Type | Null | Key | Description |
| --- | --- | --- | --- | --- |
| id | integer | no | PK | Surrogate primary key (auto-increment). |
| user_id | integer | no | FK -> users (CASCADE) | Renter who saved the listing. |
| boarding_house_id | integer | no | FK -> boarding_houses (CASCADE) | Saved listing. UNIQUE together with user_id. |
| created_at | timestamptz | no |  | When the row was created (UTC). |

### inquiries

A renter's question to an owner about a listing (and optionally one room type).

| Column | Type | Null | Key | Description |
| --- | --- | --- | --- | --- |
| id | integer | no | PK | Surrogate primary key (auto-increment). |
| boarding_house_id | integer | no | FK -> boarding_houses (CASCADE) | Listing asked about. |
| renter_id | integer | no | FK -> users (CASCADE) | Renter who asked. |
| message | text | no |  | First message of the inquiry. |
| response | text | yes |  | Legacy single owner reply (new replies use inquiry_messages). |
| status | varchar(16) | no | index | open, answered, accepted, declined, closed, cancelled. |
| created_at | timestamptz | no |  | When the row was created (UTC). |
| updated_at | timestamptz | no |  | When the row was last changed (UTC). |
| room_id | integer | yes | FK -> listing_rooms (SET NULL) | Room type asked about (SET NULL if the room is removed). |
| room_type | varchar(60) | no |  | Copy of the room type name, kept if the room is removed. |
| owner_unread | boolean | no | index | True until the owner opens it. |
| renter_unread | boolean | no |  | True when the owner replied and the renter has not read it. |

### inquiry_messages

The back-and-forth messages inside one inquiry.

| Column | Type | Null | Key | Description |
| --- | --- | --- | --- | --- |
| id | integer | no | PK | Surrogate primary key (auto-increment). |
| inquiry_id | integer | no | FK -> inquiries (CASCADE) | Inquiry this message belongs to. |
| sender_id | integer | no | FK -> users (CASCADE) | Renter or owner who wrote it. |
| message | text | no |  | Message text. |
| created_at | timestamptz | no |  | When the row was created (UTC). |

### listing_moderation_events

Audit log of admin decisions on listings (approve, reject, suspend...).

| Column | Type | Null | Key | Description |
| --- | --- | --- | --- | --- |
| id | integer | no | PK | Surrogate primary key (auto-increment). |
| boarding_house_id | integer | no | FK -> boarding_houses (CASCADE) | Listing that was moderated. |
| moderator_id | integer | no | FK -> users (RESTRICT) | Admin who acted (RESTRICT: history is kept). |
| previous_status | varchar(20) | no |  | Status before. |
| status | varchar(20) | no |  | Status after. |
| reason | text | yes |  | Admin's reason, if any. |
| created_at | timestamptz | no |  | When the row was created (UTC). |

### issue_reports

Problems reported by users (bug, scam, wrong listing info...).

| Column | Type | Null | Key | Description |
| --- | --- | --- | --- | --- |
| id | integer | no | PK | Surrogate primary key (auto-increment). |
| reference_number | varchar(24) | no | UQ | Unique human-readable code given to the reporter. |
| user_id | integer | no | FK -> users (RESTRICT) | Reporter (RESTRICT: reports are kept). |
| category | varchar(60) | no | index | Kind of problem. |
| subject | varchar(100) | no |  | Short title. |
| description | text | no |  | Full description. |
| attachment_path | varchar(300) | yes |  | Private file path of the attachment (never public). |
| attachment_filename | varchar(160) | yes |  | Original file name of the attachment. |
| status | varchar(20) | no | index | CHECK: Pending, Under Review, Resolved or Rejected. |
| created_at | timestamptz | no | index | When the row was created (UTC). |
| updated_at | timestamptz | no |  | When the row was last changed (UTC). |
| resolved_at | timestamptz | yes |  | When it was resolved. |
| boarding_house_id | integer | yes | FK -> boarding_houses (SET NULL) | Listing the report is about, if any (SET NULL if deleted). |

### issue_report_messages

Replies between the reporter and the admins on a report.

| Column | Type | Null | Key | Description |
| --- | --- | --- | --- | --- |
| id | integer | no | PK | Surrogate primary key (auto-increment). |
| report_id | integer | no | FK -> issue_reports (CASCADE) | Report this reply belongs to. |
| sender_id | integer | no | FK -> users (RESTRICT) | Reporter or admin who wrote it. |
| message | text | no |  | Reply text. |
| created_at | timestamptz | no | index | When the row was created (UTC). |

### issue_report_history

Status changes of a report, with who changed it and why.

| Column | Type | Null | Key | Description |
| --- | --- | --- | --- | --- |
| id | integer | no | PK | Surrogate primary key (auto-increment). |
| report_id | integer | no | FK -> issue_reports (CASCADE) | Report whose status changed. |
| changed_by | integer | no | FK -> users (RESTRICT) | Admin who changed it. |
| previous_status | varchar(20) | yes |  | Status before (empty for a new report). |
| new_status | varchar(20) | no |  | Status after. |
| remarks | text | yes |  | Admin remarks. |
| created_at | timestamptz | no | index | When the row was created (UTC). |

### notifications

In-app alerts for one recipient, linked to the report, listing or inquiry they are about.

| Column | Type | Null | Key | Description |
| --- | --- | --- | --- | --- |
| id | integer | no | PK | Surrogate primary key (auto-increment). |
| recipient_id | integer | no | FK -> users (CASCADE) | User who receives the alert. |
| title | varchar(120) | no |  | Short title. |
| message | varchar(500) | no |  | Alert text. |
| report_id | integer | yes | FK -> issue_reports (CASCADE) | Related issue report, if any. |
| read_at | timestamptz | yes |  | When the recipient read it (empty = unread). |
| created_at | timestamptz | no | index | When the row was created (UTC). |
| category | varchar(30) | no |  | report, inquiry, listing_status, listing_review or listing_changes. |
| boarding_house_id | integer | yes | FK -> boarding_houses (CASCADE) | Related listing, if any. |
| inquiry_id | integer | yes | FK -> inquiries (CASCADE) | Related inquiry, if any. |

Objects added by `Backend/sql/` (not used by the app itself):

| Object | Kind | Purpose |
| --- | --- | --- |
| v_public_listings | view | Renter-visible listings with owner, starting price, availability, photos, saves |
| v_owner_inquiry_summary | view | Inquiry counts per listing for owners |
| v_issue_report_summary | view | Reports per status and average hours to resolve |
| fn_listing_starting_price | function | Cheapest monthly price of a listing |
| fn_owner_dashboard | function | One owner's listings with status, units and unread inquiries |
| fn_search_public_listings | function | Parameterized search by barangay and budget |
| sp_set_listing_status | procedure | Admin status change + moderation log in one transaction |
| db_audit_log | table | History written by the two audit triggers |
| trg_listing_status_audit | trigger | Logs every listing status change |
| trg_room_availability_audit | trigger | Logs every change of a room's available units |

## 3. Normalization

**First normal form (1NF)**: every column holds one value. Lists that used to be comma-separated text
(amenities, rules, room types) now live in their own rows: `listing_features` (one row per feature)
and `listing_rooms` (one row per room type).

**Second normal form (2NF)**: every table has a single-column surrogate key (`id`), so no column can
depend on only part of a key. Where a pair must be unique, a UNIQUE constraint enforces it
(`favorites (user_id, boarding_house_id)`, `listing_features (boarding_house_id, category, value)`).

**Third normal form (3NF)**: non-key columns describe only their own row. Facts about a person live in
`users` and are reached through foreign keys; listings do not copy the owner's name or email, and
inquiries do not copy the listing's name.

**Deliberate exceptions (controlled denormalization)**, each with a reason:

| Column | Why it is kept |
| --- | --- |
| boarding_houses.price, available_rooms | Summary of `listing_rooms` (cheapest price, total free units) so list pages and sorting need no join. The API recalculates them on every room change. |
| boarding_houses.search_text, type_keys | Pre-computed search text, rebuilt on every save, so search does not join four tables per request. |
| boarding_houses.amenities, rules, room_type, safety_features, utility_details | Legacy columns from before migration 0007. Kept so no old data is lost; new data goes to `listing_features` / `listing_rooms`. |
| boarding_houses.pending_changes (JSON) | An owner's edits to an approved listing wait here for admin review. The shape varies by edit, and the data is temporary, so JSON fits. |
| inquiries.room_type | Copy of the room name so the conversation still says which room it was about if the room is deleted (`room_id` becomes NULL). |

## 4. Integrity rules

- **NOT NULL** on every required column (names, prices, statuses, timestamps).
- **UNIQUE**: `users.username`, `users.email`, `house_images.relative_path`,
  `issue_reports.reference_number`, `favorites (user_id, boarding_house_id)`,
  `listing_features (boarding_house_id, category, value)`.
- **CHECK**: `issue_reports.status IN ('Pending','Under Review','Resolved','Rejected')`,
  `listing_rooms.available_units >= 0`, `available_units <= total_units`.
- **Foreign keys** (24) with a deliberate ON DELETE rule:
  - CASCADE where the child means nothing without the parent (rooms, photos, favorites, messages).
  - RESTRICT where history must survive (`listing_moderation_events.moderator_id`,
    `issue_reports.user_id`, `issue_report_history.changed_by`, `issue_report_messages.sender_id`).
  - SET NULL where the child should survive with less detail (`inquiries.room_id`,
    `issue_reports.boarding_house_id`).
- **Transactions**: the API commits each request as one transaction and calls `rollback()` on any
  constraint error (e.g. duplicate email returns 409). See `Backend/sql/07_transactions.sql`.

## 5. Security

| Measure | Where |
| --- | --- |
| Passwords stored only as Argon2 hashes | `Backend/app/security.py` |
| Every query uses bound parameters (SQLAlchemy); no string-built SQL | `Backend/app/main.py` |
| Input validated by Pydantic before it reaches the database | `Backend/app/schemas.py` |
| Database credentials only in `Backend/.env` (not in Git, not in the app) | `.gitignore` |
| Least-privilege roles with GRANT/REVOKE and column-level access | `Backend/sql/06_security.sql` |
| Admin procedure EXECUTE revoked from PUBLIC | `Backend/sql/06_security.sql` |
| Report attachments stored privately, never served from `/uploads` | `Backend/app/main.py` |

Roles: `boardmap_test_reader` is the app's login role and owns the tables (it keeps full read/write so
the app works). `boardmap_readonly` reads only the views and safe user columns, `boardmap_auditor` reads
only history tables, and `boardmap_admin_ops` may run the status procedure.
Known improvement: the app role's name says "test_reader" but it is the owner; in production it would
be renamed (e.g. `boardmap_app`) and table ownership given to a separate migration role.

## 6. Performance

Indexes exist on every foreign key, on `boarding_houses.status`, `barangay`, `name`, `location`, and
composite indexes that match real queries: `notifications (recipient_id, created_at)`,
`listing_features (category, value)`, `issue_reports (status, created_at)`,
`issue_report_messages (report_id, created_at)`, `inquiry_messages (inquiry_id, created_at)`.

Measured with `Backend/sql/08_performance.sql` (200,000 generated rows, PostgreSQL 18):

| Query: barangay + status filter, sorted by price, first 20 rows | Plan | Execution time |
| --- | --- | --- |
| Before index | Seq Scan over 200,000 rows + sort | 51.5 ms |
| After index `(barangay, status, price)` | Index Scan, reads 20 rows | 0.35 ms |

On the real tables (about 17 listings) PostgreSQL chooses a sequential scan even when an index exists:
reading one 8 KB page is cheaper than reading an index first. Indexes pay off as data grows.

## 7. Backup, recovery and maintenance

| Item | Plan |
| --- | --- |
| Tool | `Backend/sql/backup_restore.ps1` (pg_dump custom format + zip of `uploads/` and `private_reports/`) |
| Frequency | Daily, and before every migration or demo |
| Retention | Keep the last 7 daily backups and 4 weekly ones |
| Storage | `Backend/backups/` (excluded from Git) plus one copy off the laptop (USB or cloud drive) |
| Verification | The script restores the newest backup into `boardmap_restore_test` and compares row counts of all 13 tables |
| Recovery | Stop the backend, `createdb` a fresh database, `pg_restore` the newest dump, restore the files zip, point `DATABASE_URL` at it, start the backend |
| Maintenance | Autovacuum is on; run `VACUUM (ANALYZE);` after large imports; check `08_performance.sql` part C for dead rows and unused indexes |

Recovery point: at most one day of data. Recovery time: a few minutes for a database of this size.
