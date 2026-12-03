from contextlib import asynccontextmanager
from collections import defaultdict, deque
from datetime import date, datetime, time as datetime_time, timedelta, timezone
from decimal import Decimal
import logging
from pathlib import Path
import re
from threading import Lock
import time
from typing import Literal
from uuid import uuid4
from fastapi import Depends, FastAPI, File, Form, HTTPException, Query, Request, Response, UploadFile
from fastapi.middleware.cors import CORSMiddleware
from fastapi.concurrency import run_in_threadpool
from fastapi.responses import FileResponse, HTMLResponse, JSONResponse
from fastapi.staticfiles import StaticFiles
from html import escape as html_escape
from sqlalchemy import String, func, literal, or_, select, text, union_all
from sqlalchemy.exc import IntegrityError, OperationalError, ProgrammingError
from sqlalchemy.orm import Session
from .config import settings
from .database import Base, engine, get_db
from .discovery import API_VERSION, SERVICE_ID, MdnsAdvertiser, lan_ipv4_addresses
from .dependencies import admin_user, current_user, owner_user
from .models import BoardingHouse, Favorite, HouseImage, Inquiry, InquiryMessage, IssueReport, IssueReportHistory, IssueReportMessage, ListingModerationEvent, ListingRoom, Notification, User
from .recommendation_engine import rank_with_knn
from .schemas import AdminActivityPageOut, AdminSummary, AdminUserOut, AvailabilityPatch, ChangeReviewIn, HouseIn, HouseOut, HousePatch, ImageOrderIn, ImagePatch, InquiryCountOut, InquiryIn, InquiryMessageIn, InquiryOut, InquiryResponseIn, InquiryStatusIn, IssueReportDetailOut, IssueReportMessageIn, IssueReportMessageOut, IssueReportOut, IssueReportPageOut, IssueReportStatistics, IssueReportStatusIn, ListingStatusIn, LoginIn, NotificationOut, PasswordChange, RecommendationOut, RegisterIn, TokenOut, UserOut, UserPatch
from . import listing_service as listings
from .listing_service import ACTIVE_INQUIRY_STATUSES, INQUIRY_STATUS_LABELS, house_out, notify, notify_admins
from .vocabulary import (
    PUBLIC_LISTING_STATUSES, STATUS_APPROVED, STATUS_DRAFT, STATUS_PENDING,
    STATUS_REJECTED, STATUS_SUSPENDED, STATUS_UNAVAILABLE, listing_options, normalize_text,
)
from .security import create_access_token, hash_password, verify_password


@asynccontextmanager
async def lifespan(_: FastAPI):
    if settings.auto_create_tables:
        Base.metadata.create_all(bind=engine)
    settings.upload_dir.mkdir(parents=True, exist_ok=True)
    advertiser = MdnsAdvertiser(settings.public_port) if settings.advertise_mdns else None
    if advertiser is not None:
        # zeroconf does blocking network I/O on registration; keep it off the event loop.
        await run_in_threadpool(advertiser.start)
    try:
        yield
    finally:
        if advertiser is not None:
            await run_in_threadpool(advertiser.stop)


app = FastAPI(title="BoardMap API", version="1.0.0", lifespan=lifespan)
app.add_middleware(
    CORSMiddleware,
    allow_origins=settings.allowed_origins,
    allow_origin_regex=settings.allowed_origin_regex,
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)
app.mount("/uploads", StaticFiles(directory=str(settings.upload_dir), check_dir=False), name="uploads")
logger = logging.getLogger(__name__)
_SEARCH_STOP_WORDS = {"bh", "boarding", "house", "houses", "the", "for", "near"}


def listing_search_terms(value: str) -> list[str]:
    terms = re.findall(r"[a-z0-9]+", value.casefold())
    return [
        term[:-1] if len(term) > 4 and term.endswith("s") else term
        for term in terms
        if term not in _SEARCH_STOP_WORDS
    ]


_login_attempts: dict[tuple[str, str], deque[float]] = defaultdict(deque)
_rate_limit_lock = Lock()


def enforce_rate_limit(request: Request, bucket: str, limit: int) -> None:
    now = time.monotonic()
    client_ip = request.client.host if request.client else "unknown"
    key = (bucket, client_ip)
    with _rate_limit_lock:
        attempts = _login_attempts[key]
        while attempts and now - attempts[0] >= 60:
            attempts.popleft()
        if len(attempts) >= limit:
            raise HTTPException(status_code=429, detail="Too many attempts. Try again in a minute.", headers={"Retry-After": "60"})
        attempts.append(now)


def inquiry_out(row: Inquiry, *, viewer: User | None = None, include_messages: bool = False) -> InquiryOut:
    house = row.boarding_house
    visible_images = [image for image in house.images if image.approved]
    last = row.messages[-1] if row.messages else None
    unread = (row.owner_unread if viewer is not None and viewer.id == house.owner_id
              else row.renter_unread if viewer is not None and viewer.id == row.renter_id else False)
    return InquiryOut(
        id=row.id,
        boarding_house_id=row.boarding_house_id,
        house_name=house.name,
        house_thumbnail_url=listings.image_url(visible_images[0]) if visible_images else None,
        house_status=house.status,
        owner_id=house.owner_id,
        renter_id=row.renter_id,
        renter_name=row.renter.full_name,
        renter_email=row.renter.email,
        renter_contact_number=row.renter.contact_number,
        room_id=row.room_id,
        room_type=row.room_type or "",
        message=row.message,
        response=row.response,
        status=row.status,
        status_label=INQUIRY_STATUS_LABELS.get(row.status, row.status.title()),
        created_at=row.created_at,
        updated_at=row.updated_at,
        unread=bool(unread),
        last_message_at=last.created_at if last else row.created_at,
        last_message_preview=(last.message if last else row.message)[:160],
        message_count=len(row.messages),
        messages=[{
            "id": m.id, "sender_id": m.sender_id, "sender_name": m.sender.full_name,
            "sender_role": m.sender.role, "message": m.message, "created_at": m.created_at,
        } for m in row.messages] if include_messages else None,
    )


@app.get("/health")
def health():
    return {"status": "ok"}


@app.get("/ready")
def readiness(db: Session = Depends(get_db)):
    """Report ready only when the configured PostgreSQL connection responds."""
    db.execute(text("SELECT 1"))
    return {"status": "ok", "database": "ok"}


@app.get("/api/v1/server-info")
def server_info(db: Session = Depends(get_db)):
    """Connection health check used by the mobile app.

    ``service`` lets the app confirm it reached BoardMap and not some other server that
    happens to listen on the same address. The response is 200 even when PostgreSQL is
    down, so the app can say "server reachable, database offline" instead of guessing.
    """
    try:
        db.execute(text("SELECT 1"))
        database = "ok"
    except Exception:  # connection details are deliberately not exposed
        database = "unavailable"
    return {
        "service": SERVICE_ID,
        "name": "BoardMap API",
        "version": app.version,
        "api_version": API_VERSION,
        "database": database,
        "server_time": datetime.now(timezone.utc).isoformat(),
    }


def _connection_urls() -> list[tuple[str, str]]:
    urls: list[tuple[str, str]] = []
    public = settings.public_base_url.strip().rstrip("/")
    if public:
        urls.append(("Permanent address", public))
    for address in lan_ipv4_addresses():
        urls.append((f"Local network ({address})", f"http://{address}:{settings.public_port}"))
    return urls


@app.get("/connect", response_class=HTMLResponse, include_in_schema=False)
def connect_page():
    """QR codes the mobile app can scan (Server settings › Scan QR) to connect."""
    try:
        import segno
    except ImportError:
        segno = None
    cards = []
    for label, url in _connection_urls():
        qr = segno.make(url, error="m").svg_inline(scale=6, border=2) if segno else ""
        cards.append(
            f"<section><h2>{html_escape(label)}</h2>{qr}<code>{html_escape(url)}</code></section>"
        )
    body = "".join(cards) or "<p>No network address found. Connect this computer to Wi-Fi or a hotspot.</p>"
    hint = "" if segno else "<p><b>Install <code>segno</code> to show QR codes:</b> pip install -r requirements.txt</p>"
    return f"""<!doctype html><html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>Connect to BoardMap</title>
<style>body{{font-family:system-ui,sans-serif;margin:2rem;color:#101828;background:#f8fafc}}
main{{display:flex;flex-wrap:wrap;gap:1.5rem}}section{{background:#fff;border:1px solid #d0d5dd;border-radius:12px;padding:1rem 1.25rem;text-align:center}}
h2{{font-size:1rem;margin:.25rem 0 .5rem}}code{{display:block;margin-top:.5rem;font-size:1rem}}</style></head>
<body><h1>Connect the BoardMap app</h1>
<p>In the app open <b>Server settings</b>, tap <b>Scan QR code</b>, and scan the code for the network your phone is on.</p>
{hint}<main>{body}</main></body></html>"""


@app.exception_handler(OperationalError)
def database_connection_error(request: Request, exc: OperationalError):
    # Avoid logging driver details because connection errors can contain configuration data.
    logger.error("Database operation failed for %s %s (%s)", request.method, request.url.path,
                 type(exc.orig).__name__ if exc.orig is not None else "OperationalError")
    return JSONResponse(status_code=503, content={
        "detail": "Database unavailable. Check PostgreSQL connectivity and application-role credentials."
    })


@app.exception_handler(ProgrammingError)
def database_schema_error(request: Request, exc: ProgrammingError):
    # SQLSTATE is safe to log; driver messages may contain SQL or user input.
    original = exc.orig
    sqlstate = getattr(original, "sqlstate", None) or getattr(original, "pgcode", None)
    logger.error("Database query failed for %s %s (SQLSTATE %s)",
                 request.method, request.url.path, sqlstate or "unknown")

    if sqlstate == "42P01":
        return JSONResponse(status_code=503, content={
            "detail": "Database schema is not initialized. Apply the reviewed Alembic migrations."
        })
    if sqlstate == "42501":
        return JSONResponse(status_code=503, content={
            "detail": "The application database role lacks required table permissions."
        })
    return JSONResponse(status_code=500, content={"detail": "Internal Server Error"})


@app.post("/api/v1/auth/register", response_model=TokenOut, status_code=201,
          responses={503: {"description": "PostgreSQL unavailable, schema uninitialized, or role permissions missing"}})
def register(data: RegisterIn, request: Request, db: Session = Depends(get_db)):
    enforce_rate_limit(request, "register", 10)
    email = str(data.email).lower()
    username = data.username
    if username is None:
        base = re.sub(r"[^A-Za-z0-9_.-]", "", email.split("@", 1)[0])[:30] or "account"
        if len(base) < 3:
            base = f"user_{base}"
        username = base
        if db.scalar(select(User.id).where(User.username == username)):
            for _ in range(5):
                username = f"{base[:30]}.{uuid4().hex[:8]}"
                if db.scalar(select(User.id).where(User.username == username)) is None:
                    break
            else:
                raise HTTPException(status_code=503, detail="Could not create a unique account identifier. Please retry.")
    if db.scalar(select(User).where(or_(User.email == email, User.username == username))):
        raise HTTPException(status_code=409, detail="Email or username is already registered")
    user = User(full_name=data.full_name.strip(), username=username, email=email,
                contact_number=data.contact_number,
                password_hash=hash_password(data.password), role=data.role)
    db.add(user)
    try:
        db.commit()
    except IntegrityError:
        db.rollback()
        raise HTTPException(status_code=409, detail="Email or username is already registered") from None
    db.refresh(user)
    return TokenOut(access_token=create_access_token(user.id), user=user)


@app.post("/api/v1/auth/login", response_model=TokenOut)
def login(data: LoginIn, request: Request, db: Session = Depends(get_db)):
    enforce_rate_limit(request, "login", 20)
    identifier = data.identifier.strip().lower()
    user = db.scalar(select(User).where(or_(User.email == identifier, User.username == identifier)))
    if user is None or not verify_password(data.password, user.password_hash):
        raise HTTPException(status_code=401, detail="Invalid email/username or password")
    return TokenOut(access_token=create_access_token(user.id), user=user)


@app.get("/api/v1/auth/me", response_model=UserOut)
@app.get("/api/v1/users/me", response_model=UserOut)
def me(user: User = Depends(current_user)):
    return user


@app.patch("/api/v1/users/me", response_model=UserOut)
def update_me(data: UserPatch, user: User = Depends(current_user), db: Session = Depends(get_db)):
    changes = data.model_dump(exclude_unset=True)
    if "email" in changes and changes["email"] is not None:
        changes["email"] = str(changes["email"]).lower()
    for field in ("email", "username"):
        candidate = changes.get(field)
        if candidate is not None:
            other = db.scalar(select(User).where(getattr(User, field) == candidate, User.id != user.id))
            if other is not None:
                raise HTTPException(status_code=409, detail=f"{field.capitalize()} is already in use")
    for key, value in changes.items():
        if value is not None:
            setattr(user, key, value)
    db.commit(); db.refresh(user)
    return user


@app.patch("/api/v1/users/me/password", status_code=204)
def change_password(data: PasswordChange, user: User = Depends(current_user), db: Session = Depends(get_db)):
    if not verify_password(data.current_password, user.password_hash):
        raise HTTPException(status_code=400, detail="Current password is incorrect")
    user.password_hash = hash_password(data.new_password)
    db.commit()
    return Response(status_code=204)


@app.get("/api/v1/listing-options")
def get_listing_options():
    """Predefined listing choices. Every list also accepts custom ("Other") values."""
    return listing_options()


def _search_public(
    db: Session, *, q: str | None = None, location: str | None = None, min_price: Decimal | None = None,
    max_price: Decimal | None = None, room_type: str | None = None, amenities: list[str] | None = None,
    property_type: str | None = None, barangay: str | None = None, gender_policy: str | None = None,
    available_only: bool = False, near_lat: float | None = None, near_lng: float | None = None,
    radius_km: float | None = None, require_coordinates: bool = False,
) -> list[tuple[BoardingHouse, float, float | None]]:
    """Filter approved listings. Returns (listing, relevance, distance_km) tuples."""
    stmt = select(BoardingHouse).where(BoardingHouse.status.in_(PUBLIC_LISTING_STATUSES))
    if require_coordinates:
        stmt = stmt.where(BoardingHouse.latitude.is_not(None), BoardingHouse.longitude.is_not(None))
    if location:
        for term in listing_search_terms(location):
            stmt = stmt.where(or_(BoardingHouse.location.ilike(f"%{term}%"), BoardingHouse.barangay.ilike(f"%{term}%")))
    if barangay:
        stmt = stmt.where(func.lower(BoardingHouse.barangay) == barangay.strip().casefold())
    if property_type:
        stmt = stmt.where(func.lower(BoardingHouse.property_type) == property_type.strip().casefold())
    rows = db.scalars(stmt.order_by(BoardingHouse.created_at.desc()).limit(2000)).all()
    wanted_amenities = [normalize_text(a) for a in (amenities or []) if a.strip()]
    results = []
    for row in rows:
        score = listings.query_score(row, q)
        if score is None:
            continue
        if (min_price is not None or max_price is not None) and not listings.price_in_range(row, min_price, max_price):
            continue
        if room_type and not listings.matches_room_type(row, room_type):
            continue
        if wanted_amenities and not set(wanted_amenities) <= listings.feature_values(row):
            continue
        if gender_policy and normalize_text(row.gender_policy) != normalize_text(gender_policy):
            continue
        if available_only and row.available_rooms <= 0:
            continue
        distance = None
        if near_lat is not None and near_lng is not None:
            if row.latitude is None or row.longitude is None:
                if radius_km is not None:
                    continue
            else:
                distance = listings.haversine_km(near_lat, near_lng, float(row.latitude), float(row.longitude))
                if radius_km is not None and distance > radius_km:
                    continue
        results.append((row, score, distance))
    return results


@app.get("/api/v1/boarding-houses", response_model=list[HouseOut])
def list_houses(q: str | None = Query(default=None, max_length=200), location: str | None = None,
                min_price: Decimal | None = Query(default=None, ge=0), max_price: Decimal | None = Query(default=None, ge=0),
                room_type: str | None = None, amenity: str | None = None, amenities: str | None = None,
                property_type: str | None = None, barangay: str | None = None, gender_policy: str | None = None,
                available_only: bool = False,
                near_lat: float | None = Query(default=None, ge=-90, le=90), near_lng: float | None = Query(default=None, ge=-180, le=180),
                radius_km: float | None = Query(default=None, gt=0, le=100),
                sort: Literal["relevance", "newest", "price_asc", "price_desc", "distance", "availability"] | None = None,
                page: int = Query(default=1, ge=1), page_size: int = Query(default=20, ge=1, le=100),
                db: Session = Depends(get_db)):
    """Smart Search: free text with synonyms (e.g. "dorm" finds Dormitory) plus structured filters."""
    if min_price is not None and max_price is not None and min_price > max_price:
        raise HTTPException(status_code=422, detail="min_price must be less than or equal to max_price")
    if (near_lat is None) != (near_lng is None):
        raise HTTPException(status_code=422, detail="near_lat and near_lng must be provided together")
    wanted = [a for a in (amenities or "").split(",") if a.strip()] + ([amenity] if amenity else [])
    results = _search_public(db, q=q, location=location, min_price=min_price, max_price=max_price, room_type=room_type,
                             amenities=wanted, property_type=property_type, barangay=barangay,
                             gender_policy=gender_policy, available_only=available_only,
                             near_lat=near_lat, near_lng=near_lng, radius_km=radius_km)
    sort = sort or ("relevance" if q and q.strip() else "distance" if near_lat is not None else "newest")
    if sort == "relevance":
        results.sort(key=lambda item: (-item[1], item[0].available_rooms <= 0))
    elif sort == "price_asc":
        results.sort(key=lambda item: item[0].price)
    elif sort == "price_desc":
        results.sort(key=lambda item: -item[0].price)
    elif sort == "distance":
        results.sort(key=lambda item: (item[2] is None, item[2] or 0))
    elif sort == "availability":
        results.sort(key=lambda item: -item[0].available_rooms)
    window = results[(page - 1) * page_size: page * page_size]
    return [house_out(row, extra={"relevance": score, "distance_km": round(distance, 3) if distance is not None else None})
            for row, score, distance in window]


@app.get("/api/v1/boarding-houses/{house_id}", response_model=HouseOut)
def get_house(house_id: int, db: Session = Depends(get_db)):
    row = db.get(BoardingHouse, house_id)
    if row is None or row.status not in PUBLIC_LISTING_STATUSES:
        raise HTTPException(status_code=404, detail="Boarding house not found")
    return house_out(row)


def _validated_changes(data: HouseIn | HousePatch) -> dict:
    changes = data.model_dump(mode="json", exclude_unset=True, exclude={"status", "confirm_availability"})
    for key in ("name", "location"):
        if key in changes and changes[key] is not None:
            changes[key] = " ".join(changes[key].split())
    return changes


@app.post("/api/v1/boarding-houses", response_model=HouseOut, status_code=201)
def create_house(data: HouseIn, user: User = Depends(owner_user), db: Session = Depends(get_db)):
    row = BoardingHouse(owner_id=user.id, name=data.name, location=data.location, price=Decimal("0"),
                        available_rooms=0, room_type="Not specified", amenities="", safety_features="",
                        utility_details="", status=STATUS_DRAFT, created_at=listings.utcnow())
    row.owner = user
    db.add(row)
    changes = listings._legacy_to_structured(row, _validated_changes(data))
    listings.apply_direct(row, changes, db)
    if data.status == STATUS_PENDING:
        problems = listings.submission_problems(row)
        if problems:
            db.rollback()
            raise HTTPException(status_code=422, detail="Complete these before submitting for review: " + " ".join(problems))
        row.status = STATUS_PENDING
    db.flush()
    if row.status == STATUS_PENDING:
        notify_admins(db, "Listing awaiting review", f"{row.name} was submitted for review.",
                      category="listing_review", boarding_house_id=row.id)
    db.commit(); db.refresh(row)
    return house_out(row, private=True)


def owned_house(house_id: int, user: User, db: Session) -> BoardingHouse:
    row = db.get(BoardingHouse, house_id)
    if row is None:
        raise HTTPException(status_code=404, detail="Boarding house not found")
    if row.owner_id != user.id:
        raise HTTPException(status_code=403, detail="You can only manage your own listings")
    return row


@app.get("/api/v1/owners/me/boarding-houses/{house_id}", response_model=HouseOut)
def owner_house(house_id: int, user: User = Depends(owner_user), db: Session = Depends(get_db)):
    row = owned_house(house_id, user, db)
    unread, open_count, _ = listings.inquiry_counts(db, [row.id])[row.id]
    return house_out(row, private=True, extra={"unread_inquiries": unread, "open_inquiries": open_count})


@app.patch("/api/v1/boarding-houses/{house_id}", response_model=HouseOut)
def patch_house(house_id: int, data: HousePatch, user: User = Depends(owner_user), db: Session = Depends(get_db)):
    row = owned_house(house_id, user, db)
    requested_status = data.status
    changes = listings._legacy_to_structured(row, _validated_changes(data))
    message = None
    auto_resubmit = False
    if row.status in listings.LIVE_STATUSES:
        immediate, review = listings.split_live_changes(row, changes)
        listings.apply_direct(row, immediate, db)
        if review:
            listings.stage_review_changes(row, review)
            if row.pending_changes:
                notify_admins(db, "Listing changes need review",
                              f"{row.name}: {', '.join(listings.describe_pending(row.pending_changes))}",
                              category="listing_changes", boarding_house_id=row.id)
                message = "changes_pending_review"
    else:
        material = set(changes) - {"available_rooms"}
        listings.apply_direct(row, changes, db)
        if row.status == STATUS_REJECTED and material and requested_status is None:
            # A corrected rejected listing returns to review once it is complete.
            requested_status = STATUS_PENDING
            auto_resubmit = True
    if data.confirm_availability:
        row.availability_confirmed_at = listings.utcnow()

    if requested_status is not None and requested_status != listings.normalize_status(row.status):
        current = row.status
        if requested_status == STATUS_PENDING:
            if current not in (STATUS_DRAFT, STATUS_REJECTED):
                raise HTTPException(status_code=409, detail=f"A {current} listing cannot be resubmitted for review")
            problems = listings.submission_problems(row)
            if problems and auto_resubmit:
                message = "saved_incomplete"
            elif problems:
                raise HTTPException(status_code=422, detail="Complete these before submitting for review: " + " ".join(problems))
        if requested_status == STATUS_PENDING and message != "saved_incomplete":
            row.status = STATUS_PENDING
            row.rejection_reason = None
            notify_admins(db, "Listing awaiting review", f"{row.name} was submitted for review.",
                          category="listing_review", boarding_house_id=row.id)
        elif requested_status == STATUS_UNAVAILABLE:
            if current not in PUBLIC_LISTING_STATUSES:
                raise HTTPException(status_code=409, detail="Only an approved listing can be paused")
            row.status = STATUS_UNAVAILABLE
        elif requested_status == STATUS_APPROVED:
            if current == STATUS_SUSPENDED:
                raise HTTPException(status_code=403, detail="An administrator suspended this listing. Contact BoardMap support to restore it.")
            if current != STATUS_UNAVAILABLE or row.approved_at is None:
                raise HTTPException(status_code=403, detail="Only an administrator can approve a listing")
            row.status = STATUS_APPROVED
        row.updated_at = listings.utcnow()
    db.commit(); db.refresh(row)
    unread, open_count, _ = listings.inquiry_counts(db, [row.id])[row.id]
    out = house_out(row, private=True, extra={"unread_inquiries": unread, "open_inquiries": open_count})
    return JSONResponse(content={**out.model_dump(mode="json"), "save_result": message or "saved"})


@app.patch("/api/v1/boarding-houses/{house_id}/availability", response_model=HouseOut)
def update_availability(house_id: int, data: AvailabilityPatch, user: User = Depends(owner_user), db: Session = Depends(get_db)):
    """Quick room availability update; never needs administrator review."""
    row = owned_house(house_id, user, db)
    rooms_by_id = {room.id: room for room in row.rooms}
    for item in data.rooms:
        room = rooms_by_id.get(item.id)
        if room is None:
            raise HTTPException(status_code=404, detail="Room type not found on this listing")
        if room.total_units is not None and item.available_units > room.total_units:
            raise HTTPException(status_code=422, detail=f"{room.room_type}: available cannot exceed the total of {room.total_units}")
        room.available_units = item.available_units
        room.availability_status = listings._derive_availability_status(item.availability_status, item.available_units)
    if data.available_rooms is not None:
        if row.rooms:
            raise HTTPException(status_code=422, detail="Update availability per room type for this listing")
        row.available_rooms = data.available_rooms
    listings.sync_derived(row)
    row.availability_confirmed_at = row.updated_at = listings.utcnow()
    db.commit(); db.refresh(row)
    return house_out(row, private=True)


@app.delete("/api/v1/boarding-houses/{house_id}", status_code=204)
def delete_house(house_id: int, user: User = Depends(owner_user), db: Session = Depends(get_db)):
    row = owned_house(house_id, user, db)
    paths = [image.relative_path for image in row.images]
    db.delete(row)
    db.commit()
    for relative_path in paths:
        _remove_upload(relative_path)
    return Response(status_code=204)


@app.get("/api/v1/owners/me/boarding-houses", response_model=list[HouseOut])
def owner_houses(user: User = Depends(owner_user), db: Session = Depends(get_db)):
    rows = db.scalars(select(BoardingHouse).where(BoardingHouse.owner_id == user.id).order_by(BoardingHouse.created_at.desc())).all()
    counts = listings.inquiry_counts(db, [row.id for row in rows])
    return [house_out(row, private=True, extra={"unread_inquiries": counts[row.id][0], "open_inquiries": counts[row.id][1]})
            for row in rows]


@app.get("/api/v1/map/boarding-houses", response_model=list[HouseOut])
def map_houses(db: Session = Depends(get_db)):
    return [house_out(row) for row, _score, _distance in _search_public(db, require_coordinates=True)]


@app.get("/api/v1/favorites", response_model=list[HouseOut])
def list_favorites(user: User = Depends(current_user), db: Session = Depends(get_db)):
    rows = db.scalars(select(BoardingHouse).join(Favorite).where(
        Favorite.user_id == user.id,
        BoardingHouse.status.in_(PUBLIC_LISTING_STATUSES),
    ).order_by(Favorite.created_at.desc())).all()
    return [house_out(row) for row in rows]


@app.post("/api/v1/favorites/{house_id}", status_code=204)
def add_favorite(house_id: int, user: User = Depends(current_user), db: Session = Depends(get_db)):
    house = db.get(BoardingHouse, house_id)
    if house is None or house.status not in PUBLIC_LISTING_STATUSES:
        raise HTTPException(status_code=404, detail="Boarding house not found")
    exists = db.scalar(select(Favorite).where(Favorite.user_id == user.id, Favorite.boarding_house_id == house_id))
    if exists is None:
        db.add(Favorite(user_id=user.id, boarding_house_id=house_id))
        try:
            db.commit()
        except IntegrityError:
            db.rollback()  # a concurrent request already saved it
    return Response(status_code=204)


@app.delete("/api/v1/favorites/{house_id}", status_code=204)
def remove_favorite(house_id: int, user: User = Depends(current_user), db: Session = Depends(get_db)):
    row = db.scalar(select(Favorite).where(Favorite.user_id == user.id, Favorite.boarding_house_id == house_id))
    if row is not None:
        db.delete(row); db.commit()
    return Response(status_code=204)


# ------------------------------------------------------------------ inquiries

@app.post("/api/v1/boarding-houses/{house_id}/inquiries", response_model=InquiryOut, status_code=201)
def create_inquiry(
    house_id: int,
    data: InquiryIn,
    request: Request,
    user: User = Depends(current_user),
    db: Session = Depends(get_db),
):
    if user.role != "renter":
        raise HTTPException(status_code=403, detail="Renter account required")
    enforce_rate_limit(request, f"inquiry:{user.id}", 10)
    house = db.get(BoardingHouse, house_id)
    if house is None or house.status not in PUBLIC_LISTING_STATUSES:
        raise HTTPException(status_code=404, detail="Boarding house not found")
    room = None
    if data.room_id is not None:
        room = db.get(ListingRoom, data.room_id)
        if room is None or room.boarding_house_id != house.id:
            raise HTTPException(status_code=422, detail="That room type is not offered by this boarding house")
        if room.available_units <= 0 or room.availability_status in ("Full", "Not Available"):
            raise HTTPException(status_code=409, detail=f"{room.room_type} is currently full. Choose another room type.")
    elif house.available_rooms <= 0:
        raise HTTPException(status_code=404, detail="This boarding house is currently full")
    existing = db.scalar(select(Inquiry).where(
        Inquiry.boarding_house_id == house.id, Inquiry.renter_id == user.id,
        Inquiry.status.in_(ACTIVE_INQUIRY_STATUSES),
    ))
    if existing is not None:
        raise HTTPException(status_code=409, detail={
            "message": "You already have an open inquiry for this boarding house. Continue that conversation instead.",
            "inquiry_id": existing.id,
        })
    text_value = data.message.strip()
    inquiry = Inquiry(boarding_house_id=house.id, renter_id=user.id, message=text_value,
                      room_id=room.id if room else None, room_type=room.room_type if room else "",
                      owner_unread=True, renter_unread=False)
    db.add(inquiry)
    db.flush()
    db.add(InquiryMessage(inquiry_id=inquiry.id, sender_id=user.id, message=text_value))
    notify(db, house.owner_id, f"New inquiry: {house.name}"[:120],
           f"{user.full_name}{' about ' + room.room_type if room else ''}: {text_value[:300]}",
           category="inquiry", boarding_house_id=house.id, inquiry_id=inquiry.id)
    db.commit()
    db.refresh(inquiry)
    return inquiry_out(inquiry, viewer=user, include_messages=True)


def _participant_inquiry(inquiry_id: int, user: User, db: Session) -> Inquiry:
    inquiry = db.get(Inquiry, inquiry_id)
    if inquiry is None:
        raise HTTPException(status_code=404, detail="Inquiry not found")
    if user.id not in (inquiry.renter_id, inquiry.boarding_house.owner_id):
        raise HTTPException(status_code=403, detail="You can only view your own inquiries")
    return inquiry


@app.get("/api/v1/owners/me/inquiries", response_model=list[InquiryOut])
def owner_inquiries(
    boarding_house_id: int | None = None,
    status: str | None = Query(default=None, max_length=20),
    unread_only: bool = False,
    user: User = Depends(owner_user),
    db: Session = Depends(get_db),
):
    stmt = select(Inquiry).join(BoardingHouse).where(BoardingHouse.owner_id == user.id)
    if boarding_house_id is not None:
        stmt = stmt.where(Inquiry.boarding_house_id == boarding_house_id)
    if status and status != "all":
        stmt = stmt.where(Inquiry.status == status)
    if unread_only:
        stmt = stmt.where(Inquiry.owner_unread.is_(True))
    rows = db.scalars(stmt.order_by(Inquiry.updated_at.desc(), Inquiry.id.desc())).all()
    return [inquiry_out(row, viewer=user) for row in rows]


@app.get("/api/v1/owners/me/inquiry-counts", response_model=list[InquiryCountOut])
def owner_inquiry_counts(user: User = Depends(owner_user), db: Session = Depends(get_db)):
    houses = db.execute(select(BoardingHouse.id, BoardingHouse.name).where(BoardingHouse.owner_id == user.id)
                        .order_by(BoardingHouse.name)).all()
    counts = listings.inquiry_counts(db, [house_id for house_id, _ in houses])
    return [InquiryCountOut(boarding_house_id=house_id, house_name=name, unread=counts[house_id][0],
                            open=counts[house_id][1], total=counts[house_id][2]) for house_id, name in houses]


@app.get("/api/v1/users/me/inquiries", response_model=list[InquiryOut])
def renter_inquiries(user: User = Depends(current_user), db: Session = Depends(get_db)):
    rows = db.scalars(
        select(Inquiry)
        .where(Inquiry.renter_id == user.id)
        .order_by(Inquiry.updated_at.desc(), Inquiry.id.desc())
    ).all()
    return [inquiry_out(row, viewer=user) for row in rows]


@app.get("/api/v1/inquiries/{inquiry_id}", response_model=InquiryOut)
def inquiry_detail(inquiry_id: int, user: User = Depends(current_user), db: Session = Depends(get_db)):
    return inquiry_out(_participant_inquiry(inquiry_id, user, db), viewer=user, include_messages=True)


@app.patch("/api/v1/inquiries/{inquiry_id}/read", response_model=InquiryOut)
def mark_inquiry_read(inquiry_id: int, user: User = Depends(current_user), db: Session = Depends(get_db)):
    inquiry = _participant_inquiry(inquiry_id, user, db)
    if user.id == inquiry.boarding_house.owner_id:
        inquiry.owner_unread = False
    else:
        inquiry.renter_unread = False
    for note in db.scalars(select(Notification).where(Notification.recipient_id == user.id,
                                                      Notification.inquiry_id == inquiry.id,
                                                      Notification.read_at.is_(None))).all():
        note.read_at = listings.utcnow()
    db.commit(); db.refresh(inquiry)
    return inquiry_out(inquiry, viewer=user, include_messages=True)


def _post_inquiry_message(inquiry: Inquiry, user: User, text_value: str, db: Session) -> None:
    house = inquiry.boarding_house
    if inquiry.status in ("closed", "declined", "cancelled"):
        raise HTTPException(status_code=409, detail=f"This inquiry is {INQUIRY_STATUS_LABELS[inquiry.status].lower()}. Send a new inquiry if you still need help.")
    db.add(InquiryMessage(inquiry_id=inquiry.id, sender_id=user.id, message=text_value))
    inquiry.updated_at = listings.utcnow()
    if user.id == house.owner_id:
        inquiry.response = text_value
        if inquiry.status == "open":
            inquiry.status = "answered"
        inquiry.renter_unread = True
        inquiry.owner_unread = False
        notify(db, inquiry.renter_id, f"Reply from {house.name}"[:120], text_value[:300],
               category="inquiry", boarding_house_id=house.id, inquiry_id=inquiry.id, dedupe=True)
    else:
        inquiry.owner_unread = True
        notify(db, house.owner_id, f"New message: {house.name}"[:120], f"{user.full_name}: {text_value[:300]}",
               category="inquiry", boarding_house_id=house.id, inquiry_id=inquiry.id, dedupe=True)


@app.post("/api/v1/inquiries/{inquiry_id}/messages", response_model=InquiryOut, status_code=201)
def send_inquiry_message(inquiry_id: int, data: InquiryMessageIn, request: Request,
                         user: User = Depends(current_user), db: Session = Depends(get_db)):
    inquiry = _participant_inquiry(inquiry_id, user, db)
    enforce_rate_limit(request, f"inquiry-message:{user.id}", 30)
    _post_inquiry_message(inquiry, user, data.message.strip(), db)
    db.commit(); db.refresh(inquiry)
    return inquiry_out(inquiry, viewer=user, include_messages=True)


@app.patch("/api/v1/inquiries/{inquiry_id}/response", response_model=InquiryOut)
def respond_to_inquiry(
    inquiry_id: int,
    data: InquiryResponseIn,
    user: User = Depends(owner_user),
    db: Session = Depends(get_db),
):
    inquiry = db.get(Inquiry, inquiry_id)
    if inquiry is None:
        raise HTTPException(status_code=404, detail="Inquiry not found")
    if inquiry.boarding_house.owner_id != user.id:
        raise HTTPException(status_code=403, detail="You can only respond to inquiries on your listings")
    _post_inquiry_message(inquiry, user, data.response.strip(), db)
    db.commit()
    db.refresh(inquiry)
    return inquiry_out(inquiry, viewer=user, include_messages=True)


@app.patch("/api/v1/inquiries/{inquiry_id}/status", response_model=InquiryOut)
def update_inquiry_status(inquiry_id: int, data: InquiryStatusIn, user: User = Depends(current_user),
                          db: Session = Depends(get_db)):
    inquiry = _participant_inquiry(inquiry_id, user, db)
    house = inquiry.boarding_house
    is_owner = user.id == house.owner_id
    allowed = {"accepted", "declined", "closed", "open"} if is_owner else {"cancelled", "closed"}
    if data.status not in allowed:
        raise HTTPException(status_code=403, detail="You cannot set this inquiry status")
    finished = inquiry.status in ("closed", "declined", "cancelled")
    if finished and not (is_owner and data.status == "open"):
        raise HTTPException(status_code=409, detail=f"This inquiry is already {INQUIRY_STATUS_LABELS[inquiry.status].lower()}")
    if data.status == "open" and not finished:
        raise HTTPException(status_code=409, detail="This inquiry is already open")
    inquiry.status = data.status
    inquiry.updated_at = listings.utcnow()
    label = INQUIRY_STATUS_LABELS[data.status]
    if data.note and data.note.strip():
        db.add(InquiryMessage(inquiry_id=inquiry.id, sender_id=user.id, message=data.note.strip()))
        if is_owner:
            inquiry.response = data.note.strip()
    if is_owner:
        inquiry.renter_unread = True
        inquiry.owner_unread = False
        notify(db, inquiry.renter_id, f"Inquiry {label.lower()}: {house.name}"[:120],
               data.note.strip()[:300] if data.note and data.note.strip() else f"The owner marked your inquiry as {label.lower()}.",
               category="inquiry", boarding_house_id=house.id, inquiry_id=inquiry.id, dedupe=True)
    else:
        inquiry.owner_unread = True
        notify(db, house.owner_id, f"Inquiry {label.lower()}: {house.name}"[:120],
               f"{user.full_name} marked the inquiry as {label.lower()}.",
               category="inquiry", boarding_house_id=house.id, inquiry_id=inquiry.id, dedupe=True)
    db.commit(); db.refresh(inquiry)
    return inquiry_out(inquiry, viewer=user, include_messages=True)


@app.patch("/api/v1/inquiries/{inquiry_id}/close", response_model=InquiryOut)
def close_inquiry(
    inquiry_id: int,
    user: User = Depends(current_user),
    db: Session = Depends(get_db),
):
    inquiry = db.get(Inquiry, inquiry_id)
    if inquiry is None:
        raise HTTPException(status_code=404, detail="Inquiry not found")
    if inquiry.renter_id != user.id:
        raise HTTPException(status_code=403, detail="You can only close your own inquiries")
    inquiry.status = "closed"
    inquiry.owner_unread = True
    inquiry.updated_at = listings.utcnow()
    db.commit()
    db.refresh(inquiry)
    return inquiry_out(inquiry, viewer=user)


@app.get("/api/v1/admin/summary", response_model=AdminSummary)
def admin_summary(user: User = Depends(admin_user), db: Session = Depends(get_db)):
    return AdminSummary(
        users=db.scalar(select(func.count(User.id))) or 0,
        renters=db.scalar(select(func.count(User.id)).where(func.lower(func.trim(User.role)) == "renter")) or 0,
        owners=db.scalar(select(func.count(User.id)).where(
            func.lower(func.trim(User.role)).in_(("owner", "property owner", "property_owner"))
        )) or 0,
        owners_with_listings=db.scalar(
            select(func.count(func.distinct(BoardingHouse.owner_id)))
        ) or 0,
        listings=db.scalar(select(func.count(BoardingHouse.id))) or 0,
        active_listings=db.scalar(
            select(func.count(BoardingHouse.id)).where(BoardingHouse.status.in_(PUBLIC_LISTING_STATUSES))
        ) or 0,
        inquiries=db.scalar(select(func.count(Inquiry.id))) or 0,
        pending_listings=db.scalar(
            select(func.count(BoardingHouse.id)).where(BoardingHouse.status == "Pending")
        ) or 0,
        pending_reports=db.scalar(
            select(func.count(IssueReport.id)).where(IssueReport.status == "Pending")
        ) or 0,
        listings_with_pending_changes=sum(
            1 for row in db.scalars(select(BoardingHouse)).all() if listings.has_changes_to_review(row)
        ),
        suspended_listings=db.scalar(
            select(func.count(BoardingHouse.id)).where(BoardingHouse.status == STATUS_SUSPENDED)
        ) or 0,
        rejected_listings=db.scalar(
            select(func.count(BoardingHouse.id)).where(BoardingHouse.status == STATUS_REJECTED)
        ) or 0,
    )


@app.get("/api/v1/admin/users", response_model=list[AdminUserOut])
def admin_users(
    user: User = Depends(admin_user),
    db: Session = Depends(get_db),
    page: int = Query(default=1, ge=1),
    page_size: int = Query(default=50, ge=1, le=100),
):
    return db.scalars(
        select(User).order_by(User.created_at.desc()).offset((page - 1) * page_size).limit(page_size)
    ).all()


@app.get("/api/v1/admin/listings", response_model=list[HouseOut])
def admin_listings(
    status: str | None = Query(default=None, max_length=30),
    has_pending_changes: bool | None = None,
    user: User = Depends(admin_user),
    db: Session = Depends(get_db),
):
    stmt = select(BoardingHouse).order_by(BoardingHouse.created_at.desc())
    if status and status != "All":
        stmt = stmt.where(BoardingHouse.status.in_(PUBLIC_LISTING_STATUSES) if status == STATUS_APPROVED else BoardingHouse.status == status)
    rows = db.scalars(stmt).all()
    if has_pending_changes is not None:
        rows = [row for row in rows if listings.has_changes_to_review(row) == has_pending_changes]
    all_rows = db.scalars(select(BoardingHouse)).all()
    output = []
    for row in rows:
        duplicates = [
            other.id for other in all_rows if other.id != row.id and (
                normalize_text(other.name) == normalize_text(row.name)
                or (other.latitude is not None and row.latitude is not None and listings.haversine_km(
                    float(row.latitude), float(row.longitude), float(other.latitude), float(other.longitude)) < 0.015)
            )
        ]
        output.append(house_out(row, private=True, extra={"possible_duplicate_ids": duplicates}))
    return output


@app.patch("/api/v1/admin/listings/{house_id}/status", response_model=HouseOut)
def admin_update_listing_status(
    house_id: int,
    data: ListingStatusIn,
    user: User = Depends(admin_user),
    db: Session = Depends(get_db),
):
    house = db.get(BoardingHouse, house_id)
    if house is None:
        raise HTTPException(status_code=404, detail="Boarding house not found")
    previous_status = house.status
    reason = data.reason.strip() if data.reason and data.reason.strip() else None
    listings.apply_admin_status(house, data.status)
    house.rejection_reason = reason if data.status in (STATUS_REJECTED, STATUS_SUSPENDED) else None
    db.add(ListingModerationEvent(
        boarding_house_id=house.id,
        moderator_id=user.id,
        previous_status=previous_status,
        status=data.status,
        reason=reason,
    ))
    if previous_status != data.status:
        message = {
            STATUS_APPROVED: f"{house.name} is approved and visible to renters.",
            STATUS_REJECTED: f"{house.name} was not approved. Reason: {reason}",
            STATUS_SUSPENDED: f"{house.name} was suspended by an administrator." + (f" Reason: {reason}" if reason else ""),
            STATUS_PENDING: f"{house.name} was returned to review.",
            STATUS_DRAFT: f"{house.name} was returned to draft.",
        }.get(data.status, f"{house.name} is now {data.status}.")
        notify(db, house.owner_id, f"Listing {data.status.lower()}: {house.name}"[:120], message,
               category="listing_status", boarding_house_id=house.id)
    if data.status != STATUS_PENDING:
        listings.resolve_admin_notifications(db, house.id, ("listing_review",))
    db.commit()
    db.refresh(house)
    return house_out(house, private=True)


@app.post("/api/v1/admin/listings/{house_id}/changes/approve", response_model=HouseOut)
def admin_approve_listing_changes(house_id: int, user: User = Depends(admin_user), db: Session = Depends(get_db)):
    house = db.get(BoardingHouse, house_id)
    if house is None:
        raise HTTPException(status_code=404, detail="Boarding house not found")
    pending = dict(house.pending_changes or {})
    new_images = [image for image in house.images if not image.approved]
    if not pending and not new_images:
        raise HTTPException(status_code=409, detail="This listing has no changes waiting for review")
    summary = ", ".join(listings.describe_pending(pending) + (["Photos"] if new_images else []))
    listings.apply_direct(house, pending, db)
    for image in new_images:
        image.approved = True
    house.pending_changes = None
    house.pending_changes_submitted_at = None
    db.add(ListingModerationEvent(boarding_house_id=house.id, moderator_id=user.id, previous_status="Changes Pending",
                                  status="Changes Approved", reason=summary[:2000]))
    listings.resolve_admin_notifications(db, house.id, ("listing_changes",))
    notify(db, house.owner_id, f"Changes approved: {house.name}"[:120], f"Your updates are now visible to renters: {summary}.",
           category="listing_changes", boarding_house_id=house.id)
    db.commit(); db.refresh(house)
    return house_out(house, private=True)


@app.post("/api/v1/admin/listings/{house_id}/changes/reject", response_model=HouseOut)
def admin_reject_listing_changes(house_id: int, data: ChangeReviewIn, user: User = Depends(admin_user),
                                 db: Session = Depends(get_db)):
    house = db.get(BoardingHouse, house_id)
    if house is None:
        raise HTTPException(status_code=404, detail="Boarding house not found")
    reason = (data.reason or "").strip()
    if not reason:
        raise HTTPException(status_code=422, detail="A reason is required to reject listing changes")
    new_images = [image for image in house.images if not image.approved]
    if not house.pending_changes and not new_images:
        raise HTTPException(status_code=409, detail="This listing has no changes waiting for review")
    removed_paths = [image.relative_path for image in new_images]
    for image in new_images:
        house.images.remove(image)
        db.delete(image)
    house.pending_changes = None
    house.pending_changes_submitted_at = None
    db.add(ListingModerationEvent(boarding_house_id=house.id, moderator_id=user.id, previous_status="Changes Pending",
                                  status="Changes Rejected", reason=reason))
    listings.resolve_admin_notifications(db, house.id, ("listing_changes",))
    notify(db, house.owner_id, f"Changes not approved: {house.name}"[:120],
           f"Your listing stays as previously approved. Reason: {reason}",
           category="listing_changes", boarding_house_id=house.id)
    db.commit(); db.refresh(house)
    for path in removed_paths:
        _remove_upload(path)
    return house_out(house, private=True)


@app.get("/api/v1/admin/listings/{house_id}/moderation-history")
def listing_moderation_history(
    house_id: int,
    user: User = Depends(admin_user),
    db: Session = Depends(get_db),
):
    if db.get(BoardingHouse, house_id) is None:
        raise HTTPException(status_code=404, detail="Boarding house not found")
    rows = db.scalars(
        select(ListingModerationEvent)
        .where(ListingModerationEvent.boarding_house_id == house_id)
        .order_by(ListingModerationEvent.created_at.desc())
    ).all()
    return [
        {
            "id": row.id,
            "moderator_id": row.moderator_id,
            "previous_status": row.previous_status,
            "status": row.status,
            "reason": row.reason,
            "created_at": row.created_at,
        }
        for row in rows
    ]


@app.get("/api/v1/admin/activity", response_model=AdminActivityPageOut)
def admin_activity(
    user: User = Depends(admin_user),
    db: Session = Depends(get_db),
    page: int = Query(default=1, ge=1),
    page_size: int = Query(default=20, ge=1, le=100),
):
    listing_events = select(
        literal("listing").label("source"),
        ListingModerationEvent.id.label("source_id"),
        ListingModerationEvent.moderator_id.label("actor_id"),
        User.full_name.label("actor_name"),
        User.role.label("actor_role"),
        literal("Listing status changed").label("action"),
        literal("listing").label("target_type"),
        BoardingHouse.id.label("target_id"),
        BoardingHouse.name.label("target_label"),
        ListingModerationEvent.previous_status.label("previous_value"),
        ListingModerationEvent.status.label("new_value"),
        ListingModerationEvent.reason.label("description"),
        ListingModerationEvent.created_at.label("created_at"),
    ).join(User, ListingModerationEvent.moderator_id == User.id).join(
        BoardingHouse, ListingModerationEvent.boarding_house_id == BoardingHouse.id
    )
    report_status_events = select(
        literal("report_status").label("source"),
        IssueReportHistory.id.label("source_id"),
        IssueReportHistory.changed_by.label("actor_id"),
        User.full_name.label("actor_name"),
        User.role.label("actor_role"),
        literal("Report status changed").label("action"),
        literal("report").label("target_type"),
        IssueReport.id.label("target_id"),
        IssueReport.reference_number.label("target_label"),
        IssueReportHistory.previous_status.label("previous_value"),
        IssueReportHistory.new_status.label("new_value"),
        IssueReportHistory.remarks.label("description"),
        IssueReportHistory.created_at.label("created_at"),
    ).join(User, IssueReportHistory.changed_by == User.id).join(
        IssueReport, IssueReportHistory.report_id == IssueReport.id
    ).where(User.role == "admin")
    report_responses = select(
        literal("report_response").label("source"),
        IssueReportMessage.id.label("source_id"),
        IssueReportMessage.sender_id.label("actor_id"),
        User.full_name.label("actor_name"),
        User.role.label("actor_role"),
        literal("Report response sent").label("action"),
        literal("report").label("target_type"),
        IssueReport.id.label("target_id"),
        IssueReport.reference_number.label("target_label"),
        literal(None, type_=String()).label("previous_value"),
        literal(None, type_=String()).label("new_value"),
        IssueReportMessage.message.label("description"),
        IssueReportMessage.created_at.label("created_at"),
    ).join(User, IssueReportMessage.sender_id == User.id).join(
        IssueReport, IssueReportMessage.report_id == IssueReport.id
    ).where(User.role == "admin")
    events = union_all(listing_events, report_status_events, report_responses).subquery()
    total = db.scalar(select(func.count()).select_from(events)) or 0
    rows = db.execute(
        select(events)
        .order_by(events.c.created_at.desc(), events.c.source, events.c.source_id.desc())
        .offset((page - 1) * page_size)
        .limit(page_size)
    ).mappings().all()
    return {
        "items": [
            {
                "event_key": f"{row['source']}:{row['source_id']}",
                **{key: row[key] for key in (
                    "actor_id", "actor_name", "actor_role", "action", "target_type",
                    "target_id", "target_label", "previous_value", "new_value",
                    "description", "created_at",
                )},
            }
            for row in rows
        ],
        "total": total,
        "page": page,
        "page_size": page_size,
    }


MAX_IMAGE_BYTES = 5 * 1024 * 1024
MAX_IMAGES_PER_LISTING = 12
IMAGE_SIGNATURES = (
    (b"\x89PNG\r\n\x1a\n", "image/png", ".png"),
    (b"\xff\xd8\xff", "image/jpeg", ".jpg"),
    (b"RIFF", "image/webp", ".webp"),
)


def identify_image(payload: bytes) -> tuple[str, str] | None:
    for signature, content_type, extension in IMAGE_SIGNATURES:
        if payload.startswith(signature) and (
            content_type != "image/webp" or payload[8:12] == b"WEBP"
        ):
            return content_type, extension
    return None


REPORT_CATEGORIES = (
    "Account and Login Problems",
    "Boarding House Listing Issues",
    "Incorrect Property Information",
    "Map and Location Problems",
    "Inquiries and Messaging",
    "Technical Errors",
    "Security and Privacy Concerns",
    "Other",
)
REPORT_STATUSES = ("Pending", "Under Review", "Resolved", "Rejected")
REPORT_MAX_BYTES = 5 * 1024 * 1024
REPORT_MAX_PER_MINUTE = 5


def report_attachment_url(row: IssueReport) -> str | None:
    return f"/api/v1/reports/{row.id}/attachment" if row.attachment_path else None


def issue_report_out(row: IssueReport) -> dict:
    return {
        "id": row.id,
        "reference_number": row.reference_number,
        "user_id": row.user_id,
        "category": row.category,
        "subject": row.subject,
        "description": row.description,
        "attachment_url": report_attachment_url(row),
        "attachment_filename": row.attachment_filename,
        "boarding_house_id": row.boarding_house_id,
        "boarding_house_name": row_house_name(row),
        "status": row.status,
        "created_at": row.created_at,
        "updated_at": row.updated_at,
        "resolved_at": row.resolved_at,
    }


def row_house_name(row: IssueReport) -> str | None:
    if row.boarding_house_id is None:
        return None
    from sqlalchemy.orm import object_session
    session = object_session(row)
    house = session.get(BoardingHouse, row.boarding_house_id) if session else None
    return house.name if house else None


def issue_report_detail(row: IssueReport, db: Session, *, include_reporter: bool) -> dict:
    payload = issue_report_out(row)
    if include_reporter:
        payload.update({
            "reporter_name": row.reporter.full_name,
            "reporter_username": row.reporter.username,
            "reporter_email": row.reporter.email,
            "reporter_role": row.reporter.role,
        })
    payload["messages"] = [
        {
            "id": message.id,
            "sender_id": message.sender_id,
            "sender_name": message.sender.full_name,
            "sender_role": message.sender.role,
            "message": message.message,
            "created_at": message.created_at,
        }
        for message in row.messages
    ]
    payload["history"] = []
    for event in row.history:
        actor = db.get(User, event.changed_by)
        payload["history"].append({
            "id": event.id,
            "changed_by": event.changed_by,
            "changed_by_name": actor.full_name if actor else "BoardMap administrator",
            "previous_status": event.previous_status,
            "new_status": event.new_status,
            "remarks": event.remarks,
            "created_at": event.created_at,
        })
    return payload


def report_notification(db: Session, recipient_id: int, report: IssueReport, title: str, message: str) -> None:
    db.add(Notification(
        recipient_id=recipient_id,
        report_id=report.id,
        title=title[:120],
        message=message[:500],
    ))


def get_owned_report(report_id: int, user: User, db: Session) -> IssueReport:
    report = db.get(IssueReport, report_id)
    if report is None:
        raise HTTPException(status_code=404, detail="Report not found")
    if user.role != "admin" and report.user_id != user.id:
        raise HTTPException(status_code=403, detail="You are not authorized to access this report")
    return report


def private_report_file(relative_path: str) -> Path:
    root = settings.report_upload_dir.resolve()
    candidate = (root / relative_path).resolve()
    if root not in candidate.parents:
        raise HTTPException(status_code=404, detail="Attachment not found")
    return candidate


@app.post("/api/v1/reports", response_model=IssueReportOut, status_code=201)
async def create_issue_report(
    request: Request,
    category: str = Form(..., max_length=60),
    subject: str = Form(..., max_length=100),
    description: str = Form(..., max_length=2000),
    boarding_house_id: int | None = Form(default=None),
    file: UploadFile | None = File(default=None),
    user: User = Depends(current_user),
    db: Session = Depends(get_db),
):
    if user.role not in ("renter", "owner"):
        raise HTTPException(status_code=403, detail="Only renters and property owners can submit reports")
    enforce_rate_limit(request, "issue-report", REPORT_MAX_PER_MINUTE)
    category = category.strip()
    subject = subject.strip()
    description = description.strip()
    if category not in REPORT_CATEGORIES:
        raise HTTPException(status_code=422, detail="Please select a valid issue category")
    if not subject or len(subject) > 100:
        raise HTTPException(status_code=422, detail="Please enter a subject of up to 100 characters")
    if not description or len(description) > 2000:
        raise HTTPException(status_code=422, detail="Please describe the issue in up to 2,000 characters")
    reported_house = None
    if boarding_house_id is not None:
        reported_house = db.get(BoardingHouse, boarding_house_id)
        if reported_house is None or (reported_house.status not in PUBLIC_LISTING_STATUSES and reported_house.owner_id != user.id):
            raise HTTPException(status_code=404, detail="Boarding house not found")

    duplicate_since = datetime.now(timezone.utc) - timedelta(seconds=30)
    duplicate = db.scalar(select(IssueReport.id).where(
        IssueReport.user_id == user.id,
        IssueReport.category == category,
        IssueReport.subject == subject,
        IssueReport.description == description,
        IssueReport.status.in_(("Pending", "Under Review")),
        IssueReport.created_at >= duplicate_since,
    ))
    if duplicate is not None:
        raise HTTPException(status_code=409, detail="A matching report was just submitted. Please wait before submitting it again.")

    stored_path = None
    original_name = None
    destination: Path | None = None
    if file is not None:
        payload = await file.read(REPORT_MAX_BYTES + 1)
        await file.close()
        if not payload or len(payload) > REPORT_MAX_BYTES:
            raise HTTPException(status_code=413, detail="File size exceeds the 5 MB limit")
        detected = identify_image(payload)
        if detected is None:
            raise HTTPException(status_code=415, detail="Unsupported file format. Please upload JPG, PNG, or WEBP.")
        _, extension = detected
        safe_original = Path(file.filename or "attachment").name
        safe_original = re.sub(r"[^A-Za-z0-9_. -]", "_", safe_original)[:160] or "attachment"
        original_name = safe_original
        stored_path = f"{uuid4().hex}{extension}"
        destination = private_report_file(stored_path)
        destination.parent.mkdir(parents=True, exist_ok=True)
        destination.write_bytes(payload)

    now = datetime.now(timezone.utc)
    reference = f"CBR-{now:%Y%m%d}-{uuid4().hex[:8].upper()}"
    report = IssueReport(
        reference_number=reference,
        user_id=user.id,
        category=category,
        subject=subject,
        description=description,
        attachment_path=stored_path,
        attachment_filename=original_name,
        boarding_house_id=reported_house.id if reported_house else None,
        status="Pending",
        created_at=now,
        updated_at=now,
    )
    db.add(report)
    try:
        db.flush()
        db.add(IssueReportHistory(
            report_id=report.id,
            changed_by=user.id,
            previous_status=None,
            new_status="Pending",
            remarks="Report submitted",
            created_at=now,
        ))
        report_notification(db, user.id, report, "Report submitted", f"Your report {reference} has been received.")
        admin_ids = db.scalars(select(User.id).where(User.role == "admin")).all()
        for admin_id in admin_ids:
            report_notification(db, admin_id, report, "New issue report", f"{reference}: {subject}")
        db.commit()
        db.refresh(report)
    except Exception:
        db.rollback()
        if destination is not None:
            destination.unlink(missing_ok=True)
        raise
    return issue_report_out(report)


@app.get("/api/v1/reports/my", response_model=IssueReportPageOut)
def my_issue_reports(
    status: str | None = Query(default=None),
    q: str | None = Query(default=None, max_length=100),
    page: int = Query(default=1, ge=1),
    page_size: int = Query(default=20, ge=1, le=100),
    user: User = Depends(current_user),
    db: Session = Depends(get_db),
):
    statement = select(IssueReport).where(IssueReport.user_id == user.id)
    if status and status != "All":
        if status not in REPORT_STATUSES:
            raise HTTPException(status_code=422, detail="Invalid report status")
        statement = statement.where(IssueReport.status == status)
    if q and q.strip():
        statement = statement.where(IssueReport.subject.ilike(f"%{q.strip()}%"))
    total = db.scalar(select(func.count()).select_from(statement.order_by(None).subquery())) or 0
    rows = db.scalars(statement.order_by(IssueReport.created_at.desc()).offset((page - 1) * page_size).limit(page_size)).all()
    return {"items": [issue_report_out(row) for row in rows], "total": total, "page": page, "page_size": page_size}


@app.get("/api/v1/reports/{report_id}", response_model=IssueReportDetailOut)
def my_issue_report_detail(report_id: int, user: User = Depends(current_user), db: Session = Depends(get_db)):
    report = get_owned_report(report_id, user, db)
    return issue_report_detail(report, db, include_reporter=False)


@app.get("/api/v1/reports/{report_id}/attachment")
def get_issue_report_attachment(report_id: int, user: User = Depends(current_user), db: Session = Depends(get_db)):
    report = get_owned_report(report_id, user, db)
    if not report.attachment_path:
        raise HTTPException(status_code=404, detail="This report has no attachment")
    file_path = private_report_file(report.attachment_path)
    if not file_path.is_file():
        raise HTTPException(status_code=404, detail="Attachment not found")
    extension = file_path.suffix.lower()
    media_type = {".jpg": "image/jpeg", ".jpeg": "image/jpeg", ".png": "image/png", ".webp": "image/webp"}.get(extension, "application/octet-stream")
    safe_name = f"report-{report.reference_number}{extension}"
    return FileResponse(file_path, media_type=media_type, filename=safe_name, headers={"Cache-Control": "private, no-store", "X-Content-Type-Options": "nosniff"})


@app.get("/api/v1/reports/{report_id}/messages", response_model=list[IssueReportMessageOut])
def issue_report_messages(report_id: int, user: User = Depends(current_user), db: Session = Depends(get_db)):
    report = get_owned_report(report_id, user, db)
    return issue_report_detail(report, db, include_reporter=False)["messages"]


@app.post("/api/v1/reports/{report_id}/messages", response_model=IssueReportMessageOut, status_code=201)
def reply_to_issue_report(report_id: int, data: IssueReportMessageIn, user: User = Depends(current_user), db: Session = Depends(get_db)):
    report = get_owned_report(report_id, user, db)
    if user.role == "admin":
        raise HTTPException(status_code=405, detail="Administrators should use the report response endpoint")
    message_text = data.message.strip()
    message = IssueReportMessage(report_id=report.id, sender_id=user.id, message=message_text)
    db.add(message)
    for admin_id in db.scalars(select(User.id).where(User.role == "admin")).all():
        report_notification(db, admin_id, report, "Report follow-up", f"{report.reference_number}: {message_text[:350]}")
    report.updated_at = datetime.now(timezone.utc)
    db.commit()
    db.refresh(message)
    return {
        "id": message.id,
        "sender_id": user.id,
        "sender_name": user.full_name,
        "sender_role": user.role,
        "message": message.message,
        "created_at": message.created_at,
    }


@app.get("/api/v1/admin/reports/statistics", response_model=IssueReportStatistics)
def admin_issue_report_statistics(user: User = Depends(admin_user), db: Session = Depends(get_db)):
    counts = {status: count for status, count in db.execute(
        select(IssueReport.status, func.count(IssueReport.id)).group_by(IssueReport.status)
    ).all()}
    return {
        "total": sum(counts.values()),
        "pending": counts.get("Pending", 0),
        "under_review": counts.get("Under Review", 0),
        "resolved": counts.get("Resolved", 0),
        "rejected": counts.get("Rejected", 0),
    }


@app.get("/api/v1/admin/reports", response_model=IssueReportPageOut)
def admin_issue_reports(
    status: str | None = Query(default=None),
    category: str | None = Query(default=None),
    q: str | None = Query(default=None, max_length=100),
    start_date: date | None = Query(default=None),
    end_date: date | None = Query(default=None),
    page: int = Query(default=1, ge=1),
    page_size: int = Query(default=20, ge=1, le=100),
    user: User = Depends(admin_user),
    db: Session = Depends(get_db),
):
    statement = select(IssueReport)
    if status and status != "All":
        if status not in REPORT_STATUSES:
            raise HTTPException(status_code=422, detail="Invalid report status")
        statement = statement.where(IssueReport.status == status)
    if category and category != "All":
        if category not in REPORT_CATEGORIES:
            raise HTTPException(status_code=422, detail="Invalid report category")
        statement = statement.where(IssueReport.category == category)
    if q and q.strip():
        search = f"%{q.strip()}%"
        statement = statement.join(User, IssueReport.user_id == User.id).where(or_(IssueReport.subject.ilike(search), IssueReport.reference_number.ilike(search), User.username.ilike(search), User.full_name.ilike(search)))
    if start_date:
        statement = statement.where(IssueReport.created_at >= datetime.combine(start_date, datetime_time.min, tzinfo=timezone.utc))
    if end_date:
        statement = statement.where(IssueReport.created_at < datetime.combine(end_date + timedelta(days=1), datetime_time.min, tzinfo=timezone.utc))
    total = db.scalar(select(func.count()).select_from(statement.order_by(None).subquery())) or 0
    rows = db.scalars(statement.order_by(IssueReport.created_at.desc()).offset((page - 1) * page_size).limit(page_size)).all()
    items = []
    for row in rows:
        item = issue_report_out(row)
        item.update({
            "reporter_name": row.reporter.full_name,
            "reporter_username": row.reporter.username,
            "reporter_role": row.reporter.role,
        })
        items.append(item)
    return {"items": items, "total": total, "page": page, "page_size": page_size}


@app.get("/api/v1/admin/reports/{report_id}", response_model=IssueReportDetailOut)
def admin_issue_report_detail(report_id: int, user: User = Depends(admin_user), db: Session = Depends(get_db)):
    report = get_owned_report(report_id, user, db)
    return issue_report_detail(report, db, include_reporter=True)


@app.patch("/api/v1/admin/reports/{report_id}/status", response_model=IssueReportDetailOut)
def admin_update_issue_report_status(report_id: int, data: IssueReportStatusIn, user: User = Depends(admin_user), db: Session = Depends(get_db)):
    report = get_owned_report(report_id, user, db)
    allowed = {
        "Pending": {"Under Review", "Rejected"},
        "Under Review": {"Resolved", "Rejected"},
        "Resolved": set(),
        "Rejected": set(),
    }
    if data.status == report.status:
        raise HTTPException(status_code=409, detail="The report already has this status")
    if data.status not in allowed.get(report.status, set()):
        raise HTTPException(status_code=409, detail=f"Cannot change a {report.status} report to {data.status}")
    previous = report.status
    now = datetime.now(timezone.utc)
    report.status = data.status
    report.updated_at = now
    report.resolved_at = now if data.status == "Resolved" else None
    db.add(IssueReportHistory(
        report_id=report.id,
        changed_by=user.id,
        previous_status=previous,
        new_status=data.status,
        remarks=data.remarks.strip() if data.remarks else None,
        created_at=now,
    ))
    report_notification(db, report.user_id, report, "Report status updated", f"Your report {report.reference_number} is now {data.status}.")
    db.commit()
    db.refresh(report)
    return issue_report_detail(report, db, include_reporter=True)


@app.post("/api/v1/admin/reports/{report_id}/respond", response_model=IssueReportMessageOut, status_code=201)
def admin_respond_to_issue_report(report_id: int, data: IssueReportMessageIn, user: User = Depends(admin_user), db: Session = Depends(get_db)):
    report = get_owned_report(report_id, user, db)
    message = IssueReportMessage(report_id=report.id, sender_id=user.id, message=data.message.strip())
    db.add(message)
    report.updated_at = datetime.now(timezone.utc)
    report_notification(db, report.user_id, report, "New response to your report", f"An administrator replied to {report.reference_number}.")
    db.commit()
    db.refresh(message)
    return {
        "id": message.id,
        "sender_id": user.id,
        "sender_name": user.full_name,
        "sender_role": user.role,
        "message": message.message,
        "created_at": message.created_at,
    }


@app.get("/api/v1/admin/reports/{report_id}/history")
def admin_issue_report_history(report_id: int, user: User = Depends(admin_user), db: Session = Depends(get_db)):
    report = get_owned_report(report_id, user, db)
    return issue_report_detail(report, db, include_reporter=False)["history"]


@app.get("/api/v1/notifications/my", response_model=list[NotificationOut])
def my_notifications(page: int = Query(default=1, ge=1), page_size: int = Query(default=50, ge=1, le=100),
                     unread_only: bool = False, user: User = Depends(current_user), db: Session = Depends(get_db)):
    stmt = select(Notification).where(Notification.recipient_id == user.id)
    if unread_only:
        stmt = stmt.where(Notification.read_at.is_(None))
    return db.scalars(stmt.order_by(Notification.created_at.desc(), Notification.id.desc())
                      .offset((page - 1) * page_size).limit(page_size)).all()


@app.get("/api/v1/notifications/unread-count")
def unread_notification_count(user: User = Depends(current_user), db: Session = Depends(get_db)):
    count = db.scalar(select(func.count(Notification.id)).where(
        Notification.recipient_id == user.id, Notification.read_at.is_(None))) or 0
    return {"unread": count}


@app.patch("/api/v1/notifications/read-all")
def mark_all_notifications_read(user: User = Depends(current_user), db: Session = Depends(get_db)):
    now = datetime.now(timezone.utc)
    rows = db.scalars(select(Notification).where(Notification.recipient_id == user.id, Notification.read_at.is_(None))).all()
    for row in rows:
        row.read_at = now
    db.commit()
    return {"updated": len(rows)}


@app.patch("/api/v1/notifications/{notification_id}/read", response_model=NotificationOut)
def mark_notification_read(notification_id: int, user: User = Depends(current_user), db: Session = Depends(get_db)):
    notification = db.get(Notification, notification_id)
    if notification is None:
        raise HTTPException(status_code=404, detail="Notification not found")
    if notification.recipient_id != user.id:
        raise HTTPException(status_code=403, detail="You are not authorized to access this notification")
    if notification.read_at is None:
        notification.read_at = datetime.now(timezone.utc)
        db.commit()
        db.refresh(notification)
    return notification


def _remove_upload(relative_path: str) -> None:
    """Delete a public upload file; never follow paths outside the upload directory."""
    root = settings.upload_dir.resolve()
    candidate = (root / relative_path).resolve()
    if root in candidate.parents:
        try:
            candidate.unlink(missing_ok=True)
        except OSError:
            logger.warning("Could not remove an uploaded file")


async def _read_listing_image(file: UploadFile) -> tuple[bytes, str, str]:
    payload = await file.read(MAX_IMAGE_BYTES + 1)
    await file.close()
    if not payload or len(payload) > MAX_IMAGE_BYTES:
        raise HTTPException(status_code=413, detail="Each photo must be smaller than 5 MB")
    detected = identify_image(payload)
    if detected is None:
        raise HTTPException(status_code=415, detail="Upload a PNG, JPEG, or WebP image")
    content_type, extension = detected
    return payload, content_type, extension


@app.post("/api/v1/boarding-houses/{house_id}/images", response_model=HouseOut, status_code=201)
async def upload_house_image(
    house_id: int,
    file: UploadFile = File(...),
    kind: str = Form(default="property", max_length=20),
    caption: str = Form(default="", max_length=120),
    user: User = Depends(owner_user),
    db: Session = Depends(get_db),
):
    house = owned_house(house_id, user, db)
    if len(house.images) >= MAX_IMAGES_PER_LISTING:
        raise HTTPException(status_code=400, detail=f"A listing can have at most {MAX_IMAGES_PER_LISTING} photos")
    if kind not in ("property", "room"):
        raise HTTPException(status_code=422, detail="Photo kind must be property or room")
    payload, content_type, extension = await _read_listing_image(file)
    relative_path = f"{house_id}/{uuid4().hex}{extension}"
    destination = settings.upload_dir / relative_path
    destination.parent.mkdir(parents=True, exist_ok=True)
    destination.write_bytes(payload)
    # New photos on a live listing wait for administrator review before renters see them.
    needs_review = house.status in listings.LIVE_STATUSES
    image = HouseImage(
        boarding_house_id=house_id,
        uploaded_by=user.id,
        relative_path=relative_path,
        content_type=content_type,
        sort_order=max([i.sort_order for i in house.images], default=-1) + 1,
        kind=kind,
        caption=caption.strip(),
        approved=not needs_review,
    )
    db.add(image)
    if needs_review:
        notify_admins(db, "Listing photos need review", f"{house.name}: new photos were added.",
                      category="listing_changes", boarding_house_id=house.id)
    try:
        db.commit()
        db.refresh(house)
    except Exception:
        db.rollback()
        destination.unlink(missing_ok=True)
        raise
    return house_out(house, private=True)


@app.put("/api/v1/boarding-houses/{house_id}/images/{image_id}", response_model=HouseOut)
async def replace_house_image(
    house_id: int,
    image_id: int,
    file: UploadFile = File(...),
    user: User = Depends(owner_user),
    db: Session = Depends(get_db),
):
    """Replace a photo file in place, keeping its position, kind, and caption."""
    house = owned_house(house_id, user, db)
    image = db.get(HouseImage, image_id)
    if image is None or image.boarding_house_id != house_id:
        raise HTTPException(status_code=404, detail="Listing photo not found")
    payload, content_type, extension = await _read_listing_image(file)
    relative_path = f"{house_id}/{uuid4().hex}{extension}"
    destination = settings.upload_dir / relative_path
    destination.parent.mkdir(parents=True, exist_ok=True)
    destination.write_bytes(payload)
    previous = image.relative_path
    image.relative_path, image.content_type = relative_path, content_type
    image.approved = house.status not in listings.LIVE_STATUSES
    if not image.approved:
        notify_admins(db, "Listing photos need review", f"{house.name}: a photo was replaced.",
                      category="listing_changes", boarding_house_id=house.id)
    try:
        db.commit()
        db.refresh(house)
    except Exception:
        db.rollback()
        destination.unlink(missing_ok=True)
        raise
    _remove_upload(previous)
    return house_out(house, private=True)


@app.patch("/api/v1/boarding-houses/{house_id}/images/order", response_model=HouseOut)
def reorder_house_images(house_id: int, data: ImageOrderIn, user: User = Depends(owner_user), db: Session = Depends(get_db)):
    """Set photo order; the first photo is the cover photo."""
    house = owned_house(house_id, user, db)
    by_id = {image.id: image for image in house.images}
    if set(data.image_ids) != set(by_id) or len(data.image_ids) != len(by_id):
        raise HTTPException(status_code=422, detail="Send every photo id of this listing exactly once")
    for order, image_id in enumerate(data.image_ids):
        by_id[image_id].sort_order = order
    house.updated_at = listings.utcnow()
    db.commit()
    db.expire(house, ["images"])
    return house_out(house, private=True)


@app.patch("/api/v1/boarding-houses/{house_id}/images/{image_id}", response_model=HouseOut)
def update_house_image(house_id: int, image_id: int, data: ImagePatch, user: User = Depends(owner_user),
                       db: Session = Depends(get_db)):
    house = owned_house(house_id, user, db)
    image = db.get(HouseImage, image_id)
    if image is None or image.boarding_house_id != house_id:
        raise HTTPException(status_code=404, detail="Listing photo not found")
    if data.kind is not None:
        image.kind = data.kind
    if data.caption is not None:
        image.caption = data.caption.strip()
    db.commit(); db.refresh(house)
    return house_out(house, private=True)


@app.post("/api/v1/users/me/photo", response_model=UserOut)
async def upload_profile_photo(
    file: UploadFile = File(...),
    user: User = Depends(current_user),
    db: Session = Depends(get_db),
):
    payload = await file.read(MAX_IMAGE_BYTES + 1)
    await file.close()
    if not payload or len(payload) > MAX_IMAGE_BYTES:
        raise HTTPException(status_code=413, detail="Image must be between 1 byte and 5 MB")
    detected = identify_image(payload)
    if detected is None:
        raise HTTPException(status_code=415, detail="Upload a PNG, JPEG, or WebP image")
    _, extension = detected
    relative_path = f"profiles/{user.id}/{uuid4().hex}{extension}"
    destination = settings.upload_dir / relative_path
    destination.parent.mkdir(parents=True, exist_ok=True)
    destination.write_bytes(payload)
    previous_path = user.profile_photo_path
    user.profile_photo_path = relative_path
    try:
        db.commit()
        db.refresh(user)
    except Exception:
        db.rollback()
        destination.unlink(missing_ok=True)
        raise
    if previous_path:
        root = settings.upload_dir.resolve()
        old_file = (root / previous_path).resolve()
        if root in old_file.parents:
            try:
                old_file.unlink(missing_ok=True)
            except OSError:
                logger.warning("Could not remove a replaced profile photo file")
    return user


@app.delete("/api/v1/users/me/photo", status_code=204)
def delete_profile_photo(user: User = Depends(current_user), db: Session = Depends(get_db)):
    relative_path = user.profile_photo_path
    user.profile_photo_path = None
    db.commit()
    root = settings.upload_dir.resolve()
    if relative_path:
        old_file = (root / relative_path).resolve()
        if root in old_file.parents:
            try:
                old_file.unlink(missing_ok=True)
            except OSError:
                logger.warning("Could not remove a profile photo file")
    return Response(status_code=204)


@app.delete("/api/v1/boarding-houses/{house_id}/images/{image_id}", status_code=204)
def delete_house_image(
    house_id: int,
    image_id: int,
    user: User = Depends(owner_user),
    db: Session = Depends(get_db),
):
    owned_house(house_id, user, db)
    image = db.get(HouseImage, image_id)
    if image is None or image.boarding_house_id != house_id:
        raise HTTPException(status_code=404, detail="Listing image not found")
    relative_path = image.relative_path
    db.delete(image)
    db.commit()
    _remove_upload(relative_path)
    return Response(status_code=204)


@app.get("/api/v1/recommendations", response_model=list[RecommendationOut])
def recommendations(min_price: Decimal | None = Query(default=None, ge=0), max_price: Decimal | None = Query(default=None, ge=0),
                    room_type: str | None = None, location: str | None = None, amenities: str | None = None,
                    gender_policy: str | None = None, property_type: str | None = None,
                    user: User = Depends(current_user), db: Session = Depends(get_db)):
    if min_price is not None and max_price is not None and min_price > max_price:
        raise HTTPException(status_code=422, detail="min_price must be less than or equal to max_price")
    amenity_filters = [value.strip() for value in (amenities or "").split(",") if value.strip()]
    # Hard filters: budget and location. Room type and amenities are preferences that KNN
    # weighs, so close alternatives still appear with an explanation.
    scope_location = location if location and location.casefold() != "cabadbaran city" else None
    rows = [row for row, _s, _d in _search_public(db, location=scope_location, min_price=min_price, max_price=max_price,
                                                  property_type=property_type)]
    ranked = rank_with_knn(
        rows,
        min_price=float(min_price) if min_price is not None else None,
        max_price=float(max_price) if max_price is not None else None,
        room_type=room_type,
        location=location,
        amenities={normalize_text(value) for value in amenity_filters},
        gender_policy=gender_policy,
    )
    if ranked is None:
        rows.sort(key=lambda house: (house.available_rooms <= 0, float(house.price), -house.created_at.timestamp()))
        limitation = "KNN needs at least two eligible listings; ranked by availability and price."
    else:
        rows = sorted(ranked, key=lambda house: house.available_rooms <= 0)
        limitation = "Ranked by KNN similarity across approved listing data."
    output = []
    for row in rows:
        reasons = []
        if min_price is not None or max_price is not None:
            reasons.append("Within your selected budget")
        if room_type:
            offered = ", ".join([room.room_type for room in row.rooms] or [row.room_type])
            if listings.matches_room_type(row, room_type):
                reasons.append(f"Room type matches: {offered}")
            else:
                reasons.append(f"Preferred room type: {room_type}; listing offers {offered}")
        if gender_policy:
            if normalize_text(row.gender_policy) == normalize_text(gender_policy):
                reasons.append(f"Gender policy: {row.gender_policy}")
            elif row.gender_policy:
                reasons.append(f"Gender policy differs: {row.gender_policy}")
        if location:
            reasons.append(f"Located in {row.barangay or row.location}")
        if amenity_filters:
            available = listings.feature_values(row)
            matched = [value for value in amenity_filters if normalize_text(value) in available]
            if len(matched) == len(amenity_filters):
                reasons.append(f"Includes {', '.join(amenity_filters)}")
            elif matched:
                reasons.append(f"Matches {len(matched)} of {len(amenity_filters)} selected amenities")
                reasons.append(f"Includes {', '.join(matched)}")
            else:
                reasons.append("Does not list the selected amenities")
        if row.available_rooms > 0:
            reasons.append("Rooms are currently listed as available")
        else:
            reasons.append("Currently full - no rooms listed as available")
        reasons.append(limitation)
        output.append(RecommendationOut(**house_out(row).model_dump(), match_reasons=reasons))
    return output
