-- Turkish Airline Management System
-- verify.sql: quick health check. Run it after setup and after a restore.
-- Every "problems" column should be 0.

SET search_path TO airline;

-- Row counts.
SELECT 'airports' AS table_name, COUNT(*) AS row_count FROM airports
UNION ALL SELECT 'aircraft_models', COUNT(*) FROM aircraft_models
UNION ALL SELECT 'seats',           COUNT(*) FROM seats
UNION ALL SELECT 'aircraft',        COUNT(*) FROM aircraft
UNION ALL SELECT 'routes',          COUNT(*) FROM routes
UNION ALL SELECT 'flights',         COUNT(*) FROM flights
UNION ALL SELECT 'passengers',      COUNT(*) FROM passengers
UNION ALL SELECT 'loyalty_accounts',COUNT(*) FROM loyalty_accounts
UNION ALL SELECT 'bookings',        COUNT(*) FROM bookings
UNION ALL SELECT 'tickets',         COUNT(*) FROM tickets
UNION ALL SELECT 'payments',        COUNT(*) FROM payments
UNION ALL SELECT 'baggage',         COUNT(*) FROM baggage
UNION ALL SELECT 'crew_members',    COUNT(*) FROM crew_members
UNION ALL SELECT 'flight_crew',     COUNT(*) FROM flight_crew
UNION ALL SELECT 'ticket_history',  COUNT(*) FROM ticket_history
UNION ALL SELECT 'flight_status_history', COUNT(*) FROM flight_status_history;

-- Business rules. Each line counts rows that break a rule.
SELECT 'seat sold twice on a flight' AS rule, COUNT(*) AS problems
FROM (SELECT flight_id, seat_id FROM tickets WHERE status <> 'cancelled'
      GROUP BY flight_id, seat_id HAVING COUNT(*) > 1) x
UNION ALL
SELECT 'passenger twice on a flight', COUNT(*)
FROM (SELECT flight_id, passenger_id FROM tickets WHERE status <> 'cancelled'
      GROUP BY flight_id, passenger_id HAVING COUNT(*) > 1) x
UNION ALL
SELECT 'more tickets than seats', COUNT(*)
FROM v_flight_load WHERE seats_sold > capacity
UNION ALL
SELECT 'seat not on the flight''s aircraft', COUNT(*)
FROM tickets t JOIN flights f USING (flight_id) JOIN seats s USING (seat_id)
WHERE s.model_id <> f.model_id
UNION ALL
SELECT 'aircraft on two flights at once', COUNT(*)
FROM flights a JOIN flights b
  ON a.aircraft_id = b.aircraft_id AND a.flight_id < b.flight_id
 AND a.status <> 'cancelled' AND b.status <> 'cancelled'
 AND tstzrange(a.departure_time, a.arrival_time) && tstzrange(b.departure_time, b.arrival_time)
UNION ALL
SELECT 'ticket without history', COUNT(*)
FROM tickets t WHERE NOT EXISTS (SELECT 1 FROM ticket_history h WHERE h.ticket_id = t.ticket_id)
UNION ALL
SELECT 'refund bigger than payment', COUNT(*)
FROM v_booking_balance WHERE paid < 0;
