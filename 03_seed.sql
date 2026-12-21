-- Turkish Airline Management System
-- File 3: seed data.
-- Run after 02_functions_and_views.sql. It takes a few seconds.
-- Flight dates are counted from CURRENT_DATE, so the data always has
-- flights that already flew (last 10 days) and flights that are still open (next 30 days).

SET search_path TO airline;

------------------------------------------------------------
-- Reference data
------------------------------------------------------------

INSERT INTO airports (iata_code, name, city, country, timezone) VALUES
    ('IST', 'Istanbul Airport',                    'Istanbul', 'Turkey',         'Europe/Istanbul'),
    ('ESB', 'Ankara Esenboga Airport',             'Ankara',   'Turkey',         'Europe/Istanbul'),
    ('AYT', 'Antalya Airport',                     'Antalya',  'Turkey',         'Europe/Istanbul'),
    ('FRU', 'Manas International Airport',         'Bishkek',  'Kyrgyzstan',     'Asia/Bishkek'),
    ('OSS', 'Osh International Airport',           'Osh',      'Kyrgyzstan',     'Asia/Bishkek'),
    ('ALA', 'Almaty International Airport',        'Almaty',   'Kazakhstan',     'Asia/Almaty'),
    ('LHR', 'London Heathrow Airport',             'London',   'United Kingdom', 'Europe/London'),
    ('JFK', 'John F. Kennedy International Airport','New York', 'United States',  'America/New_York'),
    ('DXB', 'Dubai International Airport',         'Dubai',    'UAE',            'Asia/Dubai'),
    ('NRT', 'Narita International Airport',        'Tokyo',    'Japan',          'Asia/Tokyo');

INSERT INTO aircraft_models (manufacturer, model_name, range_km) VALUES
    ('Airbus', 'A321neo',     7400),
    ('Boeing', '737-800',     5400),
    ('Boeing', '777-300ER',  13600),
    ('Airbus', 'A350-900',   15000);

-- Seat maps. Business rows first, then economy rows.
-- A321neo: business rows 1-5 (A C D F), economy rows 6-32 (A-F)
INSERT INTO seats (model_id, seat_no, cabin_class)
SELECT 1, r || l, CASE WHEN r <= 5 THEN 'business' ELSE 'economy' END
FROM generate_series(1, 32) r
CROSS JOIN unnest(ARRAY['A', 'B', 'C', 'D', 'E', 'F']) l
WHERE r > 5 OR l IN ('A', 'C', 'D', 'F');

-- 737-800: business rows 1-4 (A C D F), economy rows 5-27 (A-F)
INSERT INTO seats (model_id, seat_no, cabin_class)
SELECT 2, r || l, CASE WHEN r <= 4 THEN 'business' ELSE 'economy' END
FROM generate_series(1, 27) r
CROSS JOIN unnest(ARRAY['A', 'B', 'C', 'D', 'E', 'F']) l
WHERE r > 4 OR l IN ('A', 'C', 'D', 'F');

-- 777-300ER: business rows 1-7 (A D G K), economy rows 8-41 (A-K without I, 3-4-3)
INSERT INTO seats (model_id, seat_no, cabin_class)
SELECT 3, r || l, CASE WHEN r <= 7 THEN 'business' ELSE 'economy' END
FROM generate_series(1, 41) r
CROSS JOIN unnest(ARRAY['A', 'B', 'C', 'D', 'E', 'F', 'G', 'H', 'J', 'K']) l
WHERE r > 7 OR l IN ('A', 'D', 'G', 'K');

-- A350-900: business rows 1-8 (A D G K), economy rows 9-40 (3-3-3)
INSERT INTO seats (model_id, seat_no, cabin_class)
SELECT 4, r || l, CASE WHEN r <= 8 THEN 'business' ELSE 'economy' END
FROM generate_series(1, 40) r
CROSS JOIN unnest(ARRAY['A', 'B', 'C', 'D', 'E', 'G', 'H', 'J', 'K']) l
WHERE r > 8 OR l IN ('A', 'D', 'G', 'K');

INSERT INTO aircraft (registration, model_id, name) VALUES
    ('TC-LSA', 1, 'Kayseri'),
    ('TC-LSB', 1, 'Konya'),
    ('TC-LSC', 1, 'Bursa'),
    ('TC-LSD', 1, 'Trabzon'),
    ('TC-LSE', 1, 'Izmir'),
    ('TC-LSF', 1, 'Mardin'),
    ('TC-JHA', 2, 'Van'),
    ('TC-JHB', 2, 'Sivas'),
    ('TC-JHC', 2, 'Edirne'),
    ('TC-JHD', 2, 'Rize'),
    ('TC-JJA', 3, 'Dolmabahce'),
    ('TC-JJB', 3, 'Topkapi'),
    ('TC-LGA', 4, 'Kapadokya'),
    ('TC-LGB', 4, 'Efes'),
    ('TC-LSG', 1, 'Mugla'),        -- spare aircraft, used in the transactions demo
    ('TC-JHE', 2, 'Hatay');        -- in maintenance
UPDATE aircraft SET in_service = FALSE WHERE registration = 'TC-JHE';

-- Routes from and back to the Istanbul hub.
INSERT INTO routes (origin_airport_id, destination_airport_id, distance_km)
SELECT o.airport_id, d.airport_id, v.km
FROM (VALUES ('IST', 'FRU', 3630), ('FRU', 'IST', 3630),
             ('IST', 'OSS', 3330), ('OSS', 'IST', 3330),
             ('IST', 'ALA', 3800), ('ALA', 'IST', 3800),
             ('IST', 'ESB',  365), ('ESB', 'IST',  365),
             ('IST', 'AYT',  480), ('AYT', 'IST',  480),
             ('IST', 'LHR', 2510), ('LHR', 'IST', 2510),
             ('IST', 'JFK', 8050), ('JFK', 'IST', 8050),
             ('IST', 'NRT', 8960), ('NRT', 'IST', 8960),
             ('IST', 'DXB', 3000), ('DXB', 'IST', 3000)) AS v (o, d, km)
JOIN airports o ON o.iata_code = v.o
JOIN airports d ON d.iata_code = v.d;

------------------------------------------------------------
-- Flight schedule: one flight per route per day, from 10 days ago to 30 days ahead.
------------------------------------------------------------

CREATE TEMP TABLE schedule (o CHAR(3), d CHAR(3), flight_number VARCHAR(6), registration VARCHAR(10), dep_utc TIME);
INSERT INTO schedule VALUES
    ('IST', 'FRU', 'TK346', 'TC-LSA', '19:05'), ('FRU', 'IST', 'TK347', 'TC-LSB', '04:20'),
    ('IST', 'OSS', 'TK348', 'TC-LSC', '18:40'), ('OSS', 'IST', 'TK349', 'TC-LSD', '03:50'),
    ('IST', 'ALA', 'TK350', 'TC-LSE', '20:10'), ('ALA', 'IST', 'TK351', 'TC-LSF', '04:55'),
    ('IST', 'ESB', 'TK2120', 'TC-JHA', '06:30'), ('ESB', 'IST', 'TK2121', 'TC-JHB', '09:15'),
    ('IST', 'AYT', 'TK2410', 'TC-JHC', '07:10'), ('AYT', 'IST', 'TK2411', 'TC-JHD', '10:20'),
    ('IST', 'LHR', 'TK1979', 'TC-JHA', '10:00'), ('LHR', 'IST', 'TK1980', 'TC-JHB', '13:30'),
    ('IST', 'JFK', 'TK1',    'TC-JJA', '11:45'), ('JFK', 'IST', 'TK2',    'TC-JJB', '22:30'),
    ('IST', 'NRT', 'TK198',  'TC-LGA', '14:20'), ('NRT', 'IST', 'TK199',  'TC-LGB', '12:05'),
    ('IST', 'DXB', 'TK760',  'TC-JHC', '14:50'), ('DXB', 'IST', 'TK761',  'TC-JHD', '20:30');

INSERT INTO flights (flight_number, route_id, aircraft_id, model_id, departure_time, arrival_time,
                     economy_fare, business_fare)
SELECT s.flight_number,
       r.route_id,
       a.aircraft_id,
       a.model_id,
       ((CURRENT_DATE + n) + s.dep_utc) AT TIME ZONE 'UTC',
       ((CURRENT_DATE + n) + s.dep_utc) AT TIME ZONE 'UTC'
           + make_interval(mins => (r.distance_km * 60 / 800 + 35)),          -- about 800 km/h plus taxi
       ROUND(40 + r.distance_km * 0.085, 0),
       ROUND((40 + r.distance_km * 0.085) * 3, 0)
FROM schedule s
JOIN airports o ON o.iata_code = s.o
JOIN airports d ON d.iata_code = s.d
JOIN routes r   ON r.origin_airport_id = o.airport_id AND r.destination_airport_id = d.airport_id
JOIN aircraft a ON a.registration = s.registration
CROSS JOIN generate_series(-10, 30) AS n
ORDER BY n, s.dep_utc;

------------------------------------------------------------
-- Passengers and Miles&Smiles accounts
------------------------------------------------------------

-- A few named passengers used in the demo files.
INSERT INTO passengers (first_name, last_name, passport_no, nationality, date_of_birth, email, phone) VALUES
    ('Aibek',   'Toktogulov', 'AC1234567', 'KG', '1998-03-14', 'aibek.t@example.com',   '+996700111222'),
    ('Aizada',  'Toktogulova','AC1234568', 'KG', '2000-07-02', 'aizada.t@example.com',  '+996700111223'),
    ('Mehmet',  'Yilmaz',     'U12345678', 'TR', '1985-11-21', 'mehmet.y@example.com',  '+905321112233'),
    ('Elif',    'Kaya',       'U22345678', 'TR', '1992-05-09', 'elif.kaya@example.com', '+905331112244'),
    ('John',    'Carter',     '561234890', 'US', '1979-01-30', 'j.carter@example.com',  '+12125550100'),
    ('Aliya',   'Nurlanova',  'N09876543', 'KZ', '1995-09-17', 'aliya.n@example.com',   '+77011234567'),
    ('Kenji',   'Sato',       'TK9988776', 'JP', '1988-12-03', 'kenji.sato@example.com','+819012345678'),
    ('Emily',   'Brown',      '123456789', 'GB', '2001-02-25', 'emily.b@example.com',   '+447700900123');

-- Bulk passengers made from name lists.
INSERT INTO passengers (first_name, last_name, passport_no, nationality, date_of_birth, email)
SELECT fn[1 + (i % array_length(fn, 1))],
       ln[1 + ((i / 7) % array_length(ln, 1))],
       'P' || lpad(i::text, 8, '0'),
       nat[1 + (i % array_length(nat, 1))],
       DATE '1950-01-01' + (i * 37 % 20000),
       'passenger' || i || '@example.com'
FROM generate_series(1, 3000) AS i,
     (SELECT ARRAY['Azamat', 'Nurlan', 'Bakyt', 'Aigerim', 'Ayse', 'Emre', 'Zeynep', 'Can', 'Olivia',
                   'James', 'Sophia', 'Liam', 'Yuki', 'Hana', 'Dana', 'Timur', 'Saule', 'Omar',
                   'Fatima', 'Lucas', 'Mia', 'Arman', 'Kanat', 'Selin'] AS fn,
             ARRAY['Asanov', 'Bekov', 'Demir', 'Sahin', 'Celik', 'Smith', 'Johnson', 'Tanaka',
                   'Suzuki', 'Abenov', 'Iskakov', 'Ozturk', 'Aydin', 'Wilson', 'Taylor', 'Al Mansoori',
                   'Kadyrov', 'Sultanov', 'Mamytov', 'Arslan'] AS ln,
             ARRAY['KG', 'TR', 'KZ', 'US', 'GB', 'JP', 'AE', 'DE'] AS nat) AS names;

-- Every third passenger is a Miles&Smiles member.
INSERT INTO loyalty_accounts (passenger_id, member_no, tier, miles, joined_on)
SELECT passenger_id,
       'TK' || lpad(passenger_id::text, 9, '0'),
       (ARRAY['classic', 'classic', 'classic', 'classic_plus', 'elite', 'elite_plus'])[1 + (passenger_id / 3) % 6],
       (passenger_id * 113) % 40000,
       DATE '2015-01-01' + (passenger_id * 3) % 3600
FROM passengers
WHERE passenger_id % 3 = 1;

------------------------------------------------------------
-- Crew: 5 people per route (captain, first officer, purser, 2 cabin crew)
------------------------------------------------------------

INSERT INTO crew_members (first_name, last_name, role, hired_on)
SELECT (ARRAY['Ahmet', 'Burak', 'Cem', 'Deniz', 'Ece', 'Fatih', 'Gizem', 'Hakan', 'Irem', 'Kerem'])[1 + i % 10],
       (ARRAY['Aksoy', 'Bulut', 'Cetin', 'Dogan', 'Erdem', 'Gunes', 'Kilic', 'Polat', 'Tekin', 'Yildiz', 'Koc'])[1 + (i / 10) % 11],
       (ARRAY['captain', 'first_officer', 'purser', 'cabin_crew', 'cabin_crew'])[1 + i % 5],
       DATE '2008-01-01' + (i * 41) % 6000
FROM generate_series(0, 18 * 5 - 1) AS i;

-- Crew team k works route k. One flight per route per day, so no overlaps.
INSERT INTO flight_crew (flight_id, crew_id)
SELECT f.flight_id, c.crew_id
FROM flights f
JOIN crew_members c ON (c.crew_id - 1) / 5 + 1 = f.route_id;

------------------------------------------------------------
-- Bookings, tickets, payments, baggage
------------------------------------------------------------

-- PNR from a number: 6 characters in base 32.
CREATE FUNCTION pg_temp.to_pnr(n BIGINT) RETURNS CHAR(6) LANGUAGE sql IMMUTABLE AS $$
    SELECT string_agg(substr('ABCDEFGHJKLMNPQRSTUVWXYZ23456789',
                             ((n + 1000000) / (32 ^ p)::bigint % 32)::int + 1, 1), '' ORDER BY p DESC)
    FROM generate_series(0, 5) AS p
$$;

-- Plan which seats are sold. Each route has its own demand, every flight is 30-88 % full.
CREATE TEMP TABLE planned AS
SELECT row_number() OVER (ORDER BY flight_id, rn) AS gen_id, *
FROM (
    SELECT f.flight_id, f.route_id, f.model_id, f.departure_time, s.seat_id, s.cabin_class,
           CASE s.cabin_class WHEN 'business' THEN f.business_fare ELSE f.economy_fare END AS fare,
           row_number() OVER (PARTITION BY f.flight_id ORDER BY md5(f.flight_id || '-' || s.seat_id)) AS rn,
           count(*) OVER (PARTITION BY f.flight_id) AS capacity
    FROM flights f
    JOIN seats s USING (model_id)
    WHERE s.seat_no NOT IN ('2A', '2C', '12A', '12B', '12C', '30D', '31D')   -- kept free for the demo files
) x
WHERE rn <= capacity * (0.30 + (route_id * 13 % 40) / 100.0 + (flight_id * 37 % 20) / 100.0);

-- Different passengers on one flight: (rn * 31) mod 3000 never repeats for rn < 3000.
ALTER TABLE planned ADD COLUMN passenger_id INTEGER;
UPDATE planned SET passenger_id = 8 + 1 + ((flight_id * 7919 + rn * 31) % 3000);

INSERT INTO bookings (pnr, contact_email, created_at)
SELECT pg_temp.to_pnr(p.gen_id),
       ps.email,
       p.departure_time - make_interval(days => 3 + (p.gen_id % 60)::int)
FROM planned p
JOIN passengers ps USING (passenger_id);

INSERT INTO tickets (ticket_no, booking_id, passenger_id, flight_id, model_id, seat_id, fare, issued_at)
SELECT '235' || lpad(nextval('ticket_no_seq')::text, 10, '0'),
       b.booking_id, p.passenger_id, p.flight_id, p.model_id, p.seat_id, p.fare, b.created_at
FROM planned p
JOIN bookings b ON b.pnr = pg_temp.to_pnr(p.gen_id)
ORDER BY p.gen_id;

-- Most bookings are paid in full, some in two parts, about 4 % are not paid yet.
INSERT INTO payments (booking_id, amount, method, paid_at)
SELECT b.booking_id,
       CASE WHEN b.booking_id % 10 = 0 THEN ROUND(t.fare / 2, 2) ELSE t.fare END,
       (ARRAY['card', 'card', 'card', 'transfer', 'cash', 'miles'])[1 + b.booking_id % 6],
       b.created_at + INTERVAL '5 minutes'
FROM bookings b
JOIN tickets t USING (booking_id)
WHERE b.booking_id % 25 <> 0;

INSERT INTO payments (booking_id, amount, method, paid_at)
SELECT b.booking_id, t.fare - ROUND(t.fare / 2, 2), 'card', b.created_at + INTERVAL '2 days'
FROM bookings b
JOIN tickets t USING (booking_id)
WHERE b.booking_id % 10 = 0 AND b.booking_id % 25 <> 0;

-- About 60 % of passengers check one bag.
INSERT INTO baggage (ticket_id, tag_no, weight_kg)
SELECT ticket_id, 'TK' || lpad(ticket_id::text, 7, '0'), 8 + (ticket_id * 7 % 230) / 10.0
FROM tickets
WHERE ticket_id % 5 IN (0, 1, 2);

------------------------------------------------------------
-- Demo bookings made with the business functions
------------------------------------------------------------

-- A family of two flies Bishkek to Istanbul in 7 days, business class.
INSERT INTO bookings (pnr, contact_email) VALUES ('TOKTO1', 'aibek.t@example.com');
SELECT book_ticket('TOKTO1', 1, f.flight_id, '2A'),
       book_ticket('TOKTO1', 2, f.flight_id, '2C')
FROM flights f
WHERE f.flight_number = 'TK347'
  AND f.departure_time::date = CURRENT_DATE + 7;
INSERT INTO payments (booking_id, amount, method)
SELECT booking_id, total_fare, 'card' FROM v_booking_balance WHERE pnr = 'TOKTO1';

-- Mehmet goes Istanbul - New York and back, economy.
INSERT INTO bookings (pnr, contact_email) VALUES ('YLMZ01', 'mehmet.y@example.com');
SELECT book_ticket('YLMZ01', 3, (SELECT flight_id FROM flights WHERE flight_number = 'TK1'
                                 AND departure_time::date = CURRENT_DATE + 5), '30D'),
       book_ticket('YLMZ01', 3, (SELECT flight_id FROM flights WHERE flight_number = 'TK2'
                                 AND departure_time::date = CURRENT_DATE + 12), '31D');
-- Not paid yet, shows up in the unpaid report.

-- Miles&Smiles accounts for the named passengers.
INSERT INTO loyalty_accounts (passenger_id, member_no, tier, miles, joined_on) VALUES
    (1, 'TK100000001', 'classic_plus', 12500, '2021-06-01'),
    (3, 'TK100000003', 'elite',        58200, '2016-03-12'),
    (7, 'TK100000007', 'elite_plus',  141000, '2012-09-30')
ON CONFLICT (passenger_id) DO NOTHING;

------------------------------------------------------------
-- Flight history: past flights flew, some passengers are checked in for tomorrow.
------------------------------------------------------------

-- Past flights: 96 % of passengers boarded, the rest did not show up.
UPDATE tickets t SET status = 'boarded'
FROM flights f
WHERE f.flight_id = t.flight_id
  AND f.arrival_time < now()
  AND t.ticket_id % 25 <> 0;

UPDATE flights SET status = 'departed' WHERE arrival_time < now();

SELECT count(complete_flight(flight_id)) AS flights_completed
FROM flights
WHERE status = 'departed';

-- Flights in the air right now.
UPDATE tickets t SET status = 'boarded'
FROM flights f
WHERE f.flight_id = t.flight_id AND now() BETWEEN f.departure_time AND f.arrival_time
  AND t.status = 'booked';
UPDATE flights SET status = 'departed'
WHERE now() BETWEEN departure_time AND arrival_time;

-- Online check-in for flights in the next 24 hours.
UPDATE tickets t SET status = 'checked_in'
FROM flights f
WHERE f.flight_id = t.flight_id
  AND f.departure_time BETWEEN now() + INTERVAL '1 hour' AND now() + INTERVAL '24 hours'
  AND t.status = 'booked'
  AND t.ticket_id % 3 <> 0;

-- One flight next week is delayed by 2 hours because of weather.
UPDATE flights
SET status = 'delayed',
    departure_time = departure_time + INTERVAL '2 hours',
    arrival_time = arrival_time + INTERVAL '2 hours'
WHERE flight_number = 'TK2120' AND departure_time::date = CURRENT_DATE + 3;

ANALYZE;
