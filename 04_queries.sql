-- Turkish Airline Management System
-- File 4: queries, from basic to advanced.
-- Run them one by one in pgAdmin (select a query and press F5).

SET search_path TO airline;

------------------------------------------------------------
-- Basic queries: SELECT, WHERE, ORDER BY, LIKE, BETWEEN, LIMIT
------------------------------------------------------------

-- Q1. All airports, sorted by country and city.
SELECT iata_code, name, city, country
FROM airports
ORDER BY country, city;

-- Q2. Business class seats on the A321neo.
SELECT seat_no
FROM seats
WHERE model_id = (SELECT model_id FROM aircraft_models WHERE model_name = 'A321neo')
  AND cabin_class = 'business'
ORDER BY seat_id;

-- Q3. Passengers whose last name starts with "Toktog" (case does not matter).
SELECT passenger_id, first_name, last_name, nationality, email
FROM passengers
WHERE last_name ILIKE 'toktog%';

-- Q4. Departures board for tomorrow, local time.
SELECT flight_number, origin, destination, departs_local, arrives_local, aircraft, status
FROM v_flight_board
WHERE departs_local::date = CURRENT_DATE + 1
ORDER BY departs_local;

-- Q5. The 10 cheapest economy fares out of Istanbul in the next 30 days.
SELECT b.flight_number, b.origin, b.destination, b.departs_local::date AS day, f.economy_fare
FROM v_flight_board b
JOIN flights f USING (flight_id)
WHERE b.origin = 'IST'
  AND f.departure_time BETWEEN now() AND now() + INTERVAL '30 days'
ORDER BY f.economy_fare, departs_local
LIMIT 10;

-- Q6. Aircraft that are out of service.
SELECT registration, name
FROM aircraft
WHERE NOT in_service;

------------------------------------------------------------
-- Aggregates: COUNT, SUM, AVG, MIN, MAX, GROUP BY, HAVING
------------------------------------------------------------

-- Q7. How many seats each aircraft model has, by cabin.
SELECT m.manufacturer || ' ' || m.model_name AS model,
       COUNT(*) FILTER (WHERE s.cabin_class = 'business') AS business_seats,
       COUNT(*) FILTER (WHERE s.cabin_class = 'economy')  AS economy_seats,
       COUNT(*) AS total_seats
FROM aircraft_models m
JOIN seats s USING (model_id)
GROUP BY m.model_id
ORDER BY total_seats DESC;

-- Q8. Tickets by status.
SELECT status, COUNT(*) AS tickets
FROM tickets
GROUP BY status
ORDER BY tickets DESC;

-- Q9. Revenue and average fare per route for flights already flown.
SELECT o.iata_code || '-' || d.iata_code AS route,
       COUNT(t.ticket_id)               AS passengers,
       SUM(t.fare)                      AS revenue,
       ROUND(AVG(t.fare), 2)            AS avg_fare
FROM tickets t
JOIN flights f  USING (flight_id)
JOIN routes r   USING (route_id)
JOIN airports o ON o.airport_id = r.origin_airport_id
JOIN airports d ON d.airport_id = r.destination_airport_id
WHERE f.status = 'arrived' AND t.status = 'flown'
GROUP BY o.iata_code, d.iata_code
ORDER BY revenue DESC;

-- Q10. Routes where the average load factor is under 55 % (candidates for a smaller plane).
SELECT f.route_id, f.flight_number,
       ROUND(AVG(l.load_factor_pct), 1) AS avg_load_pct,
       COUNT(*) AS flights
FROM v_flight_load l
JOIN flights f USING (flight_id)
GROUP BY f.route_id, f.flight_number
HAVING AVG(l.load_factor_pct) < 55
ORDER BY avg_load_pct;

-- Q11. Bags per flight and their total weight, only flights with over 3 tonnes of bags.
SELECT f.flight_number, f.departure_time::date AS day,
       COUNT(b.baggage_id) AS bags,
       SUM(b.weight_kg)    AS total_kg,
       MAX(b.weight_kg)    AS heaviest_kg
FROM baggage b
JOIN tickets t USING (ticket_id)
JOIN flights f USING (flight_id)
GROUP BY f.flight_id
HAVING SUM(b.weight_kg) > 3000
ORDER BY total_kg DESC;

------------------------------------------------------------
-- Joins: INNER, LEFT, self join on airports, many-to-many
------------------------------------------------------------

-- Q12. Full itinerary of booking TOKTO1 (INNER JOIN over 6 tables).
SELECT b.pnr, t.ticket_no, p.first_name || ' ' || p.last_name AS passenger,
       v.flight_number, v.origin, v.destination, v.departs_local, s.seat_no, s.cabin_class, t.fare, t.status
FROM bookings b
JOIN tickets t     USING (booking_id)
JOIN passengers p  USING (passenger_id)
JOIN seats s       USING (seat_id)
JOIN v_flight_board v USING (flight_id)
WHERE b.pnr = 'TOKTO1';

-- Q13. Every passenger with their Miles&Smiles tier. LEFT JOIN keeps non-members.
SELECT p.passenger_id, p.first_name, p.last_name,
       COALESCE(la.tier, 'not a member') AS tier,
       COALESCE(la.miles, 0) AS miles
FROM passengers p
LEFT JOIN loyalty_accounts la USING (passenger_id)
WHERE p.passenger_id <= 8
ORDER BY p.passenger_id;

-- Q14. Routes with both airport names (the airports table is joined twice).
SELECT r.route_id,
       o.city || ' (' || o.iata_code || ')' AS from_city,
       d.city || ' (' || d.iata_code || ')' AS to_city,
       r.distance_km
FROM routes r
JOIN airports o ON o.airport_id = r.origin_airport_id
JOIN airports d ON d.airport_id = r.destination_airport_id
ORDER BY r.distance_km DESC;

-- Q15. Crew on tomorrow's Istanbul - Bishkek flight (many-to-many through flight_crew).
SELECT f.flight_number, c.role, c.first_name || ' ' || c.last_name AS crew_member
FROM flights f
JOIN flight_crew fc  USING (flight_id)
JOIN crew_members c  USING (crew_id)
WHERE f.flight_number = 'TK346' AND f.departure_time::date = CURRENT_DATE + 1
ORDER BY CASE c.role WHEN 'captain' THEN 1 WHEN 'first_officer' THEN 2 WHEN 'purser' THEN 3 ELSE 4 END;

-- Q16. Free seats on a flight: LEFT JOIN seats to active tickets, keep the ones with no ticket.
SELECT s.seat_no, s.cabin_class
FROM flights f
JOIN seats s ON s.model_id = f.model_id
LEFT JOIN tickets t ON t.flight_id = f.flight_id AND t.seat_id = s.seat_id AND t.status <> 'cancelled'
WHERE f.flight_number = 'TK347' AND f.departure_time::date = CURRENT_DATE + 7
  AND t.ticket_id IS NULL
ORDER BY s.seat_id;

------------------------------------------------------------
-- Subqueries, CTEs and window functions
------------------------------------------------------------

-- Q17. Flights more expensive than the average economy fare (scalar subquery).
SELECT DISTINCT flight_number, economy_fare
FROM flights
WHERE economy_fare > (SELECT AVG(economy_fare) FROM flights)
ORDER BY economy_fare DESC;

-- Q18. Passengers who flew to Bishkek or Osh (IN with a subquery).
SELECT passenger_id, first_name, last_name
FROM passengers
WHERE passenger_id IN (
    SELECT t.passenger_id
    FROM tickets t
    JOIN flights f  USING (flight_id)
    JOIN routes r   USING (route_id)
    JOIN airports a ON a.airport_id = r.destination_airport_id
    WHERE a.country = 'Kyrgyzstan' AND t.status = 'flown'
)
ORDER BY last_name, first_name
LIMIT 20;

-- Q19. Members who never flew with us yet (NOT EXISTS).
SELECT la.member_no, p.first_name, p.last_name, la.tier
FROM loyalty_accounts la
JOIN passengers p USING (passenger_id)
WHERE NOT EXISTS (
    SELECT 1 FROM tickets t
    WHERE t.passenger_id = la.passenger_id AND t.status = 'flown'
)
ORDER BY la.member_no
LIMIT 20;

-- Q20. Last completed flight of every aircraft (correlated subquery).
SELECT a.registration, f.flight_number, f.departure_time, f.arrival_time
FROM aircraft a
JOIN flights f USING (aircraft_id)
WHERE f.departure_time = (
    SELECT MAX(f2.departure_time)
    FROM flights f2
    WHERE f2.aircraft_id = a.aircraft_id AND f2.status = 'arrived'
)
ORDER BY a.registration, f.departure_time;

-- Q21. Bookings that still owe money for flights in the next 7 days (CTE).
WITH upcoming AS (
    SELECT DISTINCT t.booking_id, MIN(f.departure_time) AS first_departure
    FROM tickets t
    JOIN flights f USING (flight_id)
    WHERE t.status IN ('booked', 'checked_in')
      AND f.departure_time BETWEEN now() AND now() + INTERVAL '7 days'
    GROUP BY t.booking_id
)
SELECT bb.pnr, bb.total_fare, bb.paid, bb.balance, u.first_departure
FROM v_booking_balance bb
JOIN upcoming u USING (booking_id)
WHERE bb.balance > 0
ORDER BY u.first_departure;

-- Q22. Top 3 passengers by money spent in each nationality (window function RANK).
WITH spend AS (
    SELECT p.nationality, p.passenger_id, p.first_name || ' ' || p.last_name AS passenger,
           SUM(t.fare) AS spent
    FROM tickets t
    JOIN passengers p USING (passenger_id)
    WHERE t.status <> 'cancelled'
    GROUP BY p.passenger_id
)
SELECT nationality, passenger, spent, place
FROM (
    SELECT *, RANK() OVER (PARTITION BY nationality ORDER BY spent DESC) AS place
    FROM spend
) ranked
WHERE place <= 3
ORDER BY nationality, place;

-- Q23. Daily revenue of Istanbul - Bishkek with a running total (window SUM).
SELECT f.departure_time::date AS day,
       SUM(t.fare) AS revenue,
       SUM(SUM(t.fare)) OVER (ORDER BY f.departure_time::date) AS running_total
FROM flights f
JOIN tickets t USING (flight_id)
WHERE f.flight_number = 'TK346' AND t.status <> 'cancelled'
GROUP BY f.departure_time::date
ORDER BY day;

-- Q24. Ticket history of one ticket: every status and seat change, oldest first.
SELECT h.changed_at, h.changed_by, h.old_status, h.new_status,
       os.seat_no AS old_seat, ns.seat_no AS new_seat
FROM ticket_history h
LEFT JOIN seats os ON os.seat_id = h.old_seat_id
LEFT JOIN seats ns ON ns.seat_id = h.new_seat_id
WHERE h.ticket_id = (SELECT MIN(ticket_id) FROM tickets WHERE status = 'flown')
ORDER BY h.history_id;
