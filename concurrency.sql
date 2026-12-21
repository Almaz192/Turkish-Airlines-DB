-- Turkish Airline Management System
-- concurrency.sql: two agents try to sell the same seat at the same moment.
-- Open two Query Tool windows in pgAdmin (window A and window B) on the same database.
-- Run the steps in the order of the numbers.

-- Step 1, window A: start a sale and do not commit yet.
SET search_path TO airline;
BEGIN;
INSERT INTO bookings (pnr, contact_email) VALUES ('RACEA1', 'aliya.n@example.com');
SELECT book_ticket('RACEA1', 6, find_flight('TK347', CURRENT_DATE + 9), '12A');

-- Step 2, window B: try to sell the same seat to someone else.
-- The query waits, because window A holds the lock on this flight (SELECT ... FOR UPDATE).
SET search_path TO airline;
BEGIN;
INSERT INTO bookings (pnr, contact_email) VALUES ('RACEB1', 'emily.b@example.com');
SELECT book_ticket('RACEB1', 8, find_flight('TK347', CURRENT_DATE + 9), '12A');

-- Step 3, window A: commit.
COMMIT;

-- Step 4, window B: the waiting query wakes up and fails with
-- "Seat 12A on flight TK347 is already taken". End the transaction:
ROLLBACK;

-- Step 5, either window: only one ticket exists for that seat.
SELECT b.pnr, t.ticket_no, s.seat_no
FROM tickets t
JOIN bookings b USING (booking_id)
JOIN seats s    USING (seat_id)
WHERE t.flight_id = find_flight('TK347', CURRENT_DATE + 9) AND s.seat_no = '12A';
