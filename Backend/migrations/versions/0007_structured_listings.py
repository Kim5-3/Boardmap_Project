"""Structured listing details, change review, inquiry threads, and linked notifications.

Additive and data-preserving: it creates new tables/columns and back-fills them from the
existing listing, image, and inquiry rows. No existing column or row is dropped or rewritten
except derived values written into the new columns.

Revision ID: 0007_structured_listings
Revises: 0006_issue_reports
"""
from datetime import datetime, timezone

from alembic import op
import sqlalchemy as sa

from app.vocabulary import (
    AMENITY_OPTIONS, BATHROOM_OPTIONS, SAFETY_OPTIONS, UTILITY_OPTIONS,
    build_search_fields, room_unit,
)

revision = "0007_structured_listings"
down_revision = "0006_issue_reports"
branch_labels = None
depends_on = None


def _split(value):
    return [item.strip() for item in (value or "").split(",") if item.strip()]


def upgrade() -> None:
    with op.batch_alter_table("boarding_houses") as batch:
        batch.add_column(sa.Column("property_type", sa.String(60), nullable=False, server_default="Boarding House"))
        batch.add_column(sa.Column("management_type", sa.String(60), nullable=False, server_default=""))
        batch.add_column(sa.Column("barangay", sa.String(80), nullable=False, server_default=""))
        batch.add_column(sa.Column("landmark", sa.String(200), nullable=False, server_default=""))
        batch.add_column(sa.Column("contact_person", sa.String(120), nullable=False, server_default=""))
        batch.add_column(sa.Column("contact_number", sa.String(32), nullable=False, server_default=""))
        batch.add_column(sa.Column("contact_email", sa.String(254), nullable=False, server_default=""))
        batch.add_column(sa.Column("weekly_rent", sa.Numeric(10, 2), nullable=True))
        batch.add_column(sa.Column("daily_rent", sa.Numeric(10, 2), nullable=True))
        batch.add_column(sa.Column("security_deposit", sa.Numeric(10, 2), nullable=True))
        batch.add_column(sa.Column("advance_payment", sa.Numeric(10, 2), nullable=True))
        batch.add_column(sa.Column("other_charges", sa.Text(), nullable=False, server_default=""))
        batch.add_column(sa.Column("search_text", sa.Text(), nullable=False, server_default=""))
        batch.add_column(sa.Column("type_keys", sa.String(400), nullable=False, server_default=""))
        batch.add_column(sa.Column("pending_changes", sa.JSON(), nullable=True))
        batch.add_column(sa.Column("pending_changes_submitted_at", sa.DateTime(timezone=True), nullable=True))
        batch.add_column(sa.Column("approved_at", sa.DateTime(timezone=True), nullable=True))
        batch.add_column(sa.Column("updated_at", sa.DateTime(timezone=True), nullable=True))
        batch.add_column(sa.Column("availability_confirmed_at", sa.DateTime(timezone=True), nullable=True))
    op.create_index("ix_boarding_houses_barangay", "boarding_houses", ["barangay"])

    op.create_table(
        "listing_rooms",
        sa.Column("id", sa.Integer(), primary_key=True),
        sa.Column("boarding_house_id", sa.Integer(), sa.ForeignKey("boarding_houses.id", ondelete="CASCADE"), nullable=False),
        sa.Column("room_type", sa.String(60), nullable=False),
        sa.Column("unit", sa.String(10), nullable=False, server_default="room"),
        sa.Column("total_units", sa.Integer(), nullable=True),
        sa.Column("available_units", sa.Integer(), nullable=False, server_default="0"),
        sa.Column("max_occupants", sa.Integer(), nullable=True),
        sa.Column("monthly_price", sa.Numeric(10, 2), nullable=True),
        sa.Column("bed_arrangement", sa.String(120), nullable=False, server_default=""),
        sa.Column("bathroom_arrangement", sa.String(120), nullable=False, server_default=""),
        sa.Column("availability_status", sa.String(20), nullable=False, server_default="Available"),
        sa.Column("sort_order", sa.Integer(), nullable=False, server_default="0"),
        sa.CheckConstraint("available_units >= 0", name="ck_listing_rooms_available_nonnegative"),
        sa.CheckConstraint("total_units IS NULL OR available_units <= total_units", name="ck_listing_rooms_available_le_total"),
    )
    op.create_index("ix_listing_rooms_boarding_house_id", "listing_rooms", ["boarding_house_id"])

    op.create_table(
        "listing_features",
        sa.Column("id", sa.Integer(), primary_key=True),
        sa.Column("boarding_house_id", sa.Integer(), sa.ForeignKey("boarding_houses.id", ondelete="CASCADE"), nullable=False),
        sa.Column("category", sa.String(20), nullable=False),
        sa.Column("value", sa.String(80), nullable=False),
        sa.Column("details", sa.String(300), nullable=False, server_default=""),
        sa.Column("amount", sa.Numeric(10, 2), nullable=True),
        sa.Column("is_custom", sa.Boolean(), nullable=False, server_default=sa.false()),
        sa.UniqueConstraint("boarding_house_id", "category", "value", name="uq_listing_feature"),
    )
    op.create_index("ix_listing_features_boarding_house_id", "listing_features", ["boarding_house_id"])
    op.create_index("ix_listing_features_category_value", "listing_features", ["category", "value"])

    with op.batch_alter_table("house_images") as batch:
        batch.add_column(sa.Column("sort_order", sa.Integer(), nullable=False, server_default="0"))
        batch.add_column(sa.Column("kind", sa.String(20), nullable=False, server_default="property"))
        batch.add_column(sa.Column("caption", sa.String(120), nullable=False, server_default=""))
        batch.add_column(sa.Column("approved", sa.Boolean(), nullable=False, server_default=sa.true()))

    with op.batch_alter_table("inquiries") as batch:
        batch.add_column(sa.Column("room_id", sa.Integer(), nullable=True))
        batch.add_column(sa.Column("room_type", sa.String(60), nullable=False, server_default=""))
        batch.add_column(sa.Column("owner_unread", sa.Boolean(), nullable=False, server_default=sa.true()))
        batch.add_column(sa.Column("renter_unread", sa.Boolean(), nullable=False, server_default=sa.false()))
        batch.create_foreign_key("fk_inquiries_room_id_listing_rooms", "listing_rooms", ["room_id"], ["id"], ondelete="SET NULL")
    op.create_index("ix_inquiries_room_id", "inquiries", ["room_id"])
    op.create_index("ix_inquiries_owner_unread", "inquiries", ["owner_unread"])

    op.create_table(
        "inquiry_messages",
        sa.Column("id", sa.Integer(), primary_key=True),
        sa.Column("inquiry_id", sa.Integer(), sa.ForeignKey("inquiries.id", ondelete="CASCADE"), nullable=False),
        sa.Column("sender_id", sa.Integer(), sa.ForeignKey("users.id", ondelete="CASCADE"), nullable=False),
        sa.Column("message", sa.Text(), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
    )
    op.create_index("ix_inquiry_messages_inquiry_id", "inquiry_messages", ["inquiry_id"])
    op.create_index("ix_inquiry_messages_sender_id", "inquiry_messages", ["sender_id"])
    op.create_index("ix_inquiry_messages_inquiry_created", "inquiry_messages", ["inquiry_id", "created_at"])

    with op.batch_alter_table("notifications") as batch:
        batch.add_column(sa.Column("category", sa.String(30), nullable=False, server_default="report"))
        batch.add_column(sa.Column("boarding_house_id", sa.Integer(), nullable=True))
        batch.add_column(sa.Column("inquiry_id", sa.Integer(), nullable=True))
        batch.create_foreign_key("fk_notifications_boarding_house_id", "boarding_houses", ["boarding_house_id"], ["id"], ondelete="CASCADE")
        batch.create_foreign_key("fk_notifications_inquiry_id", "inquiries", ["inquiry_id"], ["id"], ondelete="CASCADE")
    op.create_index("ix_notifications_boarding_house_id", "notifications", ["boarding_house_id"])
    op.create_index("ix_notifications_inquiry_id", "notifications", ["inquiry_id"])

    with op.batch_alter_table("issue_reports") as batch:
        batch.add_column(sa.Column("boarding_house_id", sa.Integer(), nullable=True))
        batch.create_foreign_key("fk_issue_reports_boarding_house_id", "boarding_houses", ["boarding_house_id"], ["id"], ondelete="SET NULL")
    op.create_index("ix_issue_reports_boarding_house_id", "issue_reports", ["boarding_house_id"])

    _backfill()


def _backfill() -> None:
    bind = op.get_bind()
    now = datetime.now(timezone.utc)
    houses = bind.execute(sa.text(
        "SELECT id, name, location, description, price, available_rooms, room_type, amenities, rules, "
        "curfew_details, safety_features, utility_details, gender_policy, deposit_terms, status, created_at "
        "FROM boarding_houses ORDER BY id"
    )).mappings().all()
    known = {
        "amenity": {o.casefold(): o for o in AMENITY_OPTIONS},
        "bathroom": {o.casefold(): o for o in BATHROOM_OPTIONS},
        "safety": {o.casefold(): o for o in SAFETY_OPTIONS},
        "utility": {o.casefold(): o for o in UTILITY_OPTIONS},
    }
    for house in houses:
        room_type = (house["room_type"] or "").strip()
        if room_type and room_type.casefold() != "not specified":
            # Total room count was never recorded, so it stays unknown instead of guessed.
            bind.execute(sa.text(
                "INSERT INTO listing_rooms (boarding_house_id, room_type, unit, total_units, available_units, "
                "monthly_price, availability_status, sort_order, bed_arrangement, bathroom_arrangement) "
                "VALUES (:h, :t, :u, NULL, :a, :p, :s, 0, '', '')"
            ), {"h": house["id"], "t": room_type[:60], "u": room_unit(room_type), "a": max(house["available_rooms"] or 0, 0),
                "p": house["price"], "s": "Available" if (house["available_rooms"] or 0) > 0 else "Full"})
        features = []
        for value in _split(house["amenities"]):
            # Legacy amenity lists mixed bathroom items in; file them under the right category.
            category = "bathroom" if value.casefold() in known["bathroom"] else "amenity"
            features.append((category, known[category].get(value.casefold(), value)))
        features += [("safety", known["safety"].get(v.casefold(), v)) for v in _split(house["safety_features"])]
        features += [("utility", known["utility"].get(v.casefold(), v)) for v in _split(house["utility_details"])]
        seen = set()
        for category, value in features:
            key = (category, value[:80].casefold())
            if key in seen:
                continue
            seen.add(key)
            bind.execute(sa.text(
                "INSERT INTO listing_features (boarding_house_id, category, value, details, is_custom) "
                "VALUES (:h, :c, :v, '', :custom)"
            ), {"h": house["id"], "c": category, "v": value[:80],
                "custom": value.casefold() not in known.get(category, {})})
        search_text, type_keys = build_search_fields(
            name=house["name"], property_type="Boarding House", room_types=[room_type] if room_type else [],
            gender_policy=house["gender_policy"] or "",
            text_parts=[house["location"], house["description"], house["amenities"], house["rules"],
                        house["curfew_details"], house["safety_features"], house["utility_details"]],
        )
        approved_at = bind.execute(sa.text(
            "SELECT max(created_at) FROM listing_moderation_events WHERE boarding_house_id = :h AND status IN ('Approved', 'Active')"
        ), {"h": house["id"]}).scalar()
        if approved_at is None and house["status"] in ("Approved", "Active"):
            approved_at = house["created_at"]
        bind.execute(sa.text(
            "UPDATE boarding_houses SET search_text = :s, type_keys = :k, approved_at = :a, updated_at = :u WHERE id = :h"
        ), {"s": search_text, "k": type_keys, "a": approved_at, "u": house["created_at"] or now, "h": house["id"]})

    # Keep existing photo order (upload order) explicit.
    for image in bind.execute(sa.text("SELECT id, boarding_house_id FROM house_images ORDER BY boarding_house_id, id")).mappings().all():
        bind.execute(sa.text(
            "UPDATE house_images SET sort_order = (SELECT count(*) FROM house_images i2 "
            "WHERE i2.boarding_house_id = :h AND i2.id < :i) WHERE id = :i"
        ), {"h": image["boarding_house_id"], "i": image["id"]})

    # Turn existing inquiry text into conversation messages; answered inquiries are already read.
    inquiries = bind.execute(sa.text(
        "SELECT q.id, q.renter_id, q.message, q.response, q.status, q.created_at, q.updated_at, h.owner_id "
        "FROM inquiries q JOIN boarding_houses h ON h.id = q.boarding_house_id ORDER BY q.id"
    )).mappings().all()
    for inquiry in inquiries:
        bind.execute(sa.text(
            "INSERT INTO inquiry_messages (inquiry_id, sender_id, message, created_at) VALUES (:q, :s, :m, :c)"
        ), {"q": inquiry["id"], "s": inquiry["renter_id"], "m": inquiry["message"], "c": inquiry["created_at"] or now})
        if inquiry["response"]:
            bind.execute(sa.text(
                "INSERT INTO inquiry_messages (inquiry_id, sender_id, message, created_at) VALUES (:q, :s, :m, :c)"
            ), {"q": inquiry["id"], "s": inquiry["owner_id"], "m": inquiry["response"], "c": inquiry["updated_at"] or now})
        bind.execute(sa.text(
            "UPDATE inquiries SET owner_unread = :o WHERE id = :q"
        ), {"o": inquiry["status"] == "open", "q": inquiry["id"]})


def downgrade() -> None:
    op.drop_index("ix_issue_reports_boarding_house_id", table_name="issue_reports")
    with op.batch_alter_table("issue_reports") as batch:
        batch.drop_constraint("fk_issue_reports_boarding_house_id", type_="foreignkey")
        batch.drop_column("boarding_house_id")
    op.drop_index("ix_notifications_inquiry_id", table_name="notifications")
    op.drop_index("ix_notifications_boarding_house_id", table_name="notifications")
    with op.batch_alter_table("notifications") as batch:
        batch.drop_constraint("fk_notifications_inquiry_id", type_="foreignkey")
        batch.drop_constraint("fk_notifications_boarding_house_id", type_="foreignkey")
        for column in ("inquiry_id", "boarding_house_id", "category"):
            batch.drop_column(column)
    op.drop_table("inquiry_messages")
    op.drop_index("ix_inquiries_owner_unread", table_name="inquiries")
    op.drop_index("ix_inquiries_room_id", table_name="inquiries")
    with op.batch_alter_table("inquiries") as batch:
        batch.drop_constraint("fk_inquiries_room_id_listing_rooms", type_="foreignkey")
        for column in ("renter_unread", "owner_unread", "room_type", "room_id"):
            batch.drop_column(column)
    with op.batch_alter_table("house_images") as batch:
        for column in ("approved", "caption", "kind", "sort_order"):
            batch.drop_column(column)
    op.drop_table("listing_features")
    op.drop_table("listing_rooms")
    op.drop_index("ix_boarding_houses_barangay", table_name="boarding_houses")
    with op.batch_alter_table("boarding_houses") as batch:
        for column in ("availability_confirmed_at", "updated_at", "approved_at", "pending_changes_submitted_at",
                       "pending_changes", "type_keys", "search_text", "other_charges", "advance_payment",
                       "security_deposit", "daily_rent", "weekly_rent", "contact_email", "contact_number",
                       "contact_person", "landmark", "barangay", "management_type", "property_type"):
            batch.drop_column(column)
