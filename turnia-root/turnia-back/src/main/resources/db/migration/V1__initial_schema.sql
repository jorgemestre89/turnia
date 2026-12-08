-- ============================================================
-- TURNIA - V1 INITIAL SCHEMA
-- PostgreSQL 16+
-- Flyway migration: V1__initial_schema.sql
-- Fresh-install migration. Do not apply on top of the previous
-- draft; this file is the consolidated baseline.
-- ============================================================

CREATE EXTENSION IF NOT EXISTS btree_gist;

-- ============================================================
-- 1. TENANTS AND SETTINGS
-- ============================================================
CREATE TABLE tenant (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    name VARCHAR(150) NOT NULL,
    legal_name VARCHAR(200),
    tax_identifier VARCHAR(50),
    email VARCHAR(254) NOT NULL,
    phone VARCHAR(30),
    status VARCHAR(20) NOT NULL DEFAULT 'ACTIVE',
    timezone VARCHAR(60) NOT NULL DEFAULT 'America/Montevideo',
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT uq_tenant_id UNIQUE (id),
    CONSTRAINT ck_tenant_status CHECK (status IN ('ACTIVE','SUSPENDED','CANCELLED'))
);

CREATE TABLE tenant_settings (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL UNIQUE REFERENCES tenant(id),
    booking_confirmation_mode VARCHAR(20) NOT NULL DEFAULT 'AUTOMATIC',
    allow_guest_booking BOOLEAN NOT NULL DEFAULT TRUE,
    cancellation_limit_hours INTEGER NOT NULL DEFAULT 24,
    advance_booking_days INTEGER NOT NULL DEFAULT 90,
    settings JSONB NOT NULL DEFAULT '{}'::jsonb,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT ck_tenant_settings_confirmation CHECK (booking_confirmation_mode IN ('AUTOMATIC','MANUAL')),
    CONSTRAINT ck_tenant_settings_cancellation CHECK (cancellation_limit_hours >= 0),
    CONSTRAINT ck_tenant_settings_advance CHECK (advance_booking_days > 0),
    CONSTRAINT ck_tenant_settings_json CHECK (jsonb_typeof(settings) = 'object')
);

-- ============================================================
-- 2. USERS, TENANT MEMBERSHIP AND ROLES
-- ============================================================
CREATE TABLE app_user (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    email VARCHAR(254) NOT NULL,
    password_hash VARCHAR(255),
    first_name VARCHAR(100) NOT NULL,
    last_name VARCHAR(100) NOT NULL,
    phone VARCHAR(30),
    status VARCHAR(20) NOT NULL DEFAULT 'ACTIVE',
    email_verified BOOLEAN NOT NULL DEFAULT FALSE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT ck_app_user_status CHECK (status IN ('ACTIVE','INACTIVE','BLOCKED'))
);
CREATE UNIQUE INDEX uq_app_user_email_lower ON app_user (lower(email));

CREATE TABLE tenant_user (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenant(id),
    user_id UUID NOT NULL REFERENCES app_user(id),
    status VARCHAR(20) NOT NULL DEFAULT 'ACTIVE',
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT uq_tenant_user UNIQUE (tenant_id, user_id),
    CONSTRAINT uq_tenant_user_tenant_id UNIQUE (tenant_id, id),
    CONSTRAINT ck_tenant_user_status CHECK (status IN ('ACTIVE','INACTIVE','INVITED'))
);

CREATE TABLE app_role (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    code VARCHAR(50) NOT NULL UNIQUE,
    name VARCHAR(100) NOT NULL,
    description TEXT
);

-- BRANCH is created before USER_ROLE so branch-scoped role assignments
-- can be protected by a composite tenant-aware foreign key.
CREATE TABLE branch (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenant(id),
    name VARCHAR(150) NOT NULL,
    description TEXT,
    address VARCHAR(250),
    city VARCHAR(100),
    country_code VARCHAR(2) NOT NULL,
    postal_code VARCHAR(20),
    latitude NUMERIC(10,7),
    longitude NUMERIC(10,7),
    phone VARCHAR(30),
    email VARCHAR(254),
    timezone VARCHAR(60),
    status VARCHAR(20) NOT NULL DEFAULT 'ACTIVE',
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT uq_branch_tenant_id UNIQUE (tenant_id, id),
    CONSTRAINT ck_branch_status CHECK (status IN ('ACTIVE','INACTIVE')),
    CONSTRAINT ck_branch_latitude CHECK (latitude IS NULL OR latitude BETWEEN -90 AND 90),
    CONSTRAINT ck_branch_longitude CHECK (longitude IS NULL OR longitude BETWEEN -180 AND 180)
);
CREATE INDEX idx_branch_tenant ON branch (tenant_id);

CREATE TABLE user_role (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL,
    tenant_user_id UUID NOT NULL,
    role_id UUID NOT NULL REFERENCES app_role(id),
    branch_id UUID,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT fk_user_role_membership FOREIGN KEY (tenant_id, tenant_user_id)
        REFERENCES tenant_user (tenant_id, id),
    CONSTRAINT fk_user_role_branch FOREIGN KEY (tenant_id, branch_id)
        REFERENCES branch (tenant_id, id)
);
CREATE UNIQUE INDEX uq_user_role_global
    ON user_role (tenant_id, tenant_user_id, role_id) WHERE branch_id IS NULL;
CREATE UNIQUE INDEX uq_user_role_branch
    ON user_role (tenant_id, tenant_user_id, role_id, branch_id) WHERE branch_id IS NOT NULL;

-- ============================================================
-- 3. PROFESSIONALS AND SERVICES
-- ============================================================
CREATE TABLE professional (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenant(id),
    app_user_id UUID REFERENCES app_user(id),
    first_name VARCHAR(100) NOT NULL,
    last_name VARCHAR(100) NOT NULL,
    email VARCHAR(254),
    phone VARCHAR(30),
    description TEXT,
    status VARCHAR(20) NOT NULL DEFAULT 'ACTIVE',
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT uq_professional_tenant_id UNIQUE (tenant_id, id),
    CONSTRAINT ck_professional_status CHECK (status IN ('ACTIVE','INACTIVE'))
);

CREATE TABLE professional_branch (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL,
    professional_id UUID NOT NULL,
    branch_id UUID NOT NULL,
    status VARCHAR(20) NOT NULL DEFAULT 'ACTIVE',
    CONSTRAINT fk_professional_branch_professional FOREIGN KEY (tenant_id, professional_id)
        REFERENCES professional (tenant_id, id),
    CONSTRAINT fk_professional_branch_branch FOREIGN KEY (tenant_id, branch_id)
        REFERENCES branch (tenant_id, id),
    CONSTRAINT uq_professional_branch UNIQUE (tenant_id, professional_id, branch_id),
    CONSTRAINT ck_professional_branch_status CHECK (status IN ('ACTIVE','INACTIVE'))
);
CREATE INDEX idx_professional_branch_branch ON professional_branch (tenant_id, branch_id);

CREATE TABLE service (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenant(id),
    name VARCHAR(150) NOT NULL,
    description TEXT,
    duration_minutes INTEGER NOT NULL,
    preparation_minutes INTEGER NOT NULL DEFAULT 0,
    cleanup_minutes INTEGER NOT NULL DEFAULT 0,
    price NUMERIC(12,2) NOT NULL,
    currency VARCHAR(3) NOT NULL DEFAULT 'UYU',
    status VARCHAR(20) NOT NULL DEFAULT 'ACTIVE',
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT uq_service_tenant_id UNIQUE (tenant_id, id),
    CONSTRAINT ck_service_duration CHECK (duration_minutes > 0),
    CONSTRAINT ck_service_preparation CHECK (preparation_minutes >= 0),
    CONSTRAINT ck_service_cleanup CHECK (cleanup_minutes >= 0),
    CONSTRAINT ck_service_price CHECK (price >= 0),
    CONSTRAINT ck_service_status CHECK (status IN ('ACTIVE','INACTIVE'))
);

CREATE TABLE professional_service (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL,
    professional_id UUID NOT NULL,
    service_id UUID NOT NULL,
    price_override NUMERIC(12,2),
    duration_override_minutes INTEGER,
    status VARCHAR(20) NOT NULL DEFAULT 'ACTIVE',
    CONSTRAINT fk_professional_service_professional FOREIGN KEY (tenant_id, professional_id)
        REFERENCES professional (tenant_id, id),
    CONSTRAINT fk_professional_service_service FOREIGN KEY (tenant_id, service_id)
        REFERENCES service (tenant_id, id),
    CONSTRAINT uq_professional_service UNIQUE (tenant_id, professional_id, service_id),
    CONSTRAINT ck_professional_service_price CHECK (price_override IS NULL OR price_override >= 0),
    CONSTRAINT ck_professional_service_duration CHECK (duration_override_minutes IS NULL OR duration_override_minutes > 0),
    CONSTRAINT ck_professional_service_status CHECK (status IN ('ACTIVE','INACTIVE'))
);

CREATE TABLE service_branch (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL,
    service_id UUID NOT NULL,
    branch_id UUID NOT NULL,
    price_override NUMERIC(12,2),
    status VARCHAR(20) NOT NULL DEFAULT 'ACTIVE',
    CONSTRAINT fk_service_branch_service FOREIGN KEY (tenant_id, service_id)
        REFERENCES service (tenant_id, id),
    CONSTRAINT fk_service_branch_branch FOREIGN KEY (tenant_id, branch_id)
        REFERENCES branch (tenant_id, id),
    CONSTRAINT uq_service_branch UNIQUE (tenant_id, service_id, branch_id),
    CONSTRAINT ck_service_branch_price CHECK (price_override IS NULL OR price_override >= 0),
    CONSTRAINT ck_service_branch_status CHECK (status IN ('ACTIVE','INACTIVE'))
);

-- ============================================================
-- 4. RESOURCE CATALOG
-- ============================================================
CREATE TABLE resource_type (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    code VARCHAR(50) NOT NULL UNIQUE,
    name VARCHAR(100) NOT NULL,
    description TEXT
);

CREATE TABLE resource (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL,
    branch_id UUID NOT NULL,
    resource_type_id UUID NOT NULL REFERENCES resource_type(id),
    name VARCHAR(150) NOT NULL,
    capacity INTEGER NOT NULL DEFAULT 1,
    allocation_mode VARCHAR(20) NOT NULL DEFAULT 'EXCLUSIVE',
    status VARCHAR(20) NOT NULL DEFAULT 'ACTIVE',
    description TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT fk_resource_branch FOREIGN KEY (tenant_id, branch_id)
        REFERENCES branch (tenant_id, id),
    CONSTRAINT uq_resource_tenant_id UNIQUE (tenant_id, id),
    CONSTRAINT uq_resource_tenant_branch_id UNIQUE (tenant_id, branch_id, id),
    CONSTRAINT ck_resource_capacity CHECK (capacity > 0),
    CONSTRAINT ck_resource_allocation CHECK (
        (allocation_mode = 'EXCLUSIVE' AND capacity = 1) OR allocation_mode = 'SHARED'
    ),
    CONSTRAINT ck_resource_status CHECK (status IN ('ACTIVE','INACTIVE'))
);

CREATE TABLE service_resource_requirement (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL,
    service_id UUID NOT NULL,
    resource_type_id UUID NOT NULL REFERENCES resource_type(id),
    quantity INTEGER NOT NULL DEFAULT 1,
    required BOOLEAN NOT NULL DEFAULT TRUE,
    CONSTRAINT fk_resource_requirement_service FOREIGN KEY (tenant_id, service_id)
        REFERENCES service (tenant_id, id),
    CONSTRAINT uq_service_resource_requirement UNIQUE (tenant_id, service_id, resource_type_id),
    CONSTRAINT ck_resource_requirement_quantity CHECK (quantity > 0)
);

-- ============================================================
-- 5. SCHEDULES AND EXCEPTIONS
-- ============================================================
CREATE TABLE branch_schedule (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL,
    branch_id UUID NOT NULL,
    day_of_week SMALLINT NOT NULL,
    start_time TIME NOT NULL,
    end_time TIME NOT NULL,
    valid_from DATE NOT NULL,
    valid_until DATE,
    CONSTRAINT fk_branch_schedule_branch FOREIGN KEY (tenant_id, branch_id)
        REFERENCES branch (tenant_id, id),
    CONSTRAINT ck_branch_schedule_day CHECK (day_of_week BETWEEN 1 AND 7),
    CONSTRAINT ck_branch_schedule_time CHECK (start_time < end_time),
    CONSTRAINT ck_branch_schedule_dates CHECK (valid_until IS NULL OR valid_until >= valid_from)
);
CREATE INDEX idx_branch_schedule_lookup ON branch_schedule (tenant_id, branch_id, day_of_week, valid_from);

CREATE TABLE branch_exception (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL,
    branch_id UUID NOT NULL,
    exception_date DATE NOT NULL,
    start_time TIME,
    end_time TIME,
    exception_type VARCHAR(20) NOT NULL,
    reason TEXT,
    CONSTRAINT fk_branch_exception_branch FOREIGN KEY (tenant_id, branch_id)
        REFERENCES branch (tenant_id, id),
    CONSTRAINT ck_branch_exception_type CHECK (exception_type IN ('AVAILABLE','UNAVAILABLE')),
    CONSTRAINT ck_branch_exception_time CHECK (
        (start_time IS NULL AND end_time IS NULL) OR
        (start_time IS NOT NULL AND end_time IS NOT NULL AND start_time < end_time)
    )
);

CREATE TABLE professional_schedule (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL,
    professional_id UUID NOT NULL,
    branch_id UUID NOT NULL,
    day_of_week SMALLINT NOT NULL,
    start_time TIME NOT NULL,
    end_time TIME NOT NULL,
    valid_from DATE NOT NULL,
    valid_until DATE,
    CONSTRAINT fk_professional_schedule_professional FOREIGN KEY (tenant_id, professional_id)
        REFERENCES professional (tenant_id, id),
    CONSTRAINT fk_professional_schedule_branch FOREIGN KEY (tenant_id, professional_id, branch_id)
        REFERENCES professional_branch (tenant_id, professional_id, branch_id),
    CONSTRAINT uq_professional_schedule_tenant_id UNIQUE (tenant_id, id),
    CONSTRAINT ck_professional_schedule_day CHECK (day_of_week BETWEEN 1 AND 7),
    CONSTRAINT ck_professional_schedule_time CHECK (start_time < end_time),
    CONSTRAINT ck_professional_schedule_dates CHECK (valid_until IS NULL OR valid_until >= valid_from)
);
CREATE INDEX idx_professional_schedule_lookup ON professional_schedule (tenant_id, professional_id, branch_id, day_of_week);

CREATE TABLE professional_schedule_break (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL,
    professional_schedule_id UUID NOT NULL,
    start_time TIME NOT NULL,
    end_time TIME NOT NULL,
    CONSTRAINT fk_professional_break_schedule FOREIGN KEY (tenant_id, professional_schedule_id)
        REFERENCES professional_schedule (tenant_id, id),
    CONSTRAINT ck_professional_break_time CHECK (start_time < end_time)
);

CREATE TABLE professional_exception (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL,
    professional_id UUID NOT NULL,
    branch_id UUID NOT NULL,
    exception_date DATE NOT NULL,
    start_time TIME,
    end_time TIME,
    exception_type VARCHAR(20) NOT NULL,
    reason TEXT,
    CONSTRAINT fk_professional_exception_branch_membership
        FOREIGN KEY (tenant_id, professional_id, branch_id)
        REFERENCES professional_branch (tenant_id, professional_id, branch_id),
    CONSTRAINT ck_professional_exception_type CHECK (exception_type IN ('AVAILABLE','UNAVAILABLE')),
    CONSTRAINT ck_professional_exception_time CHECK (
        (start_time IS NULL AND end_time IS NULL) OR
        (start_time IS NOT NULL AND end_time IS NOT NULL AND start_time < end_time)
    )
);

CREATE TABLE resource_schedule (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL,
    resource_id UUID NOT NULL,
    day_of_week SMALLINT NOT NULL,
    start_time TIME NOT NULL,
    end_time TIME NOT NULL,
    valid_from DATE NOT NULL,
    valid_until DATE,
    CONSTRAINT fk_resource_schedule_resource FOREIGN KEY (tenant_id, resource_id)
        REFERENCES resource (tenant_id, id),
    CONSTRAINT ck_resource_schedule_day CHECK (day_of_week BETWEEN 1 AND 7),
    CONSTRAINT ck_resource_schedule_time CHECK (start_time < end_time),
    CONSTRAINT ck_resource_schedule_dates CHECK (valid_until IS NULL OR valid_until >= valid_from)
);

CREATE TABLE resource_exception (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL,
    resource_id UUID NOT NULL,
    exception_date DATE NOT NULL,
    start_time TIME,
    end_time TIME,
    exception_type VARCHAR(20) NOT NULL,
    reason TEXT,
    CONSTRAINT fk_resource_exception_resource FOREIGN KEY (tenant_id, resource_id)
        REFERENCES resource (tenant_id, id),
    CONSTRAINT ck_resource_exception_type CHECK (exception_type IN ('AVAILABLE','UNAVAILABLE')),
    CONSTRAINT ck_resource_exception_time CHECK (
        (start_time IS NULL AND end_time IS NULL) OR
        (start_time IS NOT NULL AND end_time IS NOT NULL AND start_time < end_time)
    )
);

-- ============================================================
-- 6. CUSTOMERS
-- ============================================================
CREATE TABLE customer (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenant(id),
    app_user_id UUID REFERENCES app_user(id),
    first_name VARCHAR(100) NOT NULL,
    last_name VARCHAR(100) NOT NULL,
    email VARCHAR(254),
    phone VARCHAR(30),
    document_type VARCHAR(30),
    document_number VARCHAR(50),
    notes TEXT,
    status VARCHAR(20) NOT NULL DEFAULT 'ACTIVE',
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT uq_customer_tenant_id UNIQUE (tenant_id, id),
    CONSTRAINT ck_customer_status CHECK (status IN ('ACTIVE','INACTIVE'))
);
CREATE INDEX idx_customer_tenant_email ON customer (tenant_id, email);
CREATE INDEX idx_customer_tenant_phone ON customer (tenant_id, phone);

-- ============================================================
-- 7. ACTIVITIES AND SESSIONS
-- ============================================================
CREATE TABLE activity (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL,
    branch_id UUID NOT NULL,
    name VARCHAR(150) NOT NULL,
    description TEXT,
    duration_minutes INTEGER NOT NULL,
    capacity INTEGER NOT NULL,
    price NUMERIC(12,2) NOT NULL DEFAULT 0,
    currency VARCHAR(3) NOT NULL DEFAULT 'UYU',
    status VARCHAR(20) NOT NULL DEFAULT 'ACTIVE',
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT fk_activity_branch FOREIGN KEY (tenant_id, branch_id)
        REFERENCES branch (tenant_id, id),
    CONSTRAINT uq_activity_tenant_id UNIQUE (tenant_id, id),
    CONSTRAINT uq_activity_tenant_id_branch UNIQUE (tenant_id, id, branch_id),
    CONSTRAINT ck_activity_duration CHECK (duration_minutes > 0),
    CONSTRAINT ck_activity_capacity CHECK (capacity > 0),
    CONSTRAINT ck_activity_price CHECK (price >= 0),
    CONSTRAINT ck_activity_status CHECK (status IN ('ACTIVE','INACTIVE'))
);

CREATE TABLE activity_schedule (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL,
    activity_id UUID NOT NULL,
    recurrence_type VARCHAR(20) NOT NULL DEFAULT 'WEEKLY',
    interval_value INTEGER NOT NULL DEFAULT 1,
    days_of_week SMALLINT[] NOT NULL,
    start_date DATE NOT NULL,
    end_date DATE,
    start_time TIME NOT NULL,
    timezone VARCHAR(60) NOT NULL,
    generation_status VARCHAR(20) NOT NULL DEFAULT 'ACTIVE',
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT fk_activity_schedule_activity FOREIGN KEY (tenant_id, activity_id)
        REFERENCES activity (tenant_id, id),
    CONSTRAINT uq_activity_schedule_tenant_id UNIQUE (tenant_id, id),
    CONSTRAINT uq_activity_schedule_activity_reference UNIQUE (tenant_id, id, activity_id),
    CONSTRAINT ck_activity_schedule_recurrence CHECK (recurrence_type = 'WEEKLY'),
    CONSTRAINT ck_activity_schedule_interval CHECK (interval_value > 0),
    CONSTRAINT ck_activity_schedule_days CHECK (
        cardinality(days_of_week) > 0 AND
        days_of_week <@ ARRAY[1,2,3,4,5,6,7]::SMALLINT[]
    ),
    CONSTRAINT ck_activity_schedule_dates CHECK (end_date IS NULL OR end_date >= start_date),
    CONSTRAINT ck_activity_schedule_status CHECK (generation_status IN ('ACTIVE','INACTIVE'))
);

CREATE TABLE activity_session (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL,
    activity_id UUID NOT NULL,
    branch_id UUID NOT NULL,
    activity_schedule_id UUID,
    start_at TIMESTAMPTZ NOT NULL,
    end_at TIMESTAMPTZ NOT NULL,
    capacity INTEGER NOT NULL,
    price NUMERIC(12,2) NOT NULL,
    currency VARCHAR(3) NOT NULL DEFAULT 'UYU',
    status VARCHAR(20) NOT NULL DEFAULT 'SCHEDULED',
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT fk_activity_session_activity FOREIGN KEY (tenant_id, activity_id, branch_id)
        REFERENCES activity (tenant_id, id, branch_id),
    CONSTRAINT fk_activity_session_schedule FOREIGN KEY (tenant_id, activity_schedule_id, activity_id)
        REFERENCES activity_schedule (tenant_id, id, activity_id),
    CONSTRAINT uq_activity_session_tenant_id UNIQUE (tenant_id, id),
    CONSTRAINT uq_activity_session_tenant_branch_id UNIQUE (tenant_id, branch_id, id),
    CONSTRAINT ck_activity_session_dates CHECK (end_at > start_at),
    CONSTRAINT ck_activity_session_capacity CHECK (capacity > 0),
    CONSTRAINT ck_activity_session_price CHECK (price >= 0),
    CONSTRAINT ck_activity_session_status CHECK (status IN ('SCHEDULED','CANCELLED','COMPLETED'))
);
CREATE UNIQUE INDEX uq_activity_session_schedule_start
    ON activity_session (tenant_id, activity_schedule_id, start_at)
    WHERE activity_schedule_id IS NOT NULL;
CREATE INDEX idx_activity_session_start ON activity_session (tenant_id, start_at);

CREATE TABLE activity_session_professional (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL,
    activity_session_id UUID NOT NULL,
    professional_id UUID NOT NULL,
    branch_id UUID NOT NULL,
    CONSTRAINT fk_session_professional_session FOREIGN KEY (tenant_id, activity_session_id, branch_id)
        REFERENCES activity_session (tenant_id, id, branch_id),
    CONSTRAINT fk_session_professional_branch_membership FOREIGN KEY (tenant_id, professional_id, branch_id)
        REFERENCES professional_branch (tenant_id, professional_id, branch_id),
    CONSTRAINT uq_session_professional UNIQUE (tenant_id, activity_session_id, professional_id)
);

-- ============================================================
-- 8. APPOINTMENTS
-- ============================================================
CREATE TABLE appointment (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL,
    branch_id UUID NOT NULL,
    customer_id UUID NOT NULL,
    service_id UUID NOT NULL,
    requested_professional_id UUID,
    professional_id UUID,
    start_at TIMESTAMPTZ NOT NULL,
    end_at TIMESTAMPTZ NOT NULL,
    service_price NUMERIC(12,2) NOT NULL,
    currency VARCHAR(3) NOT NULL DEFAULT 'UYU',
    status VARCHAR(30) NOT NULL DEFAULT 'PENDING_CONFIRMATION',
    booking_source VARCHAR(20) NOT NULL DEFAULT 'CUSTOMER',
    confirmation_at TIMESTAMPTZ,
    cancellation_at TIMESTAMPTZ,
    cancellation_reason TEXT,
    customer_notes TEXT,
    internal_notes TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT fk_appointment_branch FOREIGN KEY (tenant_id, branch_id)
        REFERENCES branch (tenant_id, id),
    CONSTRAINT fk_appointment_customer FOREIGN KEY (tenant_id, customer_id)
        REFERENCES customer (tenant_id, id),
    CONSTRAINT fk_appointment_service_branch FOREIGN KEY (tenant_id, service_id, branch_id)
        REFERENCES service_branch (tenant_id, service_id, branch_id),
    CONSTRAINT fk_appointment_requested_professional_branch FOREIGN KEY (tenant_id, requested_professional_id, branch_id)
        REFERENCES professional_branch (tenant_id, professional_id, branch_id),
    CONSTRAINT fk_appointment_professional_branch FOREIGN KEY (tenant_id, professional_id, branch_id)
        REFERENCES professional_branch (tenant_id, professional_id, branch_id),
    CONSTRAINT fk_appointment_professional_service FOREIGN KEY (tenant_id, professional_id, service_id)
        REFERENCES professional_service (tenant_id, professional_id, service_id),
    CONSTRAINT uq_appointment_tenant_id UNIQUE (tenant_id, id),
    CONSTRAINT uq_appointment_customer_reference UNIQUE (tenant_id, id, customer_id),
    CONSTRAINT uq_appointment_branch_reference UNIQUE (tenant_id, id, branch_id),
    CONSTRAINT uq_appointment_professional_reference UNIQUE (tenant_id, id, professional_id, branch_id),
    CONSTRAINT ck_appointment_dates CHECK (end_at > start_at),
    CONSTRAINT ck_appointment_price CHECK (service_price >= 0),
    CONSTRAINT ck_appointment_status CHECK (status IN (
        'PENDING_CONFIRMATION','CONFIRMED','PENDING_PAYMENT','CANCELLED','COMPLETED','NO_SHOW','EXPIRED'
    )),
    CONSTRAINT ck_appointment_source CHECK (booking_source IN ('CUSTOMER','ADMIN','SYSTEM'))
);
CREATE INDEX idx_appointment_tenant_start ON appointment (tenant_id, start_at);
CREATE INDEX idx_appointment_customer ON appointment (tenant_id, customer_id);
CREATE INDEX idx_appointment_branch ON appointment (tenant_id, branch_id, start_at);
CREATE INDEX idx_appointment_professional ON appointment (tenant_id, professional_id, start_at);

CREATE TABLE appointment_status_history (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL,
    appointment_id UUID NOT NULL,
    previous_status VARCHAR(30),
    new_status VARCHAR(30) NOT NULL,
    changed_by_user_id UUID REFERENCES app_user(id),
    reason TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT fk_appointment_history_appointment FOREIGN KEY (tenant_id, appointment_id)
        REFERENCES appointment (tenant_id, id)
);
CREATE INDEX idx_appointment_history ON appointment_status_history (tenant_id, appointment_id, created_at);

-- ============================================================
-- 9. CENTRALIZED PROFESSIONAL OCCUPANCY
-- One table prevents overlap between individual appointments
-- and group sessions. Rows are inserted/updated in the same DB
-- transaction as their owning appointment/session.
-- ============================================================
CREATE TABLE professional_booking (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL,
    professional_id UUID NOT NULL,
    branch_id UUID NOT NULL,
    appointment_id UUID,
    activity_session_id UUID,
    start_at TIMESTAMPTZ NOT NULL,
    end_at TIMESTAMPTZ NOT NULL,
    status VARCHAR(20) NOT NULL DEFAULT 'ACTIVE',
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT fk_professional_booking_professional_branch
        FOREIGN KEY (tenant_id, professional_id, branch_id)
        REFERENCES professional_branch (tenant_id, professional_id, branch_id),
    CONSTRAINT fk_professional_booking_appointment
        FOREIGN KEY (tenant_id, appointment_id, professional_id, branch_id)
        REFERENCES appointment (tenant_id, id, professional_id, branch_id),
    CONSTRAINT fk_professional_booking_session
        FOREIGN KEY (tenant_id, activity_session_id, branch_id)
        REFERENCES activity_session (tenant_id, id, branch_id),
    CONSTRAINT fk_professional_booking_session_professional
        FOREIGN KEY (tenant_id, activity_session_id, professional_id)
        REFERENCES activity_session_professional (tenant_id, activity_session_id, professional_id),
    CONSTRAINT ck_professional_booking_owner CHECK (
        (appointment_id IS NOT NULL AND activity_session_id IS NULL) OR
        (appointment_id IS NULL AND activity_session_id IS NOT NULL)
    ),
    CONSTRAINT ck_professional_booking_dates CHECK (end_at > start_at),
    CONSTRAINT ck_professional_booking_status CHECK (status IN ('ACTIVE','CANCELLED','COMPLETED'))
);
ALTER TABLE professional_booking ADD CONSTRAINT ex_professional_booking_overlap
    EXCLUDE USING gist (
        tenant_id WITH =,
        professional_id WITH =,
        tstzrange(start_at, end_at, '[)') WITH &&
    ) WHERE (status = 'ACTIVE');
CREATE UNIQUE INDEX uq_professional_booking_appointment_active
    ON professional_booking (tenant_id, appointment_id, professional_id)
    WHERE appointment_id IS NOT NULL AND status = 'ACTIVE';
CREATE UNIQUE INDEX uq_professional_booking_session_professional_active
    ON professional_booking (tenant_id, activity_session_id, professional_id)
    WHERE activity_session_id IS NOT NULL AND status = 'ACTIVE';
CREATE INDEX idx_professional_booking_agenda
    ON professional_booking (tenant_id, professional_id, start_at)
    WHERE status = 'ACTIVE';

-- ============================================================
-- 10. ACTIVITY BOOKINGS
-- Cancelled registrations can be recreated; only one active
-- registration per customer/session is allowed.
-- ============================================================
CREATE TABLE activity_booking (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL,
    activity_session_id UUID NOT NULL,
    customer_id UUID NOT NULL,
    status VARCHAR(30) NOT NULL DEFAULT 'CONFIRMED',
    price NUMERIC(12,2) NOT NULL,
    currency VARCHAR(3) NOT NULL DEFAULT 'UYU',
    booked_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    cancelled_at TIMESTAMPTZ,
    CONSTRAINT fk_activity_booking_session FOREIGN KEY (tenant_id, activity_session_id)
        REFERENCES activity_session (tenant_id, id),
    CONSTRAINT fk_activity_booking_customer FOREIGN KEY (tenant_id, customer_id)
        REFERENCES customer (tenant_id, id),
    CONSTRAINT uq_activity_booking_tenant_id UNIQUE (tenant_id, id),
    CONSTRAINT uq_activity_booking_customer_reference UNIQUE (tenant_id, id, customer_id),
    CONSTRAINT ck_activity_booking_status CHECK (status IN (
        'PENDING_CONFIRMATION','CONFIRMED','CANCELLED','WAITLISTED'
    )),
    CONSTRAINT ck_activity_booking_price CHECK (price >= 0)
);
CREATE UNIQUE INDEX uq_activity_booking_active
    ON activity_booking (tenant_id, activity_session_id, customer_id)
    WHERE status IN ('PENDING_CONFIRMATION','CONFIRMED');
CREATE INDEX idx_activity_booking_session_status
    ON activity_booking (tenant_id, activity_session_id, status);

-- ============================================================
-- 11. RESOURCE OCCUPANCY
-- RESOURCE_BOOKING is the single assignment table for both
-- appointment and group-session resource usage.
-- ============================================================
CREATE TABLE resource_booking (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL,
    branch_id UUID NOT NULL,
    resource_id UUID NOT NULL,
    appointment_id UUID,
    activity_session_id UUID,
    units_reserved INTEGER NOT NULL DEFAULT 1,
    start_at TIMESTAMPTZ NOT NULL,
    end_at TIMESTAMPTZ NOT NULL,
    status VARCHAR(20) NOT NULL DEFAULT 'ACTIVE',
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT fk_resource_booking_resource FOREIGN KEY (tenant_id, branch_id, resource_id)
        REFERENCES resource (tenant_id, branch_id, id),
    CONSTRAINT fk_resource_booking_appointment FOREIGN KEY (tenant_id, appointment_id, branch_id)
        REFERENCES appointment (tenant_id, id, branch_id),
    CONSTRAINT fk_resource_booking_session FOREIGN KEY (tenant_id, activity_session_id, branch_id)
        REFERENCES activity_session (tenant_id, id, branch_id),
    CONSTRAINT ck_resource_booking_owner CHECK (
        (appointment_id IS NOT NULL AND activity_session_id IS NULL) OR
        (appointment_id IS NULL AND activity_session_id IS NOT NULL)
    ),
    CONSTRAINT ck_resource_booking_units CHECK (units_reserved > 0),
    CONSTRAINT ck_resource_booking_dates CHECK (end_at > start_at),
    CONSTRAINT ck_resource_booking_status CHECK (status IN ('ACTIVE','CANCELLED','COMPLETED'))
);
CREATE UNIQUE INDEX uq_resource_booking_appointment_active
    ON resource_booking (tenant_id, appointment_id, resource_id)
    WHERE appointment_id IS NOT NULL AND status = 'ACTIVE';
CREATE UNIQUE INDEX uq_resource_booking_session_active
    ON resource_booking (tenant_id, activity_session_id, resource_id)
    WHERE activity_session_id IS NOT NULL AND status = 'ACTIVE';
CREATE INDEX idx_resource_booking_resource_start
    ON resource_booking (tenant_id, resource_id, start_at)
    WHERE status = 'ACTIVE';

-- ============================================================
-- 12. PAYMENTS
-- Exactly one owner; customer_id must match the owner record.
-- ============================================================
CREATE TABLE payment (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL,
    customer_id UUID NOT NULL,
    appointment_id UUID,
    activity_booking_id UUID,
    amount NUMERIC(12,2) NOT NULL,
    currency VARCHAR(3) NOT NULL DEFAULT 'UYU',
    status VARCHAR(20) NOT NULL DEFAULT 'PENDING',
    payment_method VARCHAR(30),
    provider VARCHAR(50),
    provider_reference VARCHAR(150),
    paid_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    -- Clave candidata necesaria para las FK compuestas desde payment_transaction y refund.
    CONSTRAINT uq_payment_tenant_id UNIQUE (tenant_id, id),
    CONSTRAINT fk_payment_appointment_customer FOREIGN KEY (tenant_id, appointment_id, customer_id)
        REFERENCES appointment (tenant_id, id, customer_id),
    CONSTRAINT fk_payment_activity_booking_customer FOREIGN KEY (tenant_id, activity_booking_id, customer_id)
        REFERENCES activity_booking (tenant_id, id, customer_id),
    CONSTRAINT ck_payment_owner CHECK (
        (appointment_id IS NOT NULL AND activity_booking_id IS NULL) OR
        (appointment_id IS NULL AND activity_booking_id IS NOT NULL)
    ),
    CONSTRAINT ck_payment_amount CHECK (amount > 0),
    CONSTRAINT ck_payment_status CHECK (status IN ('PENDING','PROCESSING','PAID','FAILED','CANCELLED','REFUNDED'))
);
CREATE INDEX idx_payment_tenant_customer ON payment (tenant_id, customer_id);
CREATE UNIQUE INDEX uq_payment_provider_reference
    ON payment (tenant_id, provider, provider_reference)
    WHERE provider_reference IS NOT NULL;

CREATE TABLE payment_transaction (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL,
    payment_id UUID NOT NULL,
    provider_transaction_id VARCHAR(150),
    operation_type VARCHAR(30) NOT NULL,
    status VARCHAR(20) NOT NULL,
    amount NUMERIC(12,2) NOT NULL,
    response_data JSONB,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT fk_payment_transaction_payment FOREIGN KEY (tenant_id, payment_id)
        REFERENCES payment (tenant_id, id),
    CONSTRAINT ck_payment_transaction_amount CHECK (amount > 0)
);
CREATE UNIQUE INDEX uq_payment_provider_transaction
    ON payment_transaction (tenant_id, provider_transaction_id)
    WHERE provider_transaction_id IS NOT NULL;

CREATE TABLE refund (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL,
    payment_id UUID NOT NULL,
    amount NUMERIC(12,2) NOT NULL,
    status VARCHAR(20) NOT NULL DEFAULT 'PENDING',
    provider_reference VARCHAR(150),
    reason TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT fk_refund_payment FOREIGN KEY (tenant_id, payment_id)
        REFERENCES payment (tenant_id, id),
    CONSTRAINT ck_refund_amount CHECK (amount > 0),
    CONSTRAINT ck_refund_status CHECK (status IN ('PENDING','COMPLETED','FAILED'))
);

CREATE TABLE payment_webhook (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenant(id),
    provider VARCHAR(50) NOT NULL,
    provider_event_id VARCHAR(150) NOT NULL,
    payload JSONB NOT NULL,
    processing_status VARCHAR(20) NOT NULL DEFAULT 'PENDING',
    received_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    processed_at TIMESTAMPTZ,
    CONSTRAINT uq_payment_webhook_event UNIQUE (tenant_id, provider, provider_event_id),
    CONSTRAINT ck_payment_webhook_status CHECK (processing_status IN ('PENDING','PROCESSED','FAILED'))
);

-- ============================================================
-- 13. NOTIFICATIONS
-- ============================================================
CREATE TABLE notification_template (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenant(id),
    event_type VARCHAR(80) NOT NULL,
    channel VARCHAR(20) NOT NULL,
    subject_template VARCHAR(255),
    body_template TEXT NOT NULL,
    status VARCHAR(20) NOT NULL DEFAULT 'ACTIVE',
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT uq_notification_template UNIQUE (tenant_id, event_type, channel),
    CONSTRAINT ck_notification_template_channel CHECK (channel IN ('EMAIL','SMS','WHATSAPP','PUSH')),
    CONSTRAINT ck_notification_template_status CHECK (status IN ('ACTIVE','INACTIVE'))
);

CREATE TABLE notification (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenant(id),
    customer_id UUID,
    appointment_id UUID,
    activity_booking_id UUID,
    channel VARCHAR(20) NOT NULL,
    recipient VARCHAR(255) NOT NULL,
    subject VARCHAR(255),
    body TEXT NOT NULL,
    status VARCHAR(20) NOT NULL DEFAULT 'PENDING',
    scheduled_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    sent_at TIMESTAMPTZ,
    error_message TEXT,
    idempotency_key VARCHAR(150),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT fk_notification_customer FOREIGN KEY (tenant_id, customer_id)
        REFERENCES customer (tenant_id, id),
    CONSTRAINT fk_notification_appointment_customer FOREIGN KEY (tenant_id, appointment_id, customer_id)
        REFERENCES appointment (tenant_id, id, customer_id),
    CONSTRAINT fk_notification_activity_booking_customer FOREIGN KEY (tenant_id, activity_booking_id, customer_id)
        REFERENCES activity_booking (tenant_id, id, customer_id),
    CONSTRAINT ck_notification_owner CHECK (
        (appointment_id IS NULL OR (activity_booking_id IS NULL AND customer_id IS NOT NULL)) AND
        (activity_booking_id IS NULL OR (appointment_id IS NULL AND customer_id IS NOT NULL))
    ),
    CONSTRAINT ck_notification_channel CHECK (channel IN ('EMAIL','SMS','WHATSAPP','PUSH')),
    CONSTRAINT ck_notification_status CHECK (status IN ('PENDING','PROCESSING','SENT','FAILED','CANCELLED'))
);
CREATE UNIQUE INDEX uq_notification_idempotency
    ON notification (tenant_id, idempotency_key)
    WHERE idempotency_key IS NOT NULL;
CREATE INDEX idx_notification_pending ON notification (scheduled_at) WHERE status = 'PENDING';

-- ============================================================
-- 14. AUDIT
-- ============================================================
CREATE TABLE audit_log (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenant(id),
    user_id UUID REFERENCES app_user(id),
    entity_type VARCHAR(100) NOT NULL,
    entity_id UUID NOT NULL,
    action VARCHAR(50) NOT NULL,
    old_values JSONB,
    new_values JSONB,
    ip_address INET,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_audit_tenant_entity ON audit_log (tenant_id, entity_type, entity_id, created_at);

-- ============================================================
-- 15. PLANS AND SUBSCRIPTIONS
-- ============================================================
CREATE TABLE plan (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    code VARCHAR(50) NOT NULL UNIQUE,
    name VARCHAR(100) NOT NULL,
    description TEXT,
    price NUMERIC(12,2) NOT NULL,
    currency VARCHAR(3) NOT NULL DEFAULT 'USD',
    billing_period VARCHAR(20) NOT NULL,
    status VARCHAR(20) NOT NULL DEFAULT 'ACTIVE',
    CONSTRAINT ck_plan_price CHECK (price >= 0),
    CONSTRAINT ck_plan_period CHECK (billing_period IN ('MONTHLY','YEARLY','CUSTOM')),
    CONSTRAINT ck_plan_status CHECK (status IN ('ACTIVE','INACTIVE'))
);

CREATE TABLE subscription (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenant(id),
    plan_id UUID NOT NULL REFERENCES plan(id),
    status VARCHAR(20) NOT NULL DEFAULT 'ACTIVE',
    start_at TIMESTAMPTZ NOT NULL,
    end_at TIMESTAMPTZ,
    next_billing_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT uq_subscription_tenant_id UNIQUE (tenant_id, id),
    CONSTRAINT ck_subscription_status CHECK (status IN ('ACTIVE','PAUSED','CANCELLED','EXPIRED')),
    CONSTRAINT ck_subscription_dates CHECK (end_at IS NULL OR end_at >= start_at)
);
CREATE UNIQUE INDEX uq_subscription_active_tenant ON subscription (tenant_id) WHERE status = 'ACTIVE';

CREATE TABLE subscription_history (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL,
    subscription_id UUID NOT NULL,
    previous_plan_id UUID REFERENCES plan(id),
    new_plan_id UUID REFERENCES plan(id),
    previous_status VARCHAR(20),
    new_status VARCHAR(20),
    changed_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT fk_subscription_history FOREIGN KEY (tenant_id, subscription_id)
        REFERENCES subscription (tenant_id, id)
);

CREATE TABLE tenant_feature (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenant(id),
    feature_code VARCHAR(80) NOT NULL,
    enabled BOOLEAN NOT NULL DEFAULT TRUE,
    configuration JSONB NOT NULL DEFAULT '{}'::jsonb,
    CONSTRAINT uq_tenant_feature UNIQUE (tenant_id, feature_code),
    CONSTRAINT ck_tenant_feature_configuration CHECK (jsonb_typeof(configuration) = 'object')
);

-- ============================================================
-- END V1
-- ============================================================
