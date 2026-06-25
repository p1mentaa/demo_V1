-- CliTrion Medical Clinic — PostgreSQL Schema
-- Source of truth for all data. Calendar is NEVER the source of truth.

CREATE EXTENSION IF NOT EXISTS "uuid-ossp";
CREATE EXTENSION IF NOT EXISTS "pg_trgm";

-- ─── CLINICS ──────────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS clinics (
    id          UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    name        TEXT NOT NULL,
    phone       TEXT,
    email       TEXT,
    address     TEXT,
    settings    JSONB NOT NULL DEFAULT '{}',
    created_at  TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- ─── DOCTORS ──────────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS doctors (
    id                      UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    clinic_id               UUID NOT NULL REFERENCES clinics(id) ON DELETE CASCADE,
    name                    TEXT NOT NULL,
    specialties             TEXT[] NOT NULL DEFAULT '{}',
    slot_duration_minutes   INT NOT NULL DEFAULT 30,
    created_at              TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- ─── AVAILABILITY TEMPLATES (weekly recurring schedule) ───────────────────────
CREATE TABLE IF NOT EXISTS availability_templates (
    id              UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    doctor_id       UUID NOT NULL REFERENCES doctors(id) ON DELETE CASCADE,
    day_of_week     INT NOT NULL CHECK (day_of_week BETWEEN 0 AND 6), -- 0=Sun, 1=Mon
    start_time      TIME NOT NULL,
    end_time        TIME NOT NULL,
    is_active       BOOLEAN NOT NULL DEFAULT TRUE,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT valid_time_range CHECK (end_time > start_time)
);

-- ─── SLOT BLOCKS (manual overrides: holidays, vacations, etc.) ────────────────
CREATE TABLE IF NOT EXISTS slot_blocks (
    id          UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    doctor_id   UUID NOT NULL REFERENCES doctors(id) ON DELETE CASCADE,
    start_at    TIMESTAMPTZ NOT NULL,
    end_at      TIMESTAMPTZ NOT NULL,
    reason      TEXT,
    created_at  TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT valid_block_range CHECK (end_at > start_at)
);

-- ─── PATIENTS ─────────────────────────────────────────────────────────────────
-- Phone is the primary identifier. Email is secondary. Never create duplicates.
CREATE TABLE IF NOT EXISTS patients (
    id                  UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    clinic_id           UUID NOT NULL REFERENCES clinics(id) ON DELETE CASCADE,
    phone               TEXT NOT NULL,
    phone_normalized    TEXT GENERATED ALWAYS AS (regexp_replace(phone, '[^0-9]', '', 'g')) STORED,
    email               TEXT,
    name                TEXT,
    source              TEXT NOT NULL DEFAULT 'unknown'
                            CHECK (source IN ('website', 'whatsapp', 'manual', 'unknown')),
    last_appointment_at TIMESTAMPTZ,
    metadata            JSONB NOT NULL DEFAULT '{}',
    created_at          TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at          TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (clinic_id, phone_normalized)
);

-- ─── APPOINTMENTS ─────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS appointments (
    id                      UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    clinic_id               UUID NOT NULL REFERENCES clinics(id) ON DELETE CASCADE,
    patient_id              UUID NOT NULL REFERENCES patients(id) ON DELETE RESTRICT,
    doctor_id               UUID NOT NULL REFERENCES doctors(id) ON DELETE RESTRICT,
    specialty               TEXT NOT NULL,
    start_at                TIMESTAMPTZ NOT NULL,
    end_at                  TIMESTAMPTZ NOT NULL,
    status                  TEXT NOT NULL DEFAULT 'confirmed'
                                CHECK (status IN (
                                    'pending_confirmation',
                                    'confirmed',
                                    'reminder_24h_sent',
                                    'reminder_1h_sent',
                                    'completed',
                                    'cancelled',
                                    'no_show'
                                )),
    notes                   TEXT,
    reminder_24h_sent_at    TIMESTAMPTZ,
    reminder_1h_sent_at     TIMESTAMPTZ,
    review_sent_at          TIMESTAMPTZ,
    cancel_reason           TEXT,
    cancelled_at            TIMESTAMPTZ,
    created_at              TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at              TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT valid_appointment_range CHECK (end_at > start_at)
);

-- ─── CONVERSATIONS ────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS conversations (
    id              UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    patient_id      UUID REFERENCES patients(id) ON DELETE SET NULL,
    channel         TEXT NOT NULL DEFAULT 'whatsapp'
                        CHECK (channel IN ('whatsapp', 'website', 'email', 'phone')),
    external_phone  TEXT,
    status          TEXT NOT NULL DEFAULT 'active'
                        CHECK (status IN ('active', 'waiting_human', 'resolved', 'closed')),
    context         JSONB NOT NULL DEFAULT '[]',  -- AI message history (last N turns)
    escalated_at    TIMESTAMPTZ,
    resolved_at     TIMESTAMPTZ,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    last_message_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- ─── MESSAGES ─────────────────────────────────────────────────────────────────
-- Every message ever sent or received. Never lost.
CREATE TABLE IF NOT EXISTS messages (
    id              UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    conversation_id UUID NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
    patient_id      UUID REFERENCES patients(id) ON DELETE SET NULL,
    direction       TEXT NOT NULL CHECK (direction IN ('inbound', 'outbound')),
    content         TEXT NOT NULL,
    message_type    TEXT NOT NULL DEFAULT 'text'
                        CHECK (message_type IN ('text', 'template', 'system', 'media')),
    external_id     TEXT,
    metadata        JSONB NOT NULL DEFAULT '{}',
    created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- ─── AUDIT EVENTS (event sourcing — every state change is recorded) ───────────
CREATE TABLE IF NOT EXISTS audit_events (
    id              UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    entity_type     TEXT NOT NULL,
    entity_id       UUID,
    event_type      TEXT NOT NULL,
    payload         JSONB NOT NULL DEFAULT '{}',
    created_by      TEXT NOT NULL DEFAULT 'system',
    created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- ─── INDEXES ──────────────────────────────────────────────────────────────────
CREATE INDEX IF NOT EXISTS idx_patients_phone_normalized   ON patients(phone_normalized);
CREATE INDEX IF NOT EXISTS idx_patients_clinic_id          ON patients(clinic_id);
CREATE INDEX IF NOT EXISTS idx_patients_email              ON patients(email);
CREATE INDEX IF NOT EXISTS idx_appointments_patient_id     ON appointments(patient_id);
CREATE INDEX IF NOT EXISTS idx_appointments_doctor_id      ON appointments(doctor_id);
CREATE INDEX IF NOT EXISTS idx_appointments_start_at       ON appointments(start_at);
CREATE INDEX IF NOT EXISTS idx_appointments_status         ON appointments(status);
CREATE INDEX IF NOT EXISTS idx_appointments_slot           ON appointments(doctor_id, start_at) WHERE status NOT IN ('cancelled');
CREATE INDEX IF NOT EXISTS idx_conversations_patient_id    ON conversations(patient_id);
CREATE INDEX IF NOT EXISTS idx_conversations_phone         ON conversations(external_phone);
CREATE INDEX IF NOT EXISTS idx_messages_conversation_id    ON messages(conversation_id);
CREATE INDEX IF NOT EXISTS idx_messages_created_at         ON messages(created_at);
CREATE INDEX IF NOT EXISTS idx_audit_events_entity         ON audit_events(entity_type, entity_id);
CREATE INDEX IF NOT EXISTS idx_audit_events_created_at     ON audit_events(created_at);
CREATE INDEX IF NOT EXISTS idx_audit_events_type           ON audit_events(event_type);

-- ─── TRIGGERS ─────────────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION trigger_update_updated_at()
RETURNS TRIGGER AS $$
BEGIN
    NEW.updated_at = NOW();
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER patients_updated_at
    BEFORE UPDATE ON patients
    FOR EACH ROW EXECUTE FUNCTION trigger_update_updated_at();

CREATE TRIGGER appointments_updated_at
    BEFORE UPDATE ON appointments
    FOR EACH ROW EXECUTE FUNCTION trigger_update_updated_at();

CREATE TRIGGER conversations_updated_at
    BEFORE UPDATE ON conversations
    FOR EACH ROW EXECUTE FUNCTION trigger_update_updated_at();
