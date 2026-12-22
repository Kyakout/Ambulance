-- Metropolitan Health Service: Emergency Ambulance Dispatch & Bed Tracking Schema
-- Idempotent initialization script for PostgreSQL 15

CREATE TABLE IF NOT EXISTS hospitals (
    id SERIAL PRIMARY KEY,
    name VARCHAR(150) NOT NULL UNIQUE,
    district VARCHAR(100) NOT NULL,
    icu_beds_available INT NOT NULL DEFAULT 0 CHECK (icu_beds_available >= 0),
    trauma_beds_available INT NOT NULL DEFAULT 0 CHECK (trauma_beds_available >= 0),
    er_wait_minutes INT NOT NULL DEFAULT 0 CHECK (er_wait_minutes >= 0),
    updated_at TIMESTAMP NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS ambulances (
    id SERIAL PRIMARY KEY,
    unit_code VARCHAR(32) NOT NULL UNIQUE,
    status VARCHAR(32) NOT NULL CHECK (status IN ('AVAILABLE', 'DISPATCHED', 'EN_ROUTE')),
    latitude DECIMAL(9, 6) NOT NULL,
    longitude DECIMAL(9, 6) NOT NULL,
    assigned_hospital_id INT NULL REFERENCES hospitals(id) ON DELETE SET NULL,
    last_ping TIMESTAMP NOT NULL DEFAULT NOW()
);

-- Seed 8 realistic metropolitan hospitals (at least one starts at 1 ICU bed for instant alert testing)
INSERT INTO hospitals (name, district, icu_beds_available, trauma_beds_available, er_wait_minutes)
VALUES
    ('Central Metro General',       'Downtown',       1, 4, 28),
    ('St. Claire Trauma Center',    'Midtown',        5, 7, 15),
    ('Harborview Medical Center',   'Waterfront',     3, 5, 22),
    ('Northside University Hospital','North District', 8, 9, 12),
    ('Eastgate Emergency Clinic',   'East Quarter',   2, 3, 35),
    ('Riverside Cardiac & ICU',     'Westbank',       4, 2, 18),
    ('Southpark Regional Hospital', 'South District', 6, 6, 14),
    ('Oakridge Memorial Hospital',  'Uptown',         2, 4, 25)
ON CONFLICT (name) DO NOTHING;

-- Seed 10 ambulance units (AMB-101 to AMB-110)
INSERT INTO ambulances (unit_code, status, latitude, longitude, assigned_hospital_id)
VALUES
    ('AMB-101', 'AVAILABLE',  30.044420, 31.235712, NULL),
    ('AMB-102', 'DISPATCHED', 30.056104, 31.249821, (SELECT id FROM hospitals WHERE name = 'Central Metro General')),
    ('AMB-103', 'AVAILABLE',  30.028915, 31.210443, NULL),
    ('AMB-104', 'EN_ROUTE',   30.071530, 31.262190, (SELECT id FROM hospitals WHERE name = 'St. Claire Trauma Center')),
    ('AMB-105', 'AVAILABLE',  30.015872, 31.278310, NULL),
    ('AMB-106', 'DISPATCHED', 30.088211, 31.224905, (SELECT id FROM hospitals WHERE name = 'Harborview Medical Center')),
    ('AMB-107', 'AVAILABLE',  30.039402, 31.301255, NULL),
    ('AMB-108', 'EN_ROUTE',   30.062019, 31.198430, (SELECT id FROM hospitals WHERE name = 'Northside University Hospital')),
    ('AMB-109', 'AVAILABLE',  30.008140, 31.241678, NULL),
    ('AMB-110', 'AVAILABLE',  30.095610, 31.287412, NULL)
ON CONFLICT (unit_code) DO NOTHING;
