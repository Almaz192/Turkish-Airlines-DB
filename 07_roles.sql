-- Turkish Airline Management System
-- File 7: users and permissions.
-- Three roles: a check-in/sales agent, a revenue analyst and a read-only auditor.
-- Roles belong to the whole PostgreSQL server, so this file can be run again safely.

SET search_path TO airline;

DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'tk_agent') THEN
        CREATE ROLE tk_agent LOGIN PASSWORD 'agent_demo_123';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'tk_analyst') THEN
        CREATE ROLE tk_analyst LOGIN PASSWORD 'analyst_demo_123';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'tk_auditor') THEN
        CREATE ROLE tk_auditor LOGIN PASSWORD 'auditor_demo_123';
    END IF;
END;
$$;

-- Start from nothing, then give each role only what it needs.
REVOKE ALL ON ALL TABLES IN SCHEMA airline FROM tk_agent, tk_analyst, tk_auditor;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA airline FROM PUBLIC;
GRANT USAGE ON SCHEMA airline TO tk_agent, tk_analyst, tk_auditor;

-- Agent: reads flights and passengers, sells and changes tickets only through the functions.
GRANT SELECT ON airports, routes, flights, aircraft, aircraft_models, seats,
                passengers, loyalty_accounts, bookings, tickets, payments, baggage,
                v_flight_board, v_flight_load, v_booking_balance TO tk_agent;
GRANT INSERT, UPDATE ON passengers, bookings TO tk_agent;
GRANT INSERT ON payments, baggage TO tk_agent;
GRANT USAGE ON ALL SEQUENCES IN SCHEMA airline TO tk_agent;
GRANT EXECUTE ON FUNCTION find_flight(VARCHAR, DATE), create_booking(VARCHAR),
                          book_ticket(CHAR, INTEGER, INTEGER, VARCHAR),
                          change_seat(CHAR, VARCHAR), cancel_ticket(CHAR), check_in(CHAR) TO tk_agent;
-- The booking functions write tickets and history, so they run with the owner's rights.
ALTER FUNCTION book_ticket(CHAR, INTEGER, INTEGER, VARCHAR) SECURITY DEFINER SET search_path = airline;
ALTER FUNCTION change_seat(CHAR, VARCHAR) SECURITY DEFINER SET search_path = airline;
ALTER FUNCTION cancel_ticket(CHAR) SECURITY DEFINER SET search_path = airline;
ALTER FUNCTION check_in(CHAR) SECURITY DEFINER SET search_path = airline;
ALTER FUNCTION create_booking(VARCHAR) SECURITY DEFINER SET search_path = airline;

-- Analyst: reports only. No personal data such as passport numbers.
GRANT SELECT ON v_flight_board, v_flight_load, v_booking_balance,
                flights, routes, airports, aircraft, aircraft_models, seats TO tk_analyst;
GRANT SELECT (ticket_id, flight_id, seat_id, fare, status, issued_at) ON tickets TO tk_analyst;

-- Auditor: reads the history tables.
GRANT SELECT ON ticket_history, flight_status_history, flights, tickets TO tk_auditor;

-- Check: what each role is allowed to do.
SELECT grantee, table_name, string_agg(privilege_type, ', ' ORDER BY privilege_type) AS rights
FROM information_schema.role_table_grants
WHERE table_schema = 'airline' AND grantee LIKE 'tk_%'
GROUP BY grantee, table_name
ORDER BY grantee, table_name;

-- Try it: the analyst cannot see passports.
SET ROLE tk_analyst;
SELECT flight_number, load_factor_pct FROM v_flight_load ORDER BY load_factor_pct DESC LIMIT 3;   -- works
SELECT passport_no FROM passengers LIMIT 1;                                                        -- ERROR, permission denied
RESET ROLE;

-- Try it: the agent can sell a ticket through the function but cannot write tickets directly.
SET ROLE tk_agent;
SELECT create_booking('emily.b@example.com') AS new_pnr;                                          -- works
UPDATE tickets SET fare = 1 WHERE ticket_id = 1;                                                  -- ERROR, permission denied
RESET ROLE;
