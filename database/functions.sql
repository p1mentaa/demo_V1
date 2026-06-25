-- CliTrion — PostgreSQL Functions
-- Availability engine: calendar is NEVER the source of truth. This is.

-- ─── GET AVAILABLE SLOTS ──────────────────────────────────────────────────────
-- Returns available 30-min slots for a doctor on a given date.
-- Excludes: past slots, existing appointments, blocked periods.
CREATE OR REPLACE FUNCTION get_available_slots(
    p_doctor_id   UUID,
    p_date        DATE,
    p_timezone    TEXT DEFAULT 'Europe/Lisbon'
)
RETURNS TABLE (
    slot_start  TIMESTAMPTZ,
    slot_end    TIMESTAMPTZ,
    label_time  TEXT,
    label_full  TEXT
) AS $$
DECLARE
    v_day_of_week       INT;
    v_slot_duration     INT;
    v_template          RECORD;
    v_current_slot_start TIMESTAMPTZ;
    v_current_slot_end  TIMESTAMPTZ;
    v_day_start         TIMESTAMPTZ;
BEGIN
    v_day_of_week := EXTRACT(DOW FROM p_date)::INT;

    SELECT slot_duration_minutes INTO v_slot_duration
    FROM doctors WHERE id = p_doctor_id;

    IF v_slot_duration IS NULL THEN
        RAISE EXCEPTION 'Doctor % not found', p_doctor_id;
    END IF;

    FOR v_template IN
        SELECT start_time, end_time
        FROM availability_templates
        WHERE doctor_id = p_doctor_id
          AND day_of_week = v_day_of_week
          AND is_active = TRUE
        ORDER BY start_time
    LOOP
        v_current_slot_start := (p_date::TEXT || ' ' || v_template.start_time::TEXT)::TIMESTAMP
                                AT TIME ZONE p_timezone;

        WHILE v_current_slot_start + (v_slot_duration || ' minutes')::INTERVAL
              <= (p_date::TEXT || ' ' || v_template.end_time::TEXT)::TIMESTAMP AT TIME ZONE p_timezone
        LOOP
            v_current_slot_end := v_current_slot_start + (v_slot_duration || ' minutes')::INTERVAL;

            -- Slot must be at least 30 min in the future
            IF v_current_slot_start > NOW() + INTERVAL '30 minutes' THEN
                -- No conflicting active appointment
                IF NOT EXISTS (
                    SELECT 1 FROM appointments a
                    WHERE a.doctor_id = p_doctor_id
                      AND a.status NOT IN ('cancelled')
                      AND a.start_at < v_current_slot_end
                      AND a.end_at > v_current_slot_start
                ) THEN
                    -- No slot block
                    IF NOT EXISTS (
                        SELECT 1 FROM slot_blocks sb
                        WHERE sb.doctor_id = p_doctor_id
                          AND sb.start_at < v_current_slot_end
                          AND sb.end_at > v_current_slot_start
                    ) THEN
                        slot_start := v_current_slot_start;
                        slot_end   := v_current_slot_end;
                        label_time := TO_CHAR(v_current_slot_start AT TIME ZONE p_timezone, 'HH24:MI');
                        label_full := TO_CHAR(v_current_slot_start AT TIME ZONE p_timezone, 'DD/MM/YYYY HH24:MI');
                        RETURN NEXT;
                    END IF;
                END IF;
            END IF;

            v_current_slot_start := v_current_slot_end;
        END LOOP;
    END LOOP;
END;
$$ LANGUAGE plpgsql STABLE;

-- ─── GET AVAILABLE SLOTS FOR DATE RANGE ───────────────────────────────────────
-- Returns available slots across N days starting from p_from_date
CREATE OR REPLACE FUNCTION get_available_slots_range(
    p_doctor_id   UUID,
    p_from_date   DATE,
    p_days        INT DEFAULT 7,
    p_timezone    TEXT DEFAULT 'Europe/Lisbon'
)
RETURNS TABLE (
    slot_date   DATE,
    slot_start  TIMESTAMPTZ,
    slot_end    TIMESTAMPTZ,
    label_time  TEXT,
    label_full  TEXT
) AS $$
DECLARE
    v_date DATE;
BEGIN
    FOR i IN 0..(p_days - 1) LOOP
        v_date := p_from_date + i;
        RETURN QUERY
            SELECT v_date, s.slot_start, s.slot_end, s.label_time, s.label_full
            FROM get_available_slots(p_doctor_id, v_date, p_timezone) s;
    END LOOP;
END;
$$ LANGUAGE plpgsql STABLE;

-- ─── PATIENT UPSERT ───────────────────────────────────────────────────────────
-- Idempotent: lookup by normalized phone, create if not found, update if found.
-- Returns patient row.
CREATE OR REPLACE FUNCTION upsert_patient(
    p_clinic_id   UUID,
    p_phone       TEXT,
    p_name        TEXT DEFAULT NULL,
    p_email       TEXT DEFAULT NULL,
    p_source      TEXT DEFAULT 'unknown'
)
RETURNS patients AS $$
DECLARE
    v_phone_normalized TEXT;
    v_patient          patients;
BEGIN
    v_phone_normalized := regexp_replace(p_phone, '[^0-9]', '', 'g');

    -- Try to find existing patient
    SELECT * INTO v_patient
    FROM patients
    WHERE clinic_id = p_clinic_id
      AND phone_normalized = v_phone_normalized;

    IF FOUND THEN
        -- Update only fields that are provided and non-null
        UPDATE patients SET
            name       = COALESCE(p_name, name),
            email      = COALESCE(p_email, email),
            updated_at = NOW()
        WHERE id = v_patient.id
        RETURNING * INTO v_patient;
    ELSE
        -- Create new patient
        INSERT INTO patients (clinic_id, phone, name, email, source)
        VALUES (p_clinic_id, p_phone, p_name, p_email, p_source)
        RETURNING * INTO v_patient;
    END IF;

    RETURN v_patient;
END;
$$ LANGUAGE plpgsql;

-- ─── BOOK APPOINTMENT (with conflict check) ───────────────────────────────────
CREATE OR REPLACE FUNCTION book_appointment(
    p_clinic_id   UUID,
    p_patient_id  UUID,
    p_doctor_id   UUID,
    p_specialty   TEXT,
    p_start_at    TIMESTAMPTZ,
    p_end_at      TIMESTAMPTZ,
    p_notes       TEXT DEFAULT NULL
)
RETURNS appointments AS $$
DECLARE
    v_appointment appointments;
BEGIN
    -- Conflict check (serializable-safe via advisory lock)
    PERFORM pg_advisory_xact_lock(hashtext(p_doctor_id::TEXT || p_start_at::TEXT));

    IF EXISTS (
        SELECT 1 FROM appointments
        WHERE doctor_id = p_doctor_id
          AND status NOT IN ('cancelled')
          AND start_at < p_end_at
          AND end_at > p_start_at
    ) THEN
        RAISE EXCEPTION 'SLOT_CONFLICT: O horário % já está ocupado', p_start_at;
    END IF;

    INSERT INTO appointments (
        clinic_id, patient_id, doctor_id, specialty,
        start_at, end_at, status, notes
    ) VALUES (
        p_clinic_id, p_patient_id, p_doctor_id, p_specialty,
        p_start_at, p_end_at, 'confirmed', p_notes
    )
    RETURNING * INTO v_appointment;

    -- Update patient last appointment
    UPDATE patients SET last_appointment_at = p_start_at WHERE id = p_patient_id;

    RETURN v_appointment;
END;
$$ LANGUAGE plpgsql;
