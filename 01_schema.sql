-- Turkish Airline Management System
-- File 1: schema (tables, keys, constraints).
-- Run this first in the turkish_airlines database.

DROP SCHEMA IF EXISTS airline CASCADE;
CREATE SCHEMA airline;
SET search_path TO airline;

-- btree_gist lets one exclusion constraint compare an id and a time range.
CREATE EXTENSION IF NOT EXISTS btree_gist;

-- Airports. The IATA code is the natural key, airport_id is the surrogate key.
CREATE TABLE airports (
    airport_id  SERIAL PRIMARY KEY,
    iata_code   CHAR(3) NOT NULL UNIQUE CHECK (iata_code ~ '^[A-Z]{3}$'),
    name        VARCHAR(100) NOT NULL,
    city        VARCHAR(60) NOT NULL,
    country     VARCHAR(60) NOT NULL,
    timezone    VARCHAR(40) NOT NULL
);

-- Aircraft types (A321neo, B777 and so on). Seat maps belong to a model.
CREATE TABLE aircraft_models (
    model_id      SERIAL PRIMARY KEY,
    manufacturer  VARCHAR(40) NOT NULL,
    model_name    VARCHAR(40) NOT NULL,
    range_km      INTEGER NOT NULL CHECK (range_km > 0),
    UNIQUE (manufacturer, model_name)
);

-- One row per seat on a model's seat map.
CREATE TABLE seats (
    seat_id      SERIAL PRIMARY KEY,
    model_id     INTEGER NOT NULL REFERENCES aircraft_models (model_id) ON DELETE CASCADE,
    seat_no      VARCHAR(4) NOT NULL CHECK (seat_no ~ '^[0-9]{1,2}[A-K]$'),
    cabin_class  VARCHAR(10) NOT NULL CHECK (cabin_class IN ('business', 'economy')),
    UNIQUE (model_id, seat_no),
    UNIQUE (seat_id, model_id)          -- target for the composite FK in tickets
);

-- Physical planes in the fleet.
CREATE TABLE aircraft (
    aircraft_id   SERIAL PRIMARY KEY,
    registration  VARCHAR(10) NOT NULL UNIQUE CHECK (registration ~ '^TC-[A-Z]{3}$'),
    model_id      INTEGER NOT NULL REFERENCES aircraft_models (model_id),
    name          VARCHAR(40),
    in_service    BOOLEAN NOT NULL DEFAULT TRUE,
    UNIQUE (aircraft_id, model_id)      -- target for the composite FK in flights
);

-- A route is a pair of airports. The same pair can only exist once.
CREATE TABLE routes (
    route_id                SERIAL PRIMARY KEY,
    origin_airport_id       INTEGER NOT NULL REFERENCES airports (airport_id),
    destination_airport_id  INTEGER NOT NULL REFERENCES airports (airport_id),
    distance_km             INTEGER NOT NULL CHECK (distance_km > 0),
    CHECK (origin_airport_id <> destination_airport_id),
    UNIQUE (origin_airport_id, destination_airport_id)
);

-- A flight is one departure of a route on a date, flown by one aircraft.
CREATE TABLE flights (
    flight_id       SERIAL PRIMARY KEY,
    flight_number   VARCHAR(6) NOT NULL CHECK (flight_number ~ '^TK[0-9]{1,4}$'),
    route_id        INTEGER NOT NULL REFERENCES routes (route_id),
    aircraft_id     INTEGER NOT NULL,
    model_id        INTEGER NOT NULL,
    departure_time  TIMESTAMPTZ NOT NULL,
    arrival_time    TIMESTAMPTZ NOT NULL,
    status          VARCHAR(10) NOT NULL DEFAULT 'scheduled'
                    CHECK (status IN ('scheduled', 'boarding', 'departed', 'arrived', 'delayed', 'cancelled')),
    economy_fare    NUMERIC(10, 2) NOT NULL CHECK (economy_fare > 0),
    business_fare   NUMERIC(10, 2) NOT NULL CHECK (business_fare > 0),
    CHECK (arrival_time > departure_time),
    CHECK (business_fare >= economy_fare),
    -- model_id is copied from aircraft so tickets can check that a seat exists on this plane.
    FOREIGN KEY (aircraft_id, model_id) REFERENCES aircraft (aircraft_id, model_id),
    UNIQUE (flight_number, departure_time),
    UNIQUE (flight_id, model_id),
    -- One aircraft cannot fly two flights at the same time (cancelled flights do not count).
    CONSTRAINT no_aircraft_overlap EXCLUDE USING gist (
        aircraft_id WITH =,
        tstzrange(departure_time, arrival_time) WITH &&
    ) WHERE (status <> 'cancelled')
);

-- Passengers. Passport number and email are unique.
CREATE TABLE passengers (
    passenger_id   SERIAL PRIMARY KEY,
    first_name     VARCHAR(50) NOT NULL,
    last_name      VARCHAR(50) NOT NULL,
    passport_no    VARCHAR(20) NOT NULL UNIQUE,
    nationality    CHAR(2) NOT NULL CHECK (nationality ~ '^[A-Z]{2}$'),
    date_of_birth  DATE NOT NULL CHECK (date_of_birth > DATE '1900-01-01'),
    email          VARCHAR(100) UNIQUE CHECK (email LIKE '%_@_%._%'),
    phone          VARCHAR(20)
);

-- Miles&Smiles loyalty account. 1:1 with passengers (passenger_id is both PK and FK).
CREATE TABLE loyalty_accounts (
    passenger_id  INTEGER PRIMARY KEY REFERENCES passengers (passenger_id) ON DELETE CASCADE,
    member_no     VARCHAR(12) NOT NULL UNIQUE,
    tier          VARCHAR(12) NOT NULL DEFAULT 'classic'
                  CHECK (tier IN ('classic', 'classic_plus', 'elite', 'elite_plus')),
    miles         INTEGER NOT NULL DEFAULT 0 CHECK (miles >= 0),
    joined_on     DATE NOT NULL DEFAULT CURRENT_DATE
);

-- A booking (PNR) groups one or more tickets that were bought together.
CREATE TABLE bookings (
    booking_id     SERIAL PRIMARY KEY,
    pnr            CHAR(6) NOT NULL UNIQUE CHECK (pnr ~ '^[A-Z0-9]{6}$'),
    contact_email  VARCHAR(100) NOT NULL CHECK (contact_email LIKE '%_@_%._%'),
    created_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
    status         VARCHAR(10) NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'cancelled'))
);

-- A ticket is one passenger on one flight in one seat.
CREATE TABLE tickets (
    ticket_id     SERIAL PRIMARY KEY,
    ticket_no     CHAR(13) NOT NULL UNIQUE CHECK (ticket_no ~ '^235[0-9]{10}$'),
    booking_id    INTEGER NOT NULL REFERENCES bookings (booking_id),
    passenger_id  INTEGER NOT NULL REFERENCES passengers (passenger_id),
    flight_id     INTEGER NOT NULL,
    model_id      INTEGER NOT NULL,
    seat_id       INTEGER NOT NULL,
    fare          NUMERIC(10, 2) NOT NULL CHECK (fare >= 0),
    status        VARCHAR(10) NOT NULL DEFAULT 'booked'
                  CHECK (status IN ('booked', 'checked_in', 'boarded', 'flown', 'cancelled', 'no_show')),
    issued_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
    -- The seat must exist on the model that flies this flight.
    FOREIGN KEY (flight_id, model_id) REFERENCES flights (flight_id, model_id),
    FOREIGN KEY (seat_id, model_id) REFERENCES seats (seat_id, model_id)
);

-- No double booking: one active ticket per seat per flight,
-- and one active ticket per passenger per flight.
CREATE UNIQUE INDEX uq_ticket_seat_per_flight
    ON tickets (flight_id, seat_id) WHERE status <> 'cancelled';
CREATE UNIQUE INDEX uq_ticket_passenger_per_flight
    ON tickets (flight_id, passenger_id) WHERE status <> 'cancelled';

-- Payments for a booking. A booking can be paid in parts or refunded.
CREATE TABLE payments (
    payment_id  SERIAL PRIMARY KEY,
    booking_id  INTEGER NOT NULL REFERENCES bookings (booking_id),
    amount      NUMERIC(10, 2) NOT NULL CHECK (amount <> 0),   -- negative amount = refund
    method      VARCHAR(10) NOT NULL CHECK (method IN ('card', 'cash', 'miles', 'transfer')),
    paid_at     TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Foreign keys are not indexed automatically in PostgreSQL. These two are needed
-- from the start, because v_booking_balance looks up tickets and payments by booking.
CREATE INDEX idx_tickets_booking  ON tickets (booking_id);
CREATE INDEX idx_payments_booking ON payments (booking_id);

-- Checked baggage for a ticket.
CREATE TABLE baggage (
    baggage_id  SERIAL PRIMARY KEY,
    ticket_id   INTEGER NOT NULL REFERENCES tickets (ticket_id) ON DELETE CASCADE,
    tag_no      VARCHAR(10) NOT NULL UNIQUE,
    weight_kg   NUMERIC(4, 1) NOT NULL CHECK (weight_kg > 0 AND weight_kg <= 32)
);

-- Crew and their assignment to flights (many-to-many).
CREATE TABLE crew_members (
    crew_id     SERIAL PRIMARY KEY,
    first_name  VARCHAR(50) NOT NULL,
    last_name   VARCHAR(50) NOT NULL,
    role        VARCHAR(15) NOT NULL CHECK (role IN ('captain', 'first_officer', 'purser', 'cabin_crew')),
    hired_on    DATE NOT NULL
);

CREATE TABLE flight_crew (
    flight_id  INTEGER NOT NULL REFERENCES flights (flight_id) ON DELETE CASCADE,
    crew_id    INTEGER NOT NULL REFERENCES crew_members (crew_id),
    PRIMARY KEY (flight_id, crew_id)
);

-- History tables. Rows are added by triggers in 03_functions.sql, never updated.
CREATE TABLE ticket_history (
    history_id   BIGSERIAL PRIMARY KEY,
    ticket_id    INTEGER NOT NULL REFERENCES tickets (ticket_id) ON DELETE CASCADE,
    changed_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
    changed_by   TEXT NOT NULL DEFAULT current_user,
    old_status   VARCHAR(10),
    new_status   VARCHAR(10) NOT NULL,
    old_seat_id  INTEGER REFERENCES seats (seat_id),
    new_seat_id  INTEGER REFERENCES seats (seat_id)
);

CREATE TABLE flight_status_history (
    history_id  BIGSERIAL PRIMARY KEY,
    flight_id   INTEGER NOT NULL REFERENCES flights (flight_id) ON DELETE CASCADE,
    changed_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
    changed_by  TEXT NOT NULL DEFAULT current_user,
    old_status  VARCHAR(10),
    new_status  VARCHAR(10) NOT NULL
);
