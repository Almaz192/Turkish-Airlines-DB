-- Turkish Airline Management System
-- File 5: transactions and business rules in action.
-- Run each numbered block on its own (select it and press F5 in pgAdmin).
-- Some blocks are meant to fail: the error message is the point of the demo.
-- To start over, run files 01, 02 and 03 again.

SET search_path TO airline;

------------------------------------------------------------
-- T1. A normal booking: booking + 2 tickets + payment in one transaction.
------------------------------------------------------------
BEGIN;
INSERT INTO bookings (pnr, contact_email) VALUES ('DEMOA1', 'elif.kaya@example.com');
SELECT book_ticket('DEMOA1', 4, find_flight('TK346', CURRENT_DATE + 2), '12A') AS elif_ticket,
       book_ticket('DEMOA1', 6, find_flight('TK346', CURRENT_DATE + 2), '12B') AS aliya_ticket;
INSERT INTO payments (booking_id, amount, method)
SELECT booking_id, total_fare, 'card' FROM v_booking_balance WHERE pnr = 'DEMOA1';
COMMIT;

SELECT * FROM v_booking_balance WHERE pnr = 'DEMOA1';     -- balance 0

------------------------------------------------------------
-- T2. Double booking is blocked. Seat 2A on TK347 in 7 days belongs to booking TOKTO1.
------------------------------------------------------------

-- T2a. Through the booking function: friendly error "Seat 2A ... is already taken".
BEGIN;
INSERT INTO bookings (pnr, contact_email) VALUES ('DEMOB1', 'j.carter@example.com');
SELECT book_ticket('DEMOB1', 5, find_flight('TK347', CURRENT_DATE + 7), '2A');   -- ERROR
ROLLBACK;

-- T2b. Even a direct INSERT that skips the function is stopped by the
-- unique index uq_ticket_seat_per_flight.
BEGIN;
INSERT INTO bookings (pnr, contact_email) VALUES ('DEMOB2', 'j.carter@example.com');
INSERT INTO tickets (ticket_no, booking_id, passenger_id, flight_id, model_id, seat_id, fare)
SELECT '2359999999999', b.booking_id, 5, t.flight_id, t.model_id, t.seat_id, 100
FROM bookings b, tickets t
WHERE b.pnr = 'DEMOB2'
  AND t.ticket_no = (SELECT MIN(ticket_no) FROM tickets
                     WHERE booking_id = (SELECT booking_id FROM bookings WHERE pnr = 'TOKTO1'));  -- ERROR
ROLLBACK;

-- T2c. One passenger cannot hold two seats on the same flight (uq_ticket_passenger_per_flight).
BEGIN;
INSERT INTO bookings (pnr, contact_email) VALUES ('DEMOB3', 'aibek.t@example.com');
SELECT book_ticket('DEMOB3', 1, find_flight('TK347', CURRENT_DATE + 7), '12A');  -- ERROR, Aibek already has 2A
ROLLBACK;

-- Nothing from T2 was saved.
SELECT COUNT(*) AS demo_b_bookings FROM bookings WHERE pnr LIKE 'DEMOB%';      -- 0

------------------------------------------------------------
-- T3. Atomicity: a group booking is all or nothing.
-- Three friends book together, the third seat is taken, so the whole booking fails.
------------------------------------------------------------
BEGIN;
INSERT INTO bookings (pnr, contact_email) VALUES ('DEMOC1', 'kenji.sato@example.com');
SELECT book_ticket('DEMOC1', 7, find_flight('TK347', CURRENT_DATE + 7), '12A');
SELECT book_ticket('DEMOC1', 8, find_flight('TK347', CURRENT_DATE + 7), '12B');
SELECT book_ticket('DEMOC1', 5, find_flight('TK347', CURRENT_DATE + 7), '2C');   -- ERROR, taken
COMMIT;      -- the transaction failed, so COMMIT works as ROLLBACK

SELECT COUNT(*) AS demo_c_tickets
FROM tickets JOIN bookings USING (booking_id)
WHERE pnr = 'DEMOC1';                                                            -- 0, no half booking

------------------------------------------------------------
-- T4. SAVEPOINT: keep the good part, retry only the failed seat.
------------------------------------------------------------
BEGIN;
INSERT INTO bookings (pnr, contact_email) VALUES ('DEMOD1', 'kenji.sato@example.com');
SELECT book_ticket('DEMOD1', 7, find_flight('TK347', CURRENT_DATE + 7), '12A');
SELECT book_ticket('DEMOD1', 8, find_flight('TK347', CURRENT_DATE + 7), '12B');
SAVEPOINT before_third;
SELECT book_ticket('DEMOD1', 5, find_flight('TK347', CURRENT_DATE + 7), '2C');   -- ERROR, taken
ROLLBACK TO SAVEPOINT before_third;
SELECT book_ticket('DEMOD1', 5, find_flight('TK347', CURRENT_DATE + 7), '12C'); -- free seat
COMMIT;

SELECT t.ticket_no, p.first_name, s.seat_no
FROM tickets t
JOIN bookings b   USING (booking_id)
JOIN passengers p USING (passenger_id)
JOIN seats s      USING (seat_id)
WHERE b.pnr = 'DEMOD1';                                                           -- 3 tickets

------------------------------------------------------------
-- T5. Seat change and check-in. Both are written to ticket_history.
------------------------------------------------------------

-- Mehmet moves from 30D to 31D on TK1.
SELECT change_seat(t.ticket_no, '31D')
FROM tickets t
JOIN bookings b USING (booking_id)
WHERE b.pnr = 'YLMZ01' AND t.flight_id = find_flight('TK1', CURRENT_DATE + 5);

-- Moving to a seat that is already sold fails (unique index again).
SELECT change_seat(t.ticket_no, s.seat_no)                                        -- ERROR
FROM tickets t
JOIN bookings b USING (booking_id)
JOIN tickets other ON other.flight_id = t.flight_id AND other.ticket_id <> t.ticket_id
                  AND other.status <> 'cancelled'
JOIN seats s ON s.seat_id = other.seat_id
WHERE b.pnr = 'YLMZ01' AND t.flight_id = find_flight('TK1', CURRENT_DATE + 5)
LIMIT 1;

-- Online check-in for one passenger whose flight leaves in the next 1-24 hours.
SELECT t.ticket_no, check_in(t.ticket_no)
FROM tickets t
JOIN flights f USING (flight_id)
WHERE t.status = 'booked'
  AND f.departure_time BETWEEN now() + INTERVAL '2 hours' AND now() + INTERVAL '23 hours'
LIMIT 1;

-- History of Mehmet's ticket: booked in 30D, then moved to 31D.
SELECT h.changed_at, h.old_status, h.new_status, os.seat_no AS old_seat, ns.seat_no AS new_seat
FROM ticket_history h
JOIN tickets t    USING (ticket_id)
JOIN bookings b   USING (booking_id)
LEFT JOIN seats os ON os.seat_id = h.old_seat_id
LEFT JOIN seats ns ON ns.seat_id = h.new_seat_id
WHERE b.pnr = 'YLMZ01' AND t.flight_id = find_flight('TK1', CURRENT_DATE + 5)
ORDER BY h.history_id;

------------------------------------------------------------
-- T6. Flight cancellation: flight, tickets, refunds and bookings change together.
-- TK2411 Antalya - Istanbul in 4 days is cancelled.
------------------------------------------------------------
BEGIN;

UPDATE flights SET status = 'cancelled'
WHERE flight_id = find_flight('TK2411', CURRENT_DATE + 4);

-- Refund what was paid for the cancelled tickets (never more than was paid).
INSERT INTO payments (booking_id, amount, method)
SELECT t.booking_id, -LEAST(SUM(t.fare), bb.paid), 'card'
FROM tickets t
JOIN v_booking_balance bb USING (booking_id)
WHERE t.flight_id = find_flight('TK2411', CURRENT_DATE + 4)
  AND t.status IN ('booked', 'checked_in')
GROUP BY t.booking_id, bb.paid
HAVING bb.paid > 0;

UPDATE tickets SET status = 'cancelled'
WHERE flight_id = find_flight('TK2411', CURRENT_DATE + 4)
  AND status IN ('booked', 'checked_in');

-- A booking with no active tickets left is cancelled too.
UPDATE bookings b SET status = 'cancelled'
WHERE b.status = 'active'
  AND EXISTS (SELECT 1 FROM tickets t WHERE t.booking_id = b.booking_id)
  AND NOT EXISTS (SELECT 1 FROM tickets t WHERE t.booking_id = b.booking_id AND t.status <> 'cancelled');

COMMIT;

SELECT f.flight_number, f.status, h.old_status, h.new_status, h.changed_at
FROM flights f
JOIN flight_status_history h USING (flight_id)
WHERE f.flight_id = find_flight('TK2411', CURRENT_DATE + 4)
ORDER BY h.history_id;

SELECT COUNT(*) AS cancelled_tickets, SUM(fare) AS refunded_fares
FROM tickets
WHERE flight_id = find_flight('TK2411', CURRENT_DATE + 4) AND status = 'cancelled';

-- No new tickets can be sold on a cancelled flight (trigger trg_ticket_flight_open).
BEGIN;
INSERT INTO bookings (pnr, contact_email) VALUES ('DEMOE1', 'emily.b@example.com');
SELECT book_ticket('DEMOE1', 8, find_flight('TK2411', CURRENT_DATE + 4), '12A');   -- ERROR, flight is cancelled
ROLLBACK;

------------------------------------------------------------
-- T7. Aircraft swap. One plane cannot fly two flights at the same time.
-- TK346 Istanbul - Bishkek in 6 days normally flies on TC-LSA.
------------------------------------------------------------

-- TC-LSE flies TK350 to Almaty that same evening, so the times overlap.
UPDATE flights SET aircraft_id = (SELECT aircraft_id FROM aircraft WHERE registration = 'TC-LSE')
WHERE flight_id = find_flight('TK346', CURRENT_DATE + 6);                         -- ERROR, no_aircraft_overlap

-- TC-JHA is a 737 with another seat map, the composite foreign key refuses it.
UPDATE flights SET aircraft_id = (SELECT aircraft_id FROM aircraft WHERE registration = 'TC-JHA')
WHERE flight_id = find_flight('TK346', CURRENT_DATE + 6);                         -- ERROR, foreign key

-- The spare A321neo TC-LSG is free and has the same seat map, so the swap works.
UPDATE flights SET aircraft_id = (SELECT aircraft_id FROM aircraft WHERE registration = 'TC-LSG')
WHERE flight_id = find_flight('TK346', CURRENT_DATE + 6);

SELECT flight_number, departs_local, registration, aircraft
FROM v_flight_board WHERE flight_id = find_flight('TK346', CURRENT_DATE + 6);

------------------------------------------------------------
-- T8. Crew cannot be on two flights at once (trigger trg_crew_overlap).
------------------------------------------------------------

-- The captain of TK346 tries to also work TK350 the same evening.
INSERT INTO flight_crew (flight_id, crew_id)
SELECT find_flight('TK350', CURRENT_DATE + 6), fc.crew_id
FROM flight_crew fc
JOIN crew_members c USING (crew_id)
WHERE fc.flight_id = find_flight('TK346', CURRENT_DATE + 6) AND c.role = 'captain';   -- ERROR

------------------------------------------------------------
-- T9. Closing a flight after landing (function complete_flight).
-- Boarded passengers become "flown", the rest "no_show", members get miles.
------------------------------------------------------------
BEGIN;
-- Pretend the flight that left most recently has landed.
SELECT flight_id, flight_number, complete_flight(flight_id) AS passengers_flown
FROM flights
WHERE status = 'departed'
ORDER BY departure_time
LIMIT 1;
COMMIT;
