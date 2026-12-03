from datetime import datetime
from decimal import Decimal
from typing import Annotated, Literal
from pydantic import BaseModel, ConfigDict, EmailStr, Field, model_validator


class RegisterIn(BaseModel):
    full_name: str = Field(min_length=2, max_length=120)
    contact_number: str | None = Field(default=None, min_length=7, max_length=32, pattern=r"^[+0-9() .-]{7,32}$")
    username: str | None = Field(default=None, min_length=3, max_length=40, pattern=r"^[A-Za-z0-9_.-]+$")
    email: EmailStr
    password: str = Field(min_length=8, max_length=128)
    role: Literal["renter", "owner"] = "renter"


class LoginIn(BaseModel):
    identifier: str = Field(min_length=3, max_length=254)
    password: str = Field(min_length=1, max_length=128)


class UserOut(BaseModel):
    id: int
    full_name: str
    username: str
    email: EmailStr
    contact_number: str | None = None
    profile_photo_url: str | None = None
    role: str
    created_at: datetime
    model_config = ConfigDict(from_attributes=True)


class UserPatch(BaseModel):
    full_name: str | None = Field(default=None, min_length=2, max_length=120)
    username: str | None = Field(default=None, min_length=3, max_length=40, pattern=r"^[A-Za-z0-9_.-]+$")
    email: EmailStr | None = None
    contact_number: str | None = Field(default=None, min_length=7, max_length=32, pattern=r"^[+0-9() .-]{7,32}$")


class PasswordChange(BaseModel):
    current_password: str = Field(min_length=1, max_length=128)
    new_password: str = Field(min_length=8, max_length=128)


class TokenOut(BaseModel):
    access_token: str
    token_type: str = "bearer"
    user: UserOut


FeatureCategory = Literal["amenity", "bathroom", "utility", "safety", "rule", "accessibility"]
AvailabilityStatus = Literal["Available", "Limited", "Full", "Not Available"]
Money = Annotated[Decimal, Field(ge=0, le=10_000_000, max_digits=10, decimal_places=2)]


class RoomIn(BaseModel):
    id: int | None = None  # keep the id when editing so inquiries stay linked to the room type
    room_type: str = Field(min_length=1, max_length=60)
    total_units: int | None = Field(default=None, ge=0, le=10000)
    available_units: int = Field(default=0, ge=0, le=10000)
    max_occupants: int | None = Field(default=None, ge=1, le=100)
    monthly_price: Money | None = None
    bed_arrangement: str = Field(default="", max_length=120)
    bathroom_arrangement: str = Field(default="", max_length=120)
    availability_status: AvailabilityStatus | None = None

    @model_validator(mode="after")
    def available_within_total(self):
        self.room_type = " ".join(self.room_type.split())
        if not self.room_type:
            raise ValueError("Room type is required")
        if self.total_units is not None and self.available_units > self.total_units:
            raise ValueError(f"{self.room_type}: available cannot exceed the total")
        if self.monthly_price is not None and self.monthly_price <= 0:
            raise ValueError(f"{self.room_type}: monthly price must be greater than zero")
        return self


class RoomOut(BaseModel):
    id: int
    room_type: str
    room_key: str | None
    unit: str
    total_units: int | None
    available_units: int
    max_occupants: int | None
    monthly_price: Decimal | None
    bed_arrangement: str
    bathroom_arrangement: str
    availability_status: str


class FeatureIn(BaseModel):
    value: str = Field(min_length=1, max_length=80)
    details: str = Field(default="", max_length=300)
    amount: Money | None = None


class FeatureOut(FeatureIn):
    is_custom: bool = False


class ImageOut(BaseModel):
    id: int
    url: str
    sort_order: int
    kind: str
    caption: str
    approved: bool


_LISTING_TEXT_LIMITS = dict(
    description=5000, rules=5000, curfew_details=500, gender_policy=100, deposit_terms=1000,
    other_charges=2000,
)


class _HouseFields(BaseModel):
    """Fields shared by create and update. Every field is optional on update."""
    name: str | None = Field(default=None, min_length=2, max_length=160)
    location: str | None = Field(default=None, min_length=2, max_length=240)
    description: str | None = Field(default=None, max_length=5000)
    price: Money | None = None
    available_rooms: int | None = Field(default=None, ge=0, le=10000)
    room_type: str | None = Field(default=None, max_length=60)
    amenities: list[Annotated[str, Field(max_length=80)]] | None = Field(default=None, max_length=60)
    rules: str | None = Field(default=None, max_length=5000)
    curfew_details: str | None = Field(default=None, max_length=500)
    safety_features: list[Annotated[str, Field(max_length=80)]] | None = Field(default=None, max_length=40)
    utility_details: list[Annotated[str, Field(max_length=80)]] | None = Field(default=None, max_length=40)
    gender_policy: str | None = Field(default=None, max_length=100)
    deposit_terms: str | None = Field(default=None, max_length=1000)
    campus_distance_km: Decimal | None = Field(default=None, ge=0, le=1000, max_digits=8, decimal_places=2)
    latitude: float | None = Field(default=None, ge=-90, le=90)
    longitude: float | None = Field(default=None, ge=-180, le=180)
    property_type: str | None = Field(default=None, min_length=2, max_length=60)
    management_type: str | None = Field(default=None, max_length=60)
    barangay: str | None = Field(default=None, max_length=80)
    landmark: str | None = Field(default=None, max_length=200)
    contact_person: str | None = Field(default=None, max_length=120)
    contact_number: str | None = Field(default=None, max_length=32, pattern=r"^$|^[+0-9() .-]{7,32}$")
    contact_email: EmailStr | Literal[""] | None = None
    weekly_rent: Money | None = None
    daily_rent: Money | None = None
    security_deposit: Money | None = None
    advance_payment: Money | None = None
    other_charges: str | None = Field(default=None, max_length=2000)
    rooms: list[RoomIn] | None = Field(default=None, max_length=20)
    features: dict[FeatureCategory, list[FeatureIn]] | None = None

    @model_validator(mode="after")
    def check_structure(self):
        fields = self.model_fields_set
        if ("latitude" in fields) != ("longitude" in fields) or (self.latitude is None) != (self.longitude is None):
            raise ValueError("Latitude and longitude must be provided together")
        if self.rooms is not None:
            names = [room.room_type.casefold() for room in self.rooms]
            if len(names) != len(set(names)):
                raise ValueError("Each room type can be listed only once; edit the existing entry instead")
        if self.features is not None:
            for category, items in self.features.items():
                if len(items) > 60:
                    raise ValueError(f"Too many {category} entries")
                values = [item.value.strip().casefold() for item in items]
                if len(values) != len(set(values)):
                    raise ValueError(f"Duplicate {category} entries")
            rules = {item.value.strip().casefold() for item in self.features.get("rule", [])}
            from .vocabulary import CONFLICTING_RULES
            for first, second in CONFLICTING_RULES:
                if first.casefold() in rules and second.casefold() in rules:
                    raise ValueError(f'House rules "{first}" and "{second}" contradict each other')
        return self


class HouseIn(_HouseFields):
    name: str = Field(min_length=2, max_length=160)
    location: str = Field(min_length=2, max_length=240)
    # Owners may save drafts or submit for moderation, but cannot publish listings.
    status: Literal["Draft", "Pending"] = "Pending"


class HousePatch(_HouseFields):
    # Owners may submit a draft/rejected listing for review, or pause/resume an approved one.
    status: Literal["Pending", "Approved", "Unavailable"] | None = None
    # Owners confirm availability is still accurate without changing anything else.
    confirm_availability: bool | None = None


class AvailabilityRoomIn(BaseModel):
    id: int
    available_units: int = Field(ge=0, le=10000)
    availability_status: AvailabilityStatus | None = None


class AvailabilityPatch(BaseModel):
    """Quick availability update that never needs administrator review."""
    rooms: list[AvailabilityRoomIn] = Field(default_factory=list, max_length=20)
    available_rooms: int | None = Field(default=None, ge=0, le=10000)


class ImageOrderIn(BaseModel):
    image_ids: list[int] = Field(min_length=1, max_length=50)


class ImagePatch(BaseModel):
    kind: Literal["property", "room"] | None = None
    caption: str | None = Field(default=None, max_length=120)


class HouseOut(BaseModel):
    id: int
    owner_id: int
    name: str
    location: str
    description: str
    price: Decimal
    available_rooms: int
    room_type: str
    amenities: list[str]
    rules: str
    curfew_details: str
    safety_features: list[str]
    utility_details: list[str]
    gender_policy: str
    deposit_terms: str
    campus_distance_km: Decimal | None
    status: str
    rejection_reason: str | None = None
    latitude: float | None
    longitude: float | None
    created_at: datetime
    image_urls: list[str] = Field(default_factory=list)
    # Structured details (revision 0007)
    property_type: str = "Boarding House"
    management_type: str = ""
    barangay: str = ""
    landmark: str = ""
    contact_person: str = ""
    contact_number: str = ""
    contact_email: str = ""
    weekly_rent: Decimal | None = None
    daily_rent: Decimal | None = None
    security_deposit: Decimal | None = None
    advance_payment: Decimal | None = None
    other_charges: str = ""
    rooms: list[RoomOut] = Field(default_factory=list)
    features: dict[str, list[FeatureOut]] = Field(default_factory=dict)
    room_types: list[str] = Field(default_factory=list)
    type_keys: list[str] = Field(default_factory=list)
    images: list[ImageOut] = Field(default_factory=list)
    cover_image_url: str | None = None
    min_price: Decimal | None = None
    max_price: Decimal | None = None
    total_units: int | None = None
    approved_at: datetime | None = None
    updated_at: datetime | None = None
    availability_confirmed_at: datetime | None = None
    has_pending_changes: bool = False
    # Visible only to the owner and administrators.
    pending_changes: dict | None = None
    pending_changes_submitted_at: datetime | None = None
    owner_name: str | None = None
    completeness: list[str] = Field(default_factory=list)
    unread_inquiries: int | None = None
    open_inquiries: int | None = None
    distance_km: float | None = None
    relevance: float | None = None
    possible_duplicate_ids: list[int] = Field(default_factory=list)


class RecommendationOut(HouseOut):
    match_reasons: list[str] = Field(default_factory=list)


class InquiryIn(BaseModel):
    message: str = Field(min_length=1, max_length=5000)
    room_id: int | None = None

    @model_validator(mode="after")
    def not_blank(self):
        if not self.message.strip():
            raise ValueError("Write a message before sending")
        return self


class InquiryResponseIn(BaseModel):
    response: str = Field(min_length=1, max_length=5000)


class InquiryMessageIn(BaseModel):
    message: str = Field(min_length=1, max_length=5000)

    @model_validator(mode="after")
    def not_blank(self):
        if not self.message.strip():
            raise ValueError("Write a message before sending")
        return self


class InquiryStatusIn(BaseModel):
    status: Literal["accepted", "declined", "closed", "cancelled", "open"]
    note: str | None = Field(default=None, max_length=1000)


class InquiryMessageOut(BaseModel):
    id: int
    sender_id: int
    sender_name: str
    sender_role: str
    message: str
    created_at: datetime


InquiryStatus = Literal["open", "answered", "accepted", "declined", "closed", "cancelled"]


class InquiryOut(BaseModel):
    id: int
    boarding_house_id: int
    house_name: str
    house_thumbnail_url: str | None = None
    house_status: str | None = None
    owner_id: int
    renter_id: int
    renter_name: str
    renter_email: EmailStr
    renter_contact_number: str | None = None
    room_id: int | None = None
    room_type: str = ""
    message: str
    response: str | None
    status: InquiryStatus
    status_label: str
    created_at: datetime
    updated_at: datetime | None = None
    unread: bool = False
    last_message_at: datetime | None = None
    last_message_preview: str | None = None
    message_count: int = 0
    messages: list[InquiryMessageOut] | None = None


class InquiryCountOut(BaseModel):
    boarding_house_id: int
    house_name: str
    unread: int
    open: int
    total: int


class ChangeReviewIn(BaseModel):
    reason: str | None = Field(default=None, max_length=2000)


class AdminUserOut(UserOut):
    pass


class AdminSummary(BaseModel):
    listings_with_pending_changes: int = 0
    suspended_listings: int = 0
    rejected_listings: int = 0
    users: int
    renters: int
    owners: int
    owners_with_listings: int
    listings: int
    active_listings: int
    inquiries: int
    pending_listings: int
    pending_reports: int


class AdminActivityOut(BaseModel):
    event_key: str
    actor_id: int
    actor_name: str
    actor_role: str
    action: str
    target_type: Literal["listing", "report"]
    target_id: int
    target_label: str
    previous_value: str | None = None
    new_value: str | None = None
    description: str | None = None
    created_at: datetime


class AdminActivityPageOut(BaseModel):
    items: list[AdminActivityOut]
    total: int
    page: int
    page_size: int


class ListingStatusIn(BaseModel):
    # "Suspended" hides a listing until an administrator lifts it; owners cannot resume it.
    status: Literal["Approved", "Rejected", "Pending", "Draft", "Suspended"]
    reason: str | None = Field(default=None, max_length=2000)

    @model_validator(mode="after")
    def rejected_requires_reason(self):
        if self.status == "Rejected" and not (self.reason or "").strip():
            raise ValueError("A rejection reason is required")
        return self


IssueReportStatus = Literal["Pending", "Under Review", "Resolved", "Rejected"]


class IssueReportStatusIn(BaseModel):
    status: IssueReportStatus
    remarks: str | None = Field(default=None, max_length=1000)

    @model_validator(mode="after")
    def rejected_requires_reason(self):
        if self.status == "Rejected" and not (self.remarks or "").strip():
            raise ValueError("A rejection reason is required")
        return self


class IssueReportMessageIn(BaseModel):
    message: str = Field(min_length=1, max_length=2000)

    @model_validator(mode="after")
    def message_must_not_be_blank(self):
        if not self.message.strip():
            raise ValueError("A message cannot be blank")
        return self


class IssueReportMessageOut(BaseModel):
    id: int
    sender_id: int
    sender_name: str
    sender_role: str
    message: str
    created_at: datetime


class IssueReportHistoryOut(BaseModel):
    id: int
    changed_by: int
    changed_by_name: str
    previous_status: str | None
    new_status: str
    remarks: str | None
    created_at: datetime


class IssueReportOut(BaseModel):
    id: int
    reference_number: str
    user_id: int
    category: str
    subject: str
    description: str
    attachment_url: str | None
    attachment_filename: str | None
    boarding_house_id: int | None = None
    boarding_house_name: str | None = None
    status: IssueReportStatus
    created_at: datetime
    updated_at: datetime
    resolved_at: datetime | None
    reporter_name: str | None = None
    reporter_username: str | None = None
    reporter_role: str | None = None


class IssueReportDetailOut(IssueReportOut):
    reporter_name: str | None = None
    reporter_username: str | None = None
    reporter_email: EmailStr | None = None
    reporter_role: str | None = None
    messages: list[IssueReportMessageOut] = Field(default_factory=list)
    history: list[IssueReportHistoryOut] = Field(default_factory=list)


class IssueReportPageOut(BaseModel):
    items: list[IssueReportOut]
    total: int
    page: int
    page_size: int


class IssueReportStatistics(BaseModel):
    total: int
    pending: int
    under_review: int
    resolved: int
    rejected: int


class NotificationOut(BaseModel):
    id: int
    recipient_id: int
    title: str
    message: str
    report_id: int | None
    category: str = "report"
    boarding_house_id: int | None = None
    inquiry_id: int | None = None
    read_at: datetime | None
    created_at: datetime
    model_config = ConfigDict(from_attributes=True)
