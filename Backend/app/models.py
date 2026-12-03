from datetime import datetime, timezone
from decimal import Decimal
from sqlalchemy import JSON, Boolean, CheckConstraint, DateTime, ForeignKey, Index, Integer, Numeric, String, Text, UniqueConstraint, false, true
from sqlalchemy.orm import Mapped, mapped_column, relationship
from .database import Base


def utcnow() -> datetime:
    return datetime.now(timezone.utc)


class User(Base):
    __tablename__ = "users"
    id: Mapped[int] = mapped_column(primary_key=True)
    full_name: Mapped[str] = mapped_column(String(120))
    username: Mapped[str] = mapped_column(String(40), unique=True, index=True)
    email: Mapped[str] = mapped_column(String(254), unique=True, index=True)
    contact_number: Mapped[str | None] = mapped_column(String(32), nullable=True)
    profile_photo_path: Mapped[str | None] = mapped_column(String(300), nullable=True)
    password_hash: Mapped[str] = mapped_column(String(255))
    role: Mapped[str] = mapped_column(String(16), default="renter")
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)
    listings: Mapped[list["BoardingHouse"]] = relationship(back_populates="owner")
    favorites: Mapped[list["Favorite"]] = relationship(back_populates="user", cascade="all, delete-orphan")
    inquiries: Mapped[list["Inquiry"]] = relationship(back_populates="renter", cascade="all, delete-orphan")
    issue_reports: Mapped[list["IssueReport"]] = relationship(back_populates="reporter", foreign_keys="IssueReport.user_id")
    report_messages: Mapped[list["IssueReportMessage"]] = relationship(back_populates="sender", foreign_keys="IssueReportMessage.sender_id")
    notifications: Mapped[list["Notification"]] = relationship(back_populates="recipient", cascade="all, delete-orphan")

    @property
    def profile_photo_url(self) -> str | None:
        return f"/uploads/{self.profile_photo_path}" if self.profile_photo_path else None


class BoardingHouse(Base):
    __tablename__ = "boarding_houses"
    id: Mapped[int] = mapped_column(primary_key=True)
    owner_id: Mapped[int] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    name: Mapped[str] = mapped_column(String(160), index=True)
    location: Mapped[str] = mapped_column(String(240), index=True)
    description: Mapped[str] = mapped_column(Text, default="")
    price: Mapped[Decimal] = mapped_column(Numeric(10, 2))
    available_rooms: Mapped[int] = mapped_column(Integer, default=0)
    room_type: Mapped[str] = mapped_column(String(40), default="Not specified")
    amenities: Mapped[str] = mapped_column(Text, default="")
    rules: Mapped[str] = mapped_column(Text, default="")
    curfew_details: Mapped[str] = mapped_column(Text, default="")
    safety_features: Mapped[str] = mapped_column(Text, default="")
    utility_details: Mapped[str] = mapped_column(Text, default="")
    gender_policy: Mapped[str] = mapped_column(String(100), default="")
    deposit_terms: Mapped[str] = mapped_column(Text, default="")
    campus_distance_km: Mapped[Decimal | None] = mapped_column(Numeric(8, 2), nullable=True)
    status: Mapped[str] = mapped_column(String(20), default="Pending", index=True)
    rejection_reason: Mapped[str | None] = mapped_column(Text, nullable=True)
    latitude: Mapped[float | None] = mapped_column(Numeric(10, 7), nullable=True)
    longitude: Mapped[float | None] = mapped_column(Numeric(10, 7), nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)
    # Structured listing details (revision 0007). Legacy text columns above stay in sync
    # so older API clients and the KNN feature builder keep working.
    property_type: Mapped[str] = mapped_column(String(60), default="Boarding House", server_default="Boarding House")
    management_type: Mapped[str] = mapped_column(String(60), default="", server_default="")
    barangay: Mapped[str] = mapped_column(String(80), default="", server_default="", index=True)
    landmark: Mapped[str] = mapped_column(String(200), default="", server_default="")
    contact_person: Mapped[str] = mapped_column(String(120), default="", server_default="")
    contact_number: Mapped[str] = mapped_column(String(32), default="", server_default="")
    contact_email: Mapped[str] = mapped_column(String(254), default="", server_default="")
    weekly_rent: Mapped[Decimal | None] = mapped_column(Numeric(10, 2), nullable=True)
    daily_rent: Mapped[Decimal | None] = mapped_column(Numeric(10, 2), nullable=True)
    security_deposit: Mapped[Decimal | None] = mapped_column(Numeric(10, 2), nullable=True)
    advance_payment: Mapped[Decimal | None] = mapped_column(Numeric(10, 2), nullable=True)
    other_charges: Mapped[str] = mapped_column(Text, default="", server_default="")
    # Derived, lowercase search text and canonical room/property/gender keys.
    search_text: Mapped[str] = mapped_column(Text, default="", server_default="")
    type_keys: Mapped[str] = mapped_column(String(400), default="", server_default="")
    # Moderation: edits to a live listing are staged here until an administrator reviews them.
    pending_changes: Mapped[dict | None] = mapped_column(JSON(none_as_null=True), nullable=True)
    pending_changes_submitted_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    approved_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    updated_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    availability_confirmed_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    owner: Mapped[User] = relationship(back_populates="listings")
    rooms: Mapped[list["ListingRoom"]] = relationship(back_populates="boarding_house", cascade="all, delete-orphan", order_by="ListingRoom.sort_order")
    features: Mapped[list["ListingFeature"]] = relationship(back_populates="boarding_house", cascade="all, delete-orphan", order_by="ListingFeature.id")
    favorites: Mapped[list["Favorite"]] = relationship(back_populates="boarding_house", cascade="all, delete-orphan")
    inquiries: Mapped[list["Inquiry"]] = relationship(back_populates="boarding_house", cascade="all, delete-orphan")
    images: Mapped[list["HouseImage"]] = relationship(back_populates="boarding_house", cascade="all, delete-orphan", order_by="(HouseImage.sort_order, HouseImage.id)")
    moderation_events: Mapped[list["ListingModerationEvent"]] = relationship(back_populates="boarding_house", cascade="all, delete-orphan")


class Favorite(Base):
    __tablename__ = "favorites"
    __table_args__ = (UniqueConstraint("user_id", "boarding_house_id", name="uq_favorite_user_house"),)
    id: Mapped[int] = mapped_column(primary_key=True)
    user_id: Mapped[int] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    boarding_house_id: Mapped[int] = mapped_column(ForeignKey("boarding_houses.id", ondelete="CASCADE"), index=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)
    user: Mapped[User] = relationship(back_populates="favorites")
    boarding_house: Mapped[BoardingHouse] = relationship(back_populates="favorites")


class Inquiry(Base):
    __tablename__ = "inquiries"
    id: Mapped[int] = mapped_column(primary_key=True)
    boarding_house_id: Mapped[int] = mapped_column(ForeignKey("boarding_houses.id", ondelete="CASCADE"), index=True)
    renter_id: Mapped[int] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    message: Mapped[str] = mapped_column(Text)
    response: Mapped[str | None] = mapped_column(Text, nullable=True)
    status: Mapped[str] = mapped_column(String(16), default="open", index=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)
    updated_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow, onupdate=utcnow)
    # The room type the renter asked about; room_id clears if the owner removes that room type.
    room_id: Mapped[int | None] = mapped_column(ForeignKey("listing_rooms.id", ondelete="SET NULL"), nullable=True, index=True)
    room_type: Mapped[str] = mapped_column(String(60), default="", server_default="")
    owner_unread: Mapped[bool] = mapped_column(Boolean, default=True, server_default=true(), index=True)
    renter_unread: Mapped[bool] = mapped_column(Boolean, default=False, server_default=false())
    renter: Mapped[User] = relationship(back_populates="inquiries")
    boarding_house: Mapped[BoardingHouse] = relationship(back_populates="inquiries")
    messages: Mapped[list["InquiryMessage"]] = relationship(back_populates="inquiry", cascade="all, delete-orphan", order_by="(InquiryMessage.created_at, InquiryMessage.id)")


class HouseImage(Base):
    __tablename__ = "house_images"
    id: Mapped[int] = mapped_column(primary_key=True)
    boarding_house_id: Mapped[int] = mapped_column(ForeignKey("boarding_houses.id", ondelete="CASCADE"), index=True)
    uploaded_by: Mapped[int] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    relative_path: Mapped[str] = mapped_column(String(300), unique=True)
    content_type: Mapped[str] = mapped_column(String(40))
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)
    sort_order: Mapped[int] = mapped_column(Integer, default=0, server_default="0")
    kind: Mapped[str] = mapped_column(String(20), default="property", server_default="property")
    caption: Mapped[str] = mapped_column(String(120), default="", server_default="")
    # Photos added to a live listing stay hidden from renters until an administrator approves them.
    approved: Mapped[bool] = mapped_column(Boolean, default=True, server_default=true())
    boarding_house: Mapped[BoardingHouse] = relationship(back_populates="images")


class ListingModerationEvent(Base):
    __tablename__ = "listing_moderation_events"
    id: Mapped[int] = mapped_column(primary_key=True)
    boarding_house_id: Mapped[int] = mapped_column(ForeignKey("boarding_houses.id", ondelete="CASCADE"), index=True)
    moderator_id: Mapped[int] = mapped_column(ForeignKey("users.id", ondelete="RESTRICT"), index=True)
    previous_status: Mapped[str] = mapped_column(String(20))
    status: Mapped[str] = mapped_column(String(20))
    reason: Mapped[str | None] = mapped_column(Text, nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)
    boarding_house: Mapped[BoardingHouse] = relationship(back_populates="moderation_events")


class IssueReport(Base):
    __tablename__ = "issue_reports"
    __table_args__ = (
        CheckConstraint("status IN ('Pending', 'Under Review', 'Resolved', 'Rejected')", name="ck_issue_reports_status"),
        Index("ix_issue_reports_user_created", "user_id", "created_at"),
        Index("ix_issue_reports_status_created", "status", "created_at"),
    )
    id: Mapped[int] = mapped_column(primary_key=True)
    reference_number: Mapped[str] = mapped_column(String(24), unique=True, index=True)
    user_id: Mapped[int] = mapped_column(ForeignKey("users.id", ondelete="RESTRICT"), index=True)
    category: Mapped[str] = mapped_column(String(60), index=True)
    subject: Mapped[str] = mapped_column(String(100))
    description: Mapped[str] = mapped_column(Text)
    attachment_path: Mapped[str | None] = mapped_column(String(300), nullable=True)
    attachment_filename: Mapped[str | None] = mapped_column(String(160), nullable=True)
    # Set when a user reports a specific listing as inaccurate or suspicious.
    boarding_house_id: Mapped[int | None] = mapped_column(ForeignKey("boarding_houses.id", ondelete="SET NULL"), nullable=True, index=True)
    status: Mapped[str] = mapped_column(String(20), default="Pending", index=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow, index=True)
    updated_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow, onupdate=utcnow)
    resolved_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    reporter: Mapped[User] = relationship(back_populates="issue_reports", foreign_keys=[user_id])
    messages: Mapped[list["IssueReportMessage"]] = relationship(back_populates="report", cascade="all, delete-orphan", order_by="IssueReportMessage.created_at")
    history: Mapped[list["IssueReportHistory"]] = relationship(back_populates="report", cascade="all, delete-orphan", order_by="IssueReportHistory.created_at")
    notifications: Mapped[list["Notification"]] = relationship(back_populates="report", cascade="all, delete-orphan")


class IssueReportMessage(Base):
    __tablename__ = "issue_report_messages"
    __table_args__ = (Index("ix_issue_report_messages_report_created", "report_id", "created_at"),)
    id: Mapped[int] = mapped_column(primary_key=True)
    report_id: Mapped[int] = mapped_column(ForeignKey("issue_reports.id", ondelete="CASCADE"), index=True)
    sender_id: Mapped[int] = mapped_column(ForeignKey("users.id", ondelete="RESTRICT"), index=True)
    message: Mapped[str] = mapped_column(Text)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow, index=True)
    report: Mapped[IssueReport] = relationship(back_populates="messages")
    sender: Mapped[User] = relationship(back_populates="report_messages", foreign_keys=[sender_id])


class IssueReportHistory(Base):
    __tablename__ = "issue_report_history"
    __table_args__ = (Index("ix_issue_report_history_report_created", "report_id", "created_at"),)
    id: Mapped[int] = mapped_column(primary_key=True)
    report_id: Mapped[int] = mapped_column(ForeignKey("issue_reports.id", ondelete="CASCADE"), index=True)
    changed_by: Mapped[int] = mapped_column(ForeignKey("users.id", ondelete="RESTRICT"), index=True)
    previous_status: Mapped[str | None] = mapped_column(String(20), nullable=True)
    new_status: Mapped[str] = mapped_column(String(20))
    remarks: Mapped[str | None] = mapped_column(Text, nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow, index=True)
    report: Mapped[IssueReport] = relationship(back_populates="history")


class Notification(Base):
    __tablename__ = "notifications"
    __table_args__ = (Index("ix_notifications_recipient_created", "recipient_id", "created_at"),)
    id: Mapped[int] = mapped_column(primary_key=True)
    recipient_id: Mapped[int] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    title: Mapped[str] = mapped_column(String(120))
    message: Mapped[str] = mapped_column(String(500))
    report_id: Mapped[int | None] = mapped_column(ForeignKey("issue_reports.id", ondelete="CASCADE"), nullable=True, index=True)
    category: Mapped[str] = mapped_column(String(30), default="report", server_default="report")
    boarding_house_id: Mapped[int | None] = mapped_column(ForeignKey("boarding_houses.id", ondelete="CASCADE"), nullable=True, index=True)
    inquiry_id: Mapped[int | None] = mapped_column(ForeignKey("inquiries.id", ondelete="CASCADE"), nullable=True, index=True)
    read_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow, index=True)
    recipient: Mapped[User] = relationship(back_populates="notifications")
    report: Mapped[IssueReport | None] = relationship(back_populates="notifications")


class ListingRoom(Base):
    """One room type offered by a listing, with its own price, capacity, and availability."""
    __tablename__ = "listing_rooms"
    __table_args__ = (
        CheckConstraint("available_units >= 0", name="ck_listing_rooms_available_nonnegative"),
        CheckConstraint("total_units IS NULL OR available_units <= total_units", name="ck_listing_rooms_available_le_total"),
    )
    id: Mapped[int] = mapped_column(primary_key=True)
    boarding_house_id: Mapped[int] = mapped_column(ForeignKey("boarding_houses.id", ondelete="CASCADE"), index=True)
    room_type: Mapped[str] = mapped_column(String(60))
    unit: Mapped[str] = mapped_column(String(10), default="room", server_default="room")  # room | bed
    total_units: Mapped[int | None] = mapped_column(Integer, nullable=True)
    available_units: Mapped[int] = mapped_column(Integer, default=0, server_default="0")
    max_occupants: Mapped[int | None] = mapped_column(Integer, nullable=True)
    monthly_price: Mapped[Decimal | None] = mapped_column(Numeric(10, 2), nullable=True)
    bed_arrangement: Mapped[str] = mapped_column(String(120), default="", server_default="")
    bathroom_arrangement: Mapped[str] = mapped_column(String(120), default="", server_default="")
    availability_status: Mapped[str] = mapped_column(String(20), default="Available", server_default="Available")
    sort_order: Mapped[int] = mapped_column(Integer, default=0, server_default="0")
    boarding_house: Mapped[BoardingHouse] = relationship(back_populates="rooms")


class ListingFeature(Base):
    """A selected amenity, bathroom facility, utility, safety feature, house rule, or nearby place."""
    __tablename__ = "listing_features"
    __table_args__ = (
        UniqueConstraint("boarding_house_id", "category", "value", name="uq_listing_feature"),
        Index("ix_listing_features_category_value", "category", "value"),
    )
    id: Mapped[int] = mapped_column(primary_key=True)
    boarding_house_id: Mapped[int] = mapped_column(ForeignKey("boarding_houses.id", ondelete="CASCADE"), index=True)
    category: Mapped[str] = mapped_column(String(20))
    value: Mapped[str] = mapped_column(String(80))
    details: Mapped[str] = mapped_column(String(300), default="", server_default="")
    amount: Mapped[Decimal | None] = mapped_column(Numeric(10, 2), nullable=True)
    is_custom: Mapped[bool] = mapped_column(Boolean, default=False, server_default=false())
    boarding_house: Mapped[BoardingHouse] = relationship(back_populates="features")


class InquiryMessage(Base):
    """A message in an inquiry conversation between the renter and the listing owner."""
    __tablename__ = "inquiry_messages"
    __table_args__ = (Index("ix_inquiry_messages_inquiry_created", "inquiry_id", "created_at"),)
    id: Mapped[int] = mapped_column(primary_key=True)
    inquiry_id: Mapped[int] = mapped_column(ForeignKey("inquiries.id", ondelete="CASCADE"), index=True)
    sender_id: Mapped[int] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    message: Mapped[str] = mapped_column(Text)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)
    inquiry: Mapped[Inquiry] = relationship(back_populates="messages")
    sender: Mapped[User] = relationship()
