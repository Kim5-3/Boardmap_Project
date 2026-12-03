-- =============================================================================
-- BoardMap - 01_schema.sql : complete database schema (13 tables + alembic_version)
-- =============================================================================
-- Generated from the live database (Alembic revision 0007_structured_listings),
-- so it matches exactly what the FastAPI app uses.
--
-- PURPOSE: build the BoardMap schema in a NEW, EMPTY database (fresh install, or to
-- show the full DDL in the defense). It REFUSES to run on a database that already
-- has BoardMap tables, so it can never damage the live database.
--
-- Run:  psql -U postgres -d <new_empty_database> -f 01_schema.sql
--
-- Day-to-day development still uses Alembic (`alembic upgrade head`); this file is
-- the reviewed SQL equivalent of migrations 0001-0007.
-- =============================================================================

\set ON_ERROR_STOP on
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;

DO $$
BEGIN
    IF to_regclass('public.users') IS NOT NULL OR to_regclass('public.boarding_houses') IS NOT NULL THEN
        RAISE EXCEPTION '01_schema.sql: BoardMap tables already exist in this database. Aborting without changes.';
    END IF;
END
$$;

BEGIN;

-- Dumped from database version 18.6
-- Dumped by pg_dump version 18.6

--
-- Name: public; Type: SCHEMA; Schema: -; Owner: -
--

--
-- Name: alembic_version; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.alembic_version (
    version_num character varying(32) NOT NULL
);

--
-- Name: boarding_houses; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.boarding_houses (
    id integer NOT NULL,
    owner_id integer NOT NULL,
    name character varying(160) NOT NULL,
    location character varying(240) NOT NULL,
    description text NOT NULL,
    price numeric(10,2) NOT NULL,
    available_rooms integer NOT NULL,
    room_type character varying(40) NOT NULL,
    amenities text NOT NULL,
    rules text NOT NULL,
    curfew_details text NOT NULL,
    safety_features text NOT NULL,
    utility_details text NOT NULL,
    gender_policy character varying(100) NOT NULL,
    deposit_terms text NOT NULL,
    campus_distance_km numeric(8,2),
    status character varying(20) NOT NULL,
    latitude numeric(10,7),
    longitude numeric(10,7),
    created_at timestamp with time zone NOT NULL,
    rejection_reason text,
    property_type character varying(60) DEFAULT 'Boarding House'::character varying NOT NULL,
    management_type character varying(60) DEFAULT ''::character varying NOT NULL,
    barangay character varying(80) DEFAULT ''::character varying NOT NULL,
    landmark character varying(200) DEFAULT ''::character varying NOT NULL,
    contact_person character varying(120) DEFAULT ''::character varying NOT NULL,
    contact_number character varying(32) DEFAULT ''::character varying NOT NULL,
    contact_email character varying(254) DEFAULT ''::character varying NOT NULL,
    weekly_rent numeric(10,2),
    daily_rent numeric(10,2),
    security_deposit numeric(10,2),
    advance_payment numeric(10,2),
    other_charges text DEFAULT ''::text NOT NULL,
    search_text text DEFAULT ''::text NOT NULL,
    type_keys character varying(400) DEFAULT ''::character varying NOT NULL,
    pending_changes json,
    pending_changes_submitted_at timestamp with time zone,
    approved_at timestamp with time zone,
    updated_at timestamp with time zone,
    availability_confirmed_at timestamp with time zone
);

--
-- Name: boarding_houses_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.boarding_houses_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: boarding_houses_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.boarding_houses_id_seq OWNED BY public.boarding_houses.id;

--
-- Name: favorites; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.favorites (
    id integer NOT NULL,
    user_id integer NOT NULL,
    boarding_house_id integer NOT NULL,
    created_at timestamp with time zone NOT NULL
);

--
-- Name: favorites_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.favorites_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: favorites_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.favorites_id_seq OWNED BY public.favorites.id;

--
-- Name: house_images; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.house_images (
    id integer NOT NULL,
    boarding_house_id integer NOT NULL,
    uploaded_by integer NOT NULL,
    relative_path character varying(300) NOT NULL,
    content_type character varying(40) NOT NULL,
    created_at timestamp with time zone NOT NULL,
    sort_order integer DEFAULT 0 NOT NULL,
    kind character varying(20) DEFAULT 'property'::character varying NOT NULL,
    caption character varying(120) DEFAULT ''::character varying NOT NULL,
    approved boolean DEFAULT true NOT NULL
);

--
-- Name: house_images_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.house_images_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: house_images_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.house_images_id_seq OWNED BY public.house_images.id;

--
-- Name: inquiries; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.inquiries (
    id integer NOT NULL,
    boarding_house_id integer NOT NULL,
    renter_id integer NOT NULL,
    message text NOT NULL,
    response text,
    status character varying(16) DEFAULT 'open'::character varying NOT NULL,
    created_at timestamp with time zone NOT NULL,
    updated_at timestamp with time zone NOT NULL,
    room_id integer,
    room_type character varying(60) DEFAULT ''::character varying NOT NULL,
    owner_unread boolean DEFAULT true NOT NULL,
    renter_unread boolean DEFAULT false NOT NULL
);

--
-- Name: inquiries_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.inquiries_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: inquiries_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.inquiries_id_seq OWNED BY public.inquiries.id;

--
-- Name: inquiry_messages; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.inquiry_messages (
    id integer NOT NULL,
    inquiry_id integer NOT NULL,
    sender_id integer NOT NULL,
    message text NOT NULL,
    created_at timestamp with time zone NOT NULL
);

--
-- Name: inquiry_messages_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.inquiry_messages_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: inquiry_messages_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.inquiry_messages_id_seq OWNED BY public.inquiry_messages.id;

--
-- Name: issue_report_history; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.issue_report_history (
    id integer NOT NULL,
    report_id integer NOT NULL,
    changed_by integer NOT NULL,
    previous_status character varying(20),
    new_status character varying(20) NOT NULL,
    remarks text,
    created_at timestamp with time zone NOT NULL
);

--
-- Name: issue_report_history_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.issue_report_history_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: issue_report_history_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.issue_report_history_id_seq OWNED BY public.issue_report_history.id;

--
-- Name: issue_report_messages; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.issue_report_messages (
    id integer NOT NULL,
    report_id integer NOT NULL,
    sender_id integer NOT NULL,
    message text NOT NULL,
    created_at timestamp with time zone NOT NULL
);

--
-- Name: issue_report_messages_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.issue_report_messages_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: issue_report_messages_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.issue_report_messages_id_seq OWNED BY public.issue_report_messages.id;

--
-- Name: issue_reports; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.issue_reports (
    id integer NOT NULL,
    reference_number character varying(24) NOT NULL,
    user_id integer NOT NULL,
    category character varying(60) NOT NULL,
    subject character varying(100) NOT NULL,
    description text NOT NULL,
    attachment_path character varying(300),
    attachment_filename character varying(160),
    status character varying(20) DEFAULT 'Pending'::character varying NOT NULL,
    created_at timestamp with time zone NOT NULL,
    updated_at timestamp with time zone NOT NULL,
    resolved_at timestamp with time zone,
    boarding_house_id integer,
    CONSTRAINT ck_issue_reports_status CHECK (((status)::text = ANY ((ARRAY['Pending'::character varying, 'Under Review'::character varying, 'Resolved'::character varying, 'Rejected'::character varying])::text[])))
);

--
-- Name: issue_reports_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.issue_reports_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: issue_reports_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.issue_reports_id_seq OWNED BY public.issue_reports.id;

--
-- Name: listing_features; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.listing_features (
    id integer NOT NULL,
    boarding_house_id integer NOT NULL,
    category character varying(20) NOT NULL,
    value character varying(80) NOT NULL,
    details character varying(300) DEFAULT ''::character varying NOT NULL,
    amount numeric(10,2),
    is_custom boolean DEFAULT false NOT NULL
);

--
-- Name: listing_features_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.listing_features_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: listing_features_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.listing_features_id_seq OWNED BY public.listing_features.id;

--
-- Name: listing_moderation_events; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.listing_moderation_events (
    id integer NOT NULL,
    boarding_house_id integer NOT NULL,
    moderator_id integer NOT NULL,
    previous_status character varying(20) NOT NULL,
    status character varying(20) NOT NULL,
    reason text,
    created_at timestamp with time zone NOT NULL
);

--
-- Name: listing_moderation_events_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.listing_moderation_events_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: listing_moderation_events_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.listing_moderation_events_id_seq OWNED BY public.listing_moderation_events.id;

--
-- Name: listing_rooms; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.listing_rooms (
    id integer NOT NULL,
    boarding_house_id integer NOT NULL,
    room_type character varying(60) NOT NULL,
    unit character varying(10) DEFAULT 'room'::character varying NOT NULL,
    total_units integer,
    available_units integer DEFAULT 0 NOT NULL,
    max_occupants integer,
    monthly_price numeric(10,2),
    bed_arrangement character varying(120) DEFAULT ''::character varying NOT NULL,
    bathroom_arrangement character varying(120) DEFAULT ''::character varying NOT NULL,
    availability_status character varying(20) DEFAULT 'Available'::character varying NOT NULL,
    sort_order integer DEFAULT 0 NOT NULL,
    CONSTRAINT ck_listing_rooms_available_le_total CHECK (((total_units IS NULL) OR (available_units <= total_units))),
    CONSTRAINT ck_listing_rooms_available_nonnegative CHECK ((available_units >= 0))
);

--
-- Name: listing_rooms_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.listing_rooms_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: listing_rooms_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.listing_rooms_id_seq OWNED BY public.listing_rooms.id;

--
-- Name: notifications; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.notifications (
    id integer NOT NULL,
    recipient_id integer NOT NULL,
    title character varying(120) NOT NULL,
    message character varying(500) NOT NULL,
    report_id integer,
    read_at timestamp with time zone,
    created_at timestamp with time zone NOT NULL,
    category character varying(30) DEFAULT 'report'::character varying NOT NULL,
    boarding_house_id integer,
    inquiry_id integer
);

--
-- Name: notifications_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.notifications_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: notifications_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.notifications_id_seq OWNED BY public.notifications.id;

--
-- Name: users; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.users (
    id integer NOT NULL,
    full_name character varying(120) NOT NULL,
    username character varying(40) NOT NULL,
    email character varying(254) NOT NULL,
    password_hash character varying(255) NOT NULL,
    role character varying(16) NOT NULL,
    created_at timestamp with time zone NOT NULL,
    contact_number character varying(32),
    profile_photo_path character varying(300)
);

--
-- Name: users_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.users_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: users_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.users_id_seq OWNED BY public.users.id;

--
-- Name: boarding_houses id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.boarding_houses ALTER COLUMN id SET DEFAULT nextval('public.boarding_houses_id_seq'::regclass);

--
-- Name: favorites id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.favorites ALTER COLUMN id SET DEFAULT nextval('public.favorites_id_seq'::regclass);

--
-- Name: house_images id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.house_images ALTER COLUMN id SET DEFAULT nextval('public.house_images_id_seq'::regclass);

--
-- Name: inquiries id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.inquiries ALTER COLUMN id SET DEFAULT nextval('public.inquiries_id_seq'::regclass);

--
-- Name: inquiry_messages id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.inquiry_messages ALTER COLUMN id SET DEFAULT nextval('public.inquiry_messages_id_seq'::regclass);

--
-- Name: issue_report_history id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.issue_report_history ALTER COLUMN id SET DEFAULT nextval('public.issue_report_history_id_seq'::regclass);

--
-- Name: issue_report_messages id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.issue_report_messages ALTER COLUMN id SET DEFAULT nextval('public.issue_report_messages_id_seq'::regclass);

--
-- Name: issue_reports id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.issue_reports ALTER COLUMN id SET DEFAULT nextval('public.issue_reports_id_seq'::regclass);

--
-- Name: listing_features id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.listing_features ALTER COLUMN id SET DEFAULT nextval('public.listing_features_id_seq'::regclass);

--
-- Name: listing_moderation_events id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.listing_moderation_events ALTER COLUMN id SET DEFAULT nextval('public.listing_moderation_events_id_seq'::regclass);

--
-- Name: listing_rooms id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.listing_rooms ALTER COLUMN id SET DEFAULT nextval('public.listing_rooms_id_seq'::regclass);

--
-- Name: notifications id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.notifications ALTER COLUMN id SET DEFAULT nextval('public.notifications_id_seq'::regclass);

--
-- Name: users id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.users ALTER COLUMN id SET DEFAULT nextval('public.users_id_seq'::regclass);

--
-- Name: alembic_version alembic_version_pkc; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.alembic_version
    ADD CONSTRAINT alembic_version_pkc PRIMARY KEY (version_num);

--
-- Name: boarding_houses boarding_houses_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.boarding_houses
    ADD CONSTRAINT boarding_houses_pkey PRIMARY KEY (id);

--
-- Name: favorites favorites_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.favorites
    ADD CONSTRAINT favorites_pkey PRIMARY KEY (id);

--
-- Name: house_images house_images_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.house_images
    ADD CONSTRAINT house_images_pkey PRIMARY KEY (id);

--
-- Name: house_images house_images_relative_path_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.house_images
    ADD CONSTRAINT house_images_relative_path_key UNIQUE (relative_path);

--
-- Name: inquiries inquiries_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.inquiries
    ADD CONSTRAINT inquiries_pkey PRIMARY KEY (id);

--
-- Name: inquiry_messages inquiry_messages_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.inquiry_messages
    ADD CONSTRAINT inquiry_messages_pkey PRIMARY KEY (id);

--
-- Name: issue_report_history issue_report_history_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.issue_report_history
    ADD CONSTRAINT issue_report_history_pkey PRIMARY KEY (id);

--
-- Name: issue_report_messages issue_report_messages_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.issue_report_messages
    ADD CONSTRAINT issue_report_messages_pkey PRIMARY KEY (id);

--
-- Name: issue_reports issue_reports_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.issue_reports
    ADD CONSTRAINT issue_reports_pkey PRIMARY KEY (id);

--
-- Name: listing_features listing_features_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.listing_features
    ADD CONSTRAINT listing_features_pkey PRIMARY KEY (id);

--
-- Name: listing_moderation_events listing_moderation_events_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.listing_moderation_events
    ADD CONSTRAINT listing_moderation_events_pkey PRIMARY KEY (id);

--
-- Name: listing_rooms listing_rooms_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.listing_rooms
    ADD CONSTRAINT listing_rooms_pkey PRIMARY KEY (id);

--
-- Name: notifications notifications_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.notifications
    ADD CONSTRAINT notifications_pkey PRIMARY KEY (id);

--
-- Name: favorites uq_favorite_user_house; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.favorites
    ADD CONSTRAINT uq_favorite_user_house UNIQUE (user_id, boarding_house_id);

--
-- Name: issue_reports uq_issue_reports_reference_number; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.issue_reports
    ADD CONSTRAINT uq_issue_reports_reference_number UNIQUE (reference_number);

--
-- Name: listing_features uq_listing_feature; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.listing_features
    ADD CONSTRAINT uq_listing_feature UNIQUE (boarding_house_id, category, value);

--
-- Name: users users_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.users
    ADD CONSTRAINT users_pkey PRIMARY KEY (id);

--
-- Name: ix_boarding_houses_barangay; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ix_boarding_houses_barangay ON public.boarding_houses USING btree (barangay);

--
-- Name: ix_boarding_houses_location; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ix_boarding_houses_location ON public.boarding_houses USING btree (location);

--
-- Name: ix_boarding_houses_name; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ix_boarding_houses_name ON public.boarding_houses USING btree (name);

--
-- Name: ix_boarding_houses_owner_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ix_boarding_houses_owner_id ON public.boarding_houses USING btree (owner_id);

--
-- Name: ix_boarding_houses_status; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ix_boarding_houses_status ON public.boarding_houses USING btree (status);

--
-- Name: ix_favorites_boarding_house_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ix_favorites_boarding_house_id ON public.favorites USING btree (boarding_house_id);

--
-- Name: ix_favorites_user_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ix_favorites_user_id ON public.favorites USING btree (user_id);

--
-- Name: ix_house_images_boarding_house_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ix_house_images_boarding_house_id ON public.house_images USING btree (boarding_house_id);

--
-- Name: ix_house_images_uploaded_by; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ix_house_images_uploaded_by ON public.house_images USING btree (uploaded_by);

--
-- Name: ix_inquiries_boarding_house_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ix_inquiries_boarding_house_id ON public.inquiries USING btree (boarding_house_id);

--
-- Name: ix_inquiries_owner_unread; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ix_inquiries_owner_unread ON public.inquiries USING btree (owner_unread);

--
-- Name: ix_inquiries_renter_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ix_inquiries_renter_id ON public.inquiries USING btree (renter_id);

--
-- Name: ix_inquiries_room_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ix_inquiries_room_id ON public.inquiries USING btree (room_id);

--
-- Name: ix_inquiries_status; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ix_inquiries_status ON public.inquiries USING btree (status);

--
-- Name: ix_inquiry_messages_inquiry_created; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ix_inquiry_messages_inquiry_created ON public.inquiry_messages USING btree (inquiry_id, created_at);

--
-- Name: ix_inquiry_messages_inquiry_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ix_inquiry_messages_inquiry_id ON public.inquiry_messages USING btree (inquiry_id);

--
-- Name: ix_inquiry_messages_sender_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ix_inquiry_messages_sender_id ON public.inquiry_messages USING btree (sender_id);

--
-- Name: ix_issue_report_history_changed_by; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ix_issue_report_history_changed_by ON public.issue_report_history USING btree (changed_by);

--
-- Name: ix_issue_report_history_created_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ix_issue_report_history_created_at ON public.issue_report_history USING btree (created_at);

--
-- Name: ix_issue_report_history_report_created; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ix_issue_report_history_report_created ON public.issue_report_history USING btree (report_id, created_at);

--
-- Name: ix_issue_report_history_report_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ix_issue_report_history_report_id ON public.issue_report_history USING btree (report_id);

--
-- Name: ix_issue_report_messages_created_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ix_issue_report_messages_created_at ON public.issue_report_messages USING btree (created_at);

--
-- Name: ix_issue_report_messages_report_created; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ix_issue_report_messages_report_created ON public.issue_report_messages USING btree (report_id, created_at);

--
-- Name: ix_issue_report_messages_report_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ix_issue_report_messages_report_id ON public.issue_report_messages USING btree (report_id);

--
-- Name: ix_issue_report_messages_sender_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ix_issue_report_messages_sender_id ON public.issue_report_messages USING btree (sender_id);

--
-- Name: ix_issue_reports_boarding_house_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ix_issue_reports_boarding_house_id ON public.issue_reports USING btree (boarding_house_id);

--
-- Name: ix_issue_reports_category; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ix_issue_reports_category ON public.issue_reports USING btree (category);

--
-- Name: ix_issue_reports_created_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ix_issue_reports_created_at ON public.issue_reports USING btree (created_at);

--
-- Name: ix_issue_reports_reference_number; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ix_issue_reports_reference_number ON public.issue_reports USING btree (reference_number);

--
-- Name: ix_issue_reports_status; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ix_issue_reports_status ON public.issue_reports USING btree (status);

--
-- Name: ix_issue_reports_status_created; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ix_issue_reports_status_created ON public.issue_reports USING btree (status, created_at);

--
-- Name: ix_issue_reports_user_created; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ix_issue_reports_user_created ON public.issue_reports USING btree (user_id, created_at);

--
-- Name: ix_issue_reports_user_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ix_issue_reports_user_id ON public.issue_reports USING btree (user_id);

--
-- Name: ix_listing_features_boarding_house_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ix_listing_features_boarding_house_id ON public.listing_features USING btree (boarding_house_id);

--
-- Name: ix_listing_features_category_value; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ix_listing_features_category_value ON public.listing_features USING btree (category, value);

--
-- Name: ix_listing_moderation_events_boarding_house_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ix_listing_moderation_events_boarding_house_id ON public.listing_moderation_events USING btree (boarding_house_id);

--
-- Name: ix_listing_moderation_events_moderator_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ix_listing_moderation_events_moderator_id ON public.listing_moderation_events USING btree (moderator_id);

--
-- Name: ix_listing_rooms_boarding_house_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ix_listing_rooms_boarding_house_id ON public.listing_rooms USING btree (boarding_house_id);

--
-- Name: ix_notifications_boarding_house_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ix_notifications_boarding_house_id ON public.notifications USING btree (boarding_house_id);

--
-- Name: ix_notifications_created_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ix_notifications_created_at ON public.notifications USING btree (created_at);

--
-- Name: ix_notifications_inquiry_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ix_notifications_inquiry_id ON public.notifications USING btree (inquiry_id);

--
-- Name: ix_notifications_recipient_created; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ix_notifications_recipient_created ON public.notifications USING btree (recipient_id, created_at);

--
-- Name: ix_notifications_recipient_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ix_notifications_recipient_id ON public.notifications USING btree (recipient_id);

--
-- Name: ix_notifications_report_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ix_notifications_report_id ON public.notifications USING btree (report_id);

--
-- Name: ix_users_email; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX ix_users_email ON public.users USING btree (email);

--
-- Name: ix_users_username; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX ix_users_username ON public.users USING btree (username);

--
-- Name: boarding_houses boarding_houses_owner_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.boarding_houses
    ADD CONSTRAINT boarding_houses_owner_id_fkey FOREIGN KEY (owner_id) REFERENCES public.users(id) ON DELETE CASCADE;

--
-- Name: favorites favorites_boarding_house_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.favorites
    ADD CONSTRAINT favorites_boarding_house_id_fkey FOREIGN KEY (boarding_house_id) REFERENCES public.boarding_houses(id) ON DELETE CASCADE;

--
-- Name: favorites favorites_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.favorites
    ADD CONSTRAINT favorites_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(id) ON DELETE CASCADE;

--
-- Name: inquiries fk_inquiries_room_id_listing_rooms; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.inquiries
    ADD CONSTRAINT fk_inquiries_room_id_listing_rooms FOREIGN KEY (room_id) REFERENCES public.listing_rooms(id) ON DELETE SET NULL;

--
-- Name: issue_reports fk_issue_reports_boarding_house_id; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.issue_reports
    ADD CONSTRAINT fk_issue_reports_boarding_house_id FOREIGN KEY (boarding_house_id) REFERENCES public.boarding_houses(id) ON DELETE SET NULL;

--
-- Name: notifications fk_notifications_boarding_house_id; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.notifications
    ADD CONSTRAINT fk_notifications_boarding_house_id FOREIGN KEY (boarding_house_id) REFERENCES public.boarding_houses(id) ON DELETE CASCADE;

--
-- Name: notifications fk_notifications_inquiry_id; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.notifications
    ADD CONSTRAINT fk_notifications_inquiry_id FOREIGN KEY (inquiry_id) REFERENCES public.inquiries(id) ON DELETE CASCADE;

--
-- Name: house_images house_images_boarding_house_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.house_images
    ADD CONSTRAINT house_images_boarding_house_id_fkey FOREIGN KEY (boarding_house_id) REFERENCES public.boarding_houses(id) ON DELETE CASCADE;

--
-- Name: house_images house_images_uploaded_by_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.house_images
    ADD CONSTRAINT house_images_uploaded_by_fkey FOREIGN KEY (uploaded_by) REFERENCES public.users(id) ON DELETE CASCADE;

--
-- Name: inquiries inquiries_boarding_house_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.inquiries
    ADD CONSTRAINT inquiries_boarding_house_id_fkey FOREIGN KEY (boarding_house_id) REFERENCES public.boarding_houses(id) ON DELETE CASCADE;

--
-- Name: inquiries inquiries_renter_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.inquiries
    ADD CONSTRAINT inquiries_renter_id_fkey FOREIGN KEY (renter_id) REFERENCES public.users(id) ON DELETE CASCADE;

--
-- Name: inquiry_messages inquiry_messages_inquiry_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.inquiry_messages
    ADD CONSTRAINT inquiry_messages_inquiry_id_fkey FOREIGN KEY (inquiry_id) REFERENCES public.inquiries(id) ON DELETE CASCADE;

--
-- Name: inquiry_messages inquiry_messages_sender_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.inquiry_messages
    ADD CONSTRAINT inquiry_messages_sender_id_fkey FOREIGN KEY (sender_id) REFERENCES public.users(id) ON DELETE CASCADE;

--
-- Name: issue_report_history issue_report_history_changed_by_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.issue_report_history
    ADD CONSTRAINT issue_report_history_changed_by_fkey FOREIGN KEY (changed_by) REFERENCES public.users(id) ON DELETE RESTRICT;

--
-- Name: issue_report_history issue_report_history_report_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.issue_report_history
    ADD CONSTRAINT issue_report_history_report_id_fkey FOREIGN KEY (report_id) REFERENCES public.issue_reports(id) ON DELETE CASCADE;

--
-- Name: issue_report_messages issue_report_messages_report_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.issue_report_messages
    ADD CONSTRAINT issue_report_messages_report_id_fkey FOREIGN KEY (report_id) REFERENCES public.issue_reports(id) ON DELETE CASCADE;

--
-- Name: issue_report_messages issue_report_messages_sender_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.issue_report_messages
    ADD CONSTRAINT issue_report_messages_sender_id_fkey FOREIGN KEY (sender_id) REFERENCES public.users(id) ON DELETE RESTRICT;

--
-- Name: issue_reports issue_reports_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.issue_reports
    ADD CONSTRAINT issue_reports_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(id) ON DELETE RESTRICT;

--
-- Name: listing_features listing_features_boarding_house_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.listing_features
    ADD CONSTRAINT listing_features_boarding_house_id_fkey FOREIGN KEY (boarding_house_id) REFERENCES public.boarding_houses(id) ON DELETE CASCADE;

--
-- Name: listing_moderation_events listing_moderation_events_boarding_house_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.listing_moderation_events
    ADD CONSTRAINT listing_moderation_events_boarding_house_id_fkey FOREIGN KEY (boarding_house_id) REFERENCES public.boarding_houses(id) ON DELETE CASCADE;

--
-- Name: listing_moderation_events listing_moderation_events_moderator_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.listing_moderation_events
    ADD CONSTRAINT listing_moderation_events_moderator_id_fkey FOREIGN KEY (moderator_id) REFERENCES public.users(id) ON DELETE RESTRICT;

--
-- Name: listing_rooms listing_rooms_boarding_house_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.listing_rooms
    ADD CONSTRAINT listing_rooms_boarding_house_id_fkey FOREIGN KEY (boarding_house_id) REFERENCES public.boarding_houses(id) ON DELETE CASCADE;

--
-- Name: notifications notifications_recipient_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.notifications
    ADD CONSTRAINT notifications_recipient_id_fkey FOREIGN KEY (recipient_id) REFERENCES public.users(id) ON DELETE CASCADE;

--
-- Name: notifications notifications_report_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.notifications
    ADD CONSTRAINT notifications_report_id_fkey FOREIGN KEY (report_id) REFERENCES public.issue_reports(id) ON DELETE CASCADE;

COMMIT;
