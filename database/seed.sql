-- CliTrion — Seed Data
-- Run once after init.sql and functions.sql

-- ─── CLINIC ───────────────────────────────────────────────────────────────────
INSERT INTO clinics (id, name, phone, email, address, settings)
VALUES (
    '00000000-0000-0000-0000-000000000001',
    'CliTrion Medical Clinic',
    '+351912345678',
    'clinica@clitrion.pt',
    'Rua da Saúde, 123, 1000-001 Lisboa',
    '{
        "timezone": "Europe/Lisbon",
        "slot_duration_minutes": 30,
        "reminder_24h": true,
        "reminder_1h": true,
        "review_request": true,
        "reactivation_days": 90,
        "max_ai_escalation_turns": 4
    }'
)
ON CONFLICT (id) DO NOTHING;

-- ─── DOCTOR ───────────────────────────────────────────────────────────────────
INSERT INTO doctors (id, clinic_id, name, specialties, slot_duration_minutes)
VALUES (
    '00000000-0000-0000-0000-000000000002',
    '00000000-0000-0000-0000-000000000001',
    'Dr. João Silva',
    ARRAY['Medicina Geral e Familiar', 'Medicina Preventiva', 'Pediatria', 'Cardiologia'],
    30
)
ON CONFLICT (id) DO NOTHING;

-- ─── AVAILABILITY TEMPLATES ───────────────────────────────────────────────────
-- Monday to Friday: 09:00-13:00 and 14:00-17:30
-- day_of_week: 0=Sun, 1=Mon, 2=Tue, 3=Wed, 4=Thu, 5=Fri, 6=Sat

INSERT INTO availability_templates (doctor_id, day_of_week, start_time, end_time)
VALUES
    -- Segunda-feira
    ('00000000-0000-0000-0000-000000000002', 1, '09:00', '13:00'),
    ('00000000-0000-0000-0000-000000000002', 1, '14:00', '17:30'),
    -- Terça-feira
    ('00000000-0000-0000-0000-000000000002', 2, '09:00', '13:00'),
    ('00000000-0000-0000-0000-000000000002', 2, '14:00', '17:30'),
    -- Quarta-feira
    ('00000000-0000-0000-0000-000000000002', 3, '09:00', '13:00'),
    ('00000000-0000-0000-0000-000000000002', 3, '14:00', '17:30'),
    -- Quinta-feira
    ('00000000-0000-0000-0000-000000000002', 4, '09:00', '13:00'),
    ('00000000-0000-0000-0000-000000000002', 4, '14:00', '17:30'),
    -- Sexta-feira
    ('00000000-0000-0000-0000-000000000002', 5, '09:00', '13:00'),
    ('00000000-0000-0000-0000-000000000002', 5, '14:00', '17:00')
ON CONFLICT DO NOTHING;
