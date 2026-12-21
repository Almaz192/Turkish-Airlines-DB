-- Turkish Airline Management System
-- File 2: triggers, business functions and report views.
-- Run after 01_schema.sql.

SET search_path TO airline;

-- Ticket numbers start with 235, the Turkish Airlines ticketing prefix.
CREATE SEQUENCE ticket_no_seq START 1000000001;

------------------------------------------------------------
-- Triggers: history and business rules
------------------------------------------------------------

-- Every new ticket, status change or seat change is written to ticket_history.
CREATE FUNCTION log_ticket_change() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        INSERT INTO ticket_history (ticket_id, old_status, new_status, old_seat_id, new_seat_id)
        VALUES (NEW.ticket_id, NULL, NEW.status, NULL, NEW.seat_id);
    ELSIF NEW.status IS DISTINCT FROM OLD.status OR NEW.seat_id IS DISTINCT FROM OLD.seat_id THEN
        INSERT INTO ticket_history (ticket_id, old_status, new_status, old_seat_id, new_seat_id)
        VALUES (NEW.ticket_id, OLD.status, NEW.status, OLD.seat_id, NEW.seat_id);
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_ticket_history
AFTER INSERT OR UPDATE OF status, seat_id ON tickets
FOR EACH ROW EXECUTE FUNCTION log_ticket_change();

-- Every flight status change is written to flight_status_history.
CREATE FUNCTION log_flight_status() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
    IF TG_OP = 'INSERT' OR NEW.status IS DISTINCT FROM OLD.status THEN
        INSERT INTO flight_status_history (flight_id, old_status, new_status)
        VALUES (NEW.flight_id, CASE WHEN TG_OP = 'UPDATE' THEN OLD.status END, NEW.status);
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_flight_status_history
AFTER INSERT OR UPDATE OF status ON flights
FOR EACH ROW EXECUTE FUNCTION log_flight_status();

-- New tickets can only be sold on flights that are still open.
CREATE FUNCTION check_flight_open() RETURNS trigger
LANGUAGE plpgsql AS $$
DECLARE
    v_status VARCHAR(10);
BEGIN
    SELECT status INTO v_status FROM flights WHERE flight_id = NEW.flight_id;
    IF v_status NOT IN ('scheduled', 'delayed') THEN
        RAISE EXCEPTION 'Flight % is %, tickets cannot be sold', NEW.flight_id, v_status;
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_ticket_flight_open
BEFORE INSERT ON tickets
FOR EACH ROW EXECUTE FUNCTION check_flight_open();

-- A crew member cannot be on two flights that overlap in time.
CREATE FUNCTION check_crew_overlap() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
    IF EXISTS (
        SELECT 1
        FROM flight_crew fc
        JOIN flights other ON other.flight_id = fc.flight_id
        JOIN flights this  ON this.flight_id = NEW.flight_id
        WHERE fc.crew_id = NEW.crew_id
          AND fc.flight_id <> NEW.flight_id
          AND other.status <> 'cancelled'
          AND tstzrange(other.departure_time, other.arrival_time)
              && tstzrange(this.departure_time, this.arrival_time)
    ) THEN
        RAISE EXCEPTION 'Crew member % is already on another flight at that time', NEW.crew_id;
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_crew_overlap
BEFORE INSERT OR UPDATE ON flight_crew
FOR EACH ROW EXECUTE FUNCTION check_crew_overlap();

------------------------------------------------------------
-- Business functions
------------------------------------------------------------

-- Finds a flight by number and departure date, for example find_flight('TK346', CURRENT_DATE + 1).
CREATE FUNCTION find_flight(p_flight_number VARCHAR, p_day DATE) RETURNS INTEGER
LANGUAGE sql STABLE AS $$
    SELECT flight_id FROM flights
    WHERE flight_number = p_flight_number AND departure_time::date = p_day
$$;

-- Creates an empty booking and returns its new 6 character PNR.
CREATE FUNCTION create_booking(p_contact_email VARCHAR) RETURNS CHAR(6)
LANGUAGE plpgsql AS $$
DECLARE
    v_pnr CHAR(6);
BEGIN
    LOOP
        SELECT string_agg(substr('ABCDEFGHJKLMNPQRSTUVWXYZ23456789', (random() * 31)::int + 1, 1), '')
        INTO v_pnr
        FROM generate_series(1, 6);
        EXIT WHEN NOT EXISTS (SELECT 1 FROM bookings WHERE pnr = v_pnr);
    END LOOP;

    INSERT INTO bookings (pnr, contact_email) VALUES (v_pnr, p_contact_email);
    RETURN v_pnr;
END;
$$;

-- Books one seat for one passenger and returns the ticket number.
-- The flight row is locked FOR UPDATE, so two sessions booking the same flight
-- wait for each other instead of selling the same seat twice.
CREATE FUNCTION book_ticket(p_pnr CHAR(6), p_passenger_id INTEGER,
                            p_flight_id INTEGER, p_seat_no VARCHAR) RETURNS CHAR(13)
LANGUAGE plpgsql AS $$
DECLARE
    v_flight     flights%ROWTYPE;
    v_booking_id INTEGER;
    v_seat       seats%ROWTYPE;
    v_ticket_no  CHAR(13);
BEGIN
    SELECT * INTO v_flight FROM flights WHERE flight_id = p_flight_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Flight % does not exist', p_flight_id;
    END IF;

    SELECT booking_id INTO v_booking_id FROM bookings WHERE pnr = p_pnr AND status = 'active';
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Booking % not found or cancelled', p_pnr;
    END IF;

    SELECT * INTO v_seat FROM seats WHERE model_id = v_flight.model_id AND seat_no = p_seat_no;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Seat % does not exist on this aircraft', p_seat_no;
    END IF;

    IF EXISTS (SELECT 1 FROM tickets
               WHERE flight_id = p_flight_id AND seat_id = v_seat.seat_id AND status <> 'cancelled') THEN
        RAISE EXCEPTION 'Seat % on flight % is already taken', p_seat_no, v_flight.flight_number;
    END IF;

    v_ticket_no := '235' || lpad(nextval('ticket_no_seq')::text, 10, '0');

    INSERT INTO tickets (ticket_no, booking_id, passenger_id, flight_id, model_id, seat_id, fare)
    VALUES (v_ticket_no, v_booking_id, p_passenger_id, p_flight_id, v_flight.model_id, v_seat.seat_id,
            CASE v_seat.cabin_class WHEN 'business' THEN v_flight.business_fare ELSE v_flight.economy_fare END);

    RETURN v_ticket_no;
END;
$$;

-- Moves a ticket to another free seat on the same flight.
CREATE FUNCTION change_seat(p_ticket_no CHAR(13), p_new_seat_no VARCHAR) RETURNS VOID
LANGUAGE plpgsql AS $$
DECLARE
    v_ticket tickets%ROWTYPE;
    v_seat   seats%ROWTYPE;
BEGIN
    SELECT * INTO v_ticket FROM tickets WHERE ticket_no = p_ticket_no FOR UPDATE;
    IF NOT FOUND OR v_ticket.status NOT IN ('booked', 'checked_in') THEN
        RAISE EXCEPTION 'Ticket % cannot change seat', p_ticket_no;
    END IF;

    SELECT * INTO v_seat FROM seats WHERE model_id = v_ticket.model_id AND seat_no = p_new_seat_no;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Seat % does not exist on this aircraft', p_new_seat_no;
    END IF;

    -- The unique index uq_ticket_seat_per_flight stops this if the seat is taken.
    UPDATE tickets SET seat_id = v_seat.seat_id WHERE ticket_id = v_ticket.ticket_id;
END;
$$;

-- Cancels a ticket that has not been flown yet.
CREATE FUNCTION cancel_ticket(p_ticket_no CHAR(13)) RETURNS VOID
LANGUAGE plpgsql AS $$
BEGIN
    UPDATE tickets SET status = 'cancelled'
    WHERE ticket_no = p_ticket_no AND status IN ('booked', 'checked_in');
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Ticket % cannot be cancelled', p_ticket_no;
    END IF;
END;
$$;

-- Check-in opens 24 hours before departure.
CREATE FUNCTION check_in(p_ticket_no CHAR(13)) RETURNS VOID
LANGUAGE plpgsql AS $$
BEGIN
    UPDATE tickets t SET status = 'checked_in'
    FROM flights f
    WHERE t.flight_id = f.flight_id
      AND t.ticket_no = p_ticket_no
      AND t.status = 'booked'
      AND f.status IN ('scheduled', 'delayed', 'boarding')
      AND now() BETWEEN f.departure_time - INTERVAL '24 hours' AND f.departure_time - INTERVAL '1 hour';
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Check-in is not possible for ticket %', p_ticket_no;
    END IF;
END;
$$;

-- Closes a flight after landing: boarded tickets become flown, others no_show,
-- and Miles&Smiles members get miles equal to the route distance.
CREATE FUNCTION complete_flight(p_flight_id INTEGER) RETURNS INTEGER
LANGUAGE plpgsql AS $$
DECLARE
    v_distance INTEGER;
    v_flown    INTEGER;
BEGIN
    SELECT r.distance_km INTO v_distance
    FROM flights f JOIN routes r USING (route_id)
    WHERE f.flight_id = p_flight_id AND f.status = 'departed'
    FOR UPDATE OF f;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Flight % is not in the air', p_flight_id;
    END IF;

    UPDATE flights SET status = 'arrived' WHERE flight_id = p_flight_id;

    UPDATE tickets SET status = 'flown'
    WHERE flight_id = p_flight_id AND status = 'boarded';
    GET DIAGNOSTICS v_flown = ROW_COUNT;

    UPDATE tickets SET status = 'no_show'
    WHERE flight_id = p_flight_id AND status IN ('booked', 'checked_in');

    UPDATE loyalty_accounts la SET miles = la.miles + v_distance
    FROM tickets t
    WHERE t.passenger_id = la.passenger_id
      AND t.flight_id = p_flight_id
      AND t.status = 'flown';

    RETURN v_flown;
END;
$$;

------------------------------------------------------------
-- Report views
------------------------------------------------------------

-- Departures board with local times of each airport.
CREATE VIEW v_flight_board AS
SELECT f.flight_id,
       f.flight_number,
       o.iata_code AS origin,
       d.iata_code AS destination,
       (f.departure_time AT TIME ZONE o.timezone) AS departs_local,
       (f.arrival_time AT TIME ZONE d.timezone)   AS arrives_local,
       f.arrival_time - f.departure_time          AS duration,
       a.registration,
       m.manufacturer || ' ' || m.model_name      AS aircraft,
       f.status
FROM flights f
JOIN routes r          USING (route_id)
JOIN airports o        ON o.airport_id = r.origin_airport_id
JOIN airports d        ON d.airport_id = r.destination_airport_id
JOIN aircraft a        USING (aircraft_id)
JOIN aircraft_models m ON m.model_id = f.model_id;

-- Seats sold against seats available on every flight.
CREATE VIEW v_flight_load AS
SELECT f.flight_id,
       f.flight_number,
       f.departure_time,
       cap.capacity,
       COUNT(t.ticket_id)                                   AS seats_sold,
       cap.capacity - COUNT(t.ticket_id)                    AS seats_free,
       ROUND(100.0 * COUNT(t.ticket_id) / cap.capacity, 1)  AS load_factor_pct,
       COALESCE(SUM(t.fare), 0)                             AS revenue
FROM flights f
JOIN (SELECT model_id, COUNT(*) AS capacity FROM seats GROUP BY model_id) cap USING (model_id)
LEFT JOIN tickets t ON t.flight_id = f.flight_id AND t.status <> 'cancelled'
GROUP BY f.flight_id, f.flight_number, f.departure_time, cap.capacity;

-- What each booking costs, what was paid and what is still owed.
-- Scalar subqueries per booking, so a search by PNR only reads that booking's rows.
CREATE VIEW v_booking_balance AS
SELECT b.booking_id,
       b.pnr,
       b.status,
       x.total_fare,
       x.paid,
       x.total_fare - x.paid AS balance
FROM bookings b
CROSS JOIN LATERAL (
    SELECT COALESCE((SELECT SUM(t.fare) FROM tickets t
                     WHERE t.booking_id = b.booking_id AND t.status <> 'cancelled'), 0) AS total_fare,
           COALESCE((SELECT SUM(p.amount) FROM payments p
                     WHERE p.booking_id = b.booking_id), 0) AS paid
) x;
