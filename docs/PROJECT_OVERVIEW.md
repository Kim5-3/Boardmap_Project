# BoardMap project overview (IT 110)

## 1. Problem statement

Students and workers who move to Cabadbaran City find boarding houses through word of mouth and
social-media posts. Those posts rarely show current prices, free rooms, photos or an exact location,
and nobody checks them. Owners have no simple way to advertise rooms or answer questions in one place.

**BoardMap** is a web and Android application where renters search admin-reviewed listings on a map,
compare prices and amenities, get recommendations and message owners; owners publish and update their
listings; and administrators review every listing before it becomes public.

## 2. Target users and roles

| Role | Who | Main functions |
| --- | --- | --- |
| Renter | Students and workers looking for a place | Search and filter, map view, recommendations, favorites, inquiries, issue reports |
| Owner | Boarding-house owners and caretakers | Create listings with rooms, features and photos; update availability; answer inquiries |
| Administrator | BoardMap staff | Approve, reject or suspend listings; review staged edits; handle issue reports; view activity and users |

## 3. Scope

**In scope**: accounts and roles; listing management with rooms, features and photos; admin
moderation with an audit trail; search with typo tolerance; filters (price, room type, barangay,
amenities, gender policy, distance); interactive map with satellite view; KNN recommendations;
favorites; inquiries with message threads; in-app notifications; issue reports with private
attachments; light and dark themes; responsive phone and desktop layouts; Android app with automatic
server discovery.

**Out of scope**: online payment and contracts, email or push notifications, owner identity
verification, reviews and ratings, multi-city coverage.

## 4. Architecture

```mermaid
flowchart LR
    A["Flutter app<br/>Web and Android"] -- "HTTP + JSON<br/>Bearer JWT" --> B["FastAPI backend<br/>65 REST endpoints"]
    B -- "JSON response" --> A
    B -- "SQLAlchemy<br/>bound parameters" --> C[("PostgreSQL<br/>13 tables")]
    B --> D["File storage<br/>uploads/, private_reports/"]
    E["Map tiles<br/>OpenStreetMap, Esri"] -.-> A
```

| Layer | Technology | Responsibility |
| --- | --- | --- |
| Presentation | Flutter (Dart), flutter_map | Screens, forms, map, validation feedback, connection status |
| API | FastAPI, Pydantic, PyJWT, pwdlib (Argon2) | REST endpoints, validation, authentication, role checks, rate limits |
| Business logic | `listing_service.py`, `recommendation_engine.py` (scikit-learn KNN) | Listing workflow, staged edits, search, recommendations |
| Data | SQLAlchemy 2.0, psycopg 3, Alembic, PostgreSQL 18 | Persistence, constraints, migrations, transactions |

## 5. Development methodology

BoardMap was built **iteratively and incrementally**: each increment added a working slice from the
database to the screen (a migration, its API endpoints, its Flutter screens and its tests), was tested,
and then extended. The seven Alembic migrations mark the increments.

| Increment | Delivered | Evidence |
| --- | --- | --- |
| 1. Foundation | Accounts, login, listings, favorites | Migration 0001 |
| 2. Communication | Inquiries and listing photos | Migration 0002 |
| 3. Trust | Admin moderation with audit trail | Migration 0003 |
| 4. Profiles | Contact numbers, profile photos | Migrations 0004, 0005 |
| 5. Support | Issue reports, report messages, notifications | Migration 0006 |
| 6. Structured listings | Rooms, features, staged edits, smart search, inquiry threads, map, KNN recommendations, UI redesign | Migration 0007; `Backend/tests/test_listing_workflows.py` |
| 7. Mobile and database hardening | Android auto-connection (mDNS, QR), SQL views/functions/triggers, roles, backups, documentation | `Backend/sql/`, `docs/` |

Each increment followed the same steps: requirements → database change (migration) → API endpoints →
Flutter screens → automated tests → fixes.

**Git timeline** (from the repository history): the Flutter UI was committed on 2026-10-13 and
2026-10-21 (report form and UI states); the backend with migrations 0001–0006, the map and the
recommendations on 2026-11-24; increments 6 (migration 0007) and 7 on 2026-12-03, merged into `main` through a pull request.

## 6. Product backlog

Member: who led each item (Kim: backend, API and integration; Leojnn: database; Alexander: Flutter app and UI).

| ID | Backlog item | Increment | Status | Member |
| --- | --- | --- | --- | --- |
| B1 | Register, log in, roles (renter, owner, admin) | 1 | Done | Kim |
| B2 | Owner creates and edits listings | 1, 6 | Done | Kim, Alexander |
| B3 | Renter searches and filters listings | 1, 6 | Done | Kim, Alexander |
| B4 | Favorites | 1 | Done | Kim, Alexander |
| B5 | Listing photos with order and cover | 2, 6 | Done | Kim, Alexander |
| B6 | Inquiries and message threads | 2, 6 | Done | Kim, Alexander |
| B7 | Admin approves, rejects, suspends listings | 3 | Done | Kim |
| B8 | Profile photo and contact number | 4, 5 | Done | Alexander |
| B9 | Issue reports with private attachments | 5 | Done | Kim |
| B10 | In-app notifications | 5 | Done | Kim |
| B11 | Rooms, features and staged edits reviewed by admin | 6 | Done | Kim, Leojnn |
| B12 | Interactive map with satellite view | 6 | Done | Alexander |
| B13 | KNN recommendations | 6 | Done | Kim |
| B14 | Light/dark theme, responsive layouts, accessibility | 6 | Done | Alexander |
| B15 | Android app with automatic server discovery and QR setup | 7 | Done | Kim, Alexander |
| B16 | SQL views, functions, triggers, roles, backup and restore | 7 | Done | Leojnn |
| B17 | Public HTTPS deployment | — | Planned | Kim |
| B18 | Email or push notifications | — | Out of scope | — |

## 7. Testing

| Suite | Count | Covers |
| --- | --- | --- |
| Backend (pytest) | 47 tests | API, security, listing workflows, moderation, search, inquiries, connection endpoints; runs on SQLite and on PostgreSQL |
| Frontend (flutter test) | 48 tests | Models, parsers, screens at phone and desktop sizes, image picker, connection system |
| SQL scripts | 9 scripts | Run on a restored copy of the real database, then 29 API workflow checks against it |

Run them with `python -m pytest` in `Backend` and `flutter test` in `Frontend/boardmap_project`.

## 8. Version control

Repository: GitHub `Kim5-3/Boardmap_Project`. Work is committed per feature with descriptive messages;
generated files, secrets (`.env`), uploads, private reports and database backups are excluded by
`.gitignore`.
