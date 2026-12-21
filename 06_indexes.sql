-- Turkish Airline Management System
-- File 6: indexes. Each query is run with EXPLAIN ANALYZE before and after its index.
-- Look at the plan: "Seq Scan" reads the whole table, "Index Scan" or "Bitmap Index Scan"
-- jumps straight to the rows. Compare "Execution Time" at the bottom of each plan.

SET search_path TO airline;

-- Start clean, so the file can be run again.
DROP INDEX IF EXISTS idx_tickets_passenger;
DROP INDEX IF EXISTS idx_tickets_flight;
DROP INDEX IF EXISTS idx_baggage_ticket;
DROP INDEX IF EXISTS idx_ticket_history_ticket;
DROP INDEX IF EXISTS idx_passengers_last_name;
DROP INDEX IF EXISTS idx_flights_departure;

------------------------------------------------------------
-- I1. All trips of one passenger (customer profile page).
------------------------------------------------------------
EXPLAIN ANALYZE
SELECT ticket_no, flight_id, status FROM tickets WHERE passenger_id = 1500;

CREATE INDEX idx_tickets_passenger ON tickets (passenger_id);
ANALYZE tickets;

EXPLAIN ANALYZE
SELECT ticket_no, flight_id, status FROM tickets WHERE passenger_id = 1500;

------------------------------------------------------------
-- I2. Passenger manifest of one flight, all statuses (gate agent screen).
-- The unique indexes from the schema only cover active tickets, so this needs its own index.
------------------------------------------------------------
EXPLAIN ANALYZE
SELECT t.ticket_no, t.status, t.seat_id FROM tickets t WHERE t.flight_id = 300;

CREATE INDEX idx_tickets_flight ON tickets (flight_id, status);
ANALYZE tickets;

EXPLAIN ANALYZE
SELECT t.ticket_no, t.status, t.seat_id FROM tickets t WHERE t.flight_id = 300;

------------------------------------------------------------
-- I3. Bags of one ticket (baggage desk). Foreign keys do not get indexes
-- automatically in PostgreSQL, so baggage.ticket_id needs one.
-- (tickets.booking_id and payments.booking_id are already indexed in 01_schema.sql.)
------------------------------------------------------------
EXPLAIN ANALYZE
SELECT tag_no, weight_kg FROM baggage WHERE ticket_id = 4242;

CREATE INDEX idx_baggage_ticket ON baggage (ticket_id);
ANALYZE baggage;

EXPLAIN ANALYZE
SELECT tag_no, weight_kg FROM baggage WHERE ticket_id = 4242;

------------------------------------------------------------
-- I4. History of one ticket (the history table grows fastest).
------------------------------------------------------------
EXPLAIN ANALYZE
SELECT * FROM ticket_history WHERE ticket_id = 4242 ORDER BY changed_at;

CREATE INDEX idx_ticket_history_ticket ON ticket_history (ticket_id, changed_at);
ANALYZE ticket_history;

EXPLAIN ANALYZE
SELECT * FROM ticket_history WHERE ticket_id = 4242 ORDER BY changed_at;

------------------------------------------------------------
-- I5. Search passengers by last name, any letter case (expression index).
------------------------------------------------------------
EXPLAIN ANALYZE
SELECT passenger_id, first_name, last_name FROM passengers WHERE lower(last_name) = 'toktogulov';

CREATE INDEX idx_passengers_last_name ON passengers (lower(last_name));
ANALYZE passengers;

EXPLAIN ANALYZE
SELECT passenger_id, first_name, last_name FROM passengers WHERE lower(last_name) = 'toktogulov';

------------------------------------------------------------
-- I6. Flights in a time window (departures board). The flights table is small,
-- so PostgreSQL may still choose a Seq Scan here: an index only pays off on big tables.
------------------------------------------------------------
CREATE INDEX idx_flights_departure ON flights (departure_time);
ANALYZE flights;

EXPLAIN ANALYZE
SELECT flight_number, departure_time FROM flights
WHERE departure_time BETWEEN now() AND now() + INTERVAL '6 hours';

------------------------------------------------------------
-- All indexes in the schema, with their size.
------------------------------------------------------------
SELECT tablename, indexname, pg_size_pretty(pg_relation_size((schemaname || '.' || indexname)::regclass)) AS size
FROM pg_indexes
WHERE schemaname = 'airline'
ORDER BY tablename, indexname;
