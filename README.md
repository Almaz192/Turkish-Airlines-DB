# Turkish Airline Management System

Almaz Akzholtoev - Databases (COM-424.1), final project

A PostgreSQL database for an airline: airports, routes, aircraft and seat maps, flights, passengers,
bookings and tickets, payments, baggage, crew and the Miles&Smiles loyalty program.
It sells seats without double booking, keeps the history of every ticket and flight,
and gives reports on load factor, revenue and unpaid bookings.

## Files

| File | What it does |
| --- | --- |
| [01_schema.sql](01_schema.sql) | 15 tables with primary keys, foreign keys and constraints |
| [02_functions_and_views.sql](02_functions_and_views.sql) | Triggers, booking functions and report views |
| [03_seed.sql](03_seed.sql) | Test data: 10 airports, 18 routes, 16 aircraft, 738 flights, 3,008 passengers, about 92,000 tickets |
| [04_queries.sql](04_queries.sql) | 24 queries: basic, aggregates, joins, subqueries, CTEs, window functions |
| [05_transactions.sql](05_transactions.sql) | Transactions: booking, double booking blocked, all-or-nothing, SAVEPOINT, flight cancellation |
| [06_indexes.sql](06_indexes.sql) | Indexes with EXPLAIN ANALYZE before and after |
| [07_roles.sql](07_roles.sql) | Users and permissions: agent, analyst, auditor |
| [concurrency.sql](concurrency.sql) | Two agents sell the same seat at the same time (two pgAdmin windows) |
| [verify.sql](verify.sql) | Health check: row counts and business rules, every problem count should be 0 |
| [run_all.sql](run_all.sql) | Runs everything at once in psql |
| [presentation/turkish_airlines_db.pptx](presentation/turkish_airlines_db.pptx) | Slides for the project defense, with speaker notes |

## ER diagram

```mermaid
erDiagram
    AIRPORTS ||--o{ ROUTES : "origin"
    AIRPORTS ||--o{ ROUTES : "destination"
    ROUTES ||--o{ FLIGHTS : "flown as"
    AIRCRAFT_MODELS ||--o{ AIRCRAFT : "type of"
    AIRCRAFT_MODELS ||--o{ SEATS : "seat map"
    AIRCRAFT ||--o{ FLIGHTS : "operates"
    FLIGHTS ||--o{ TICKETS : "carries"
    SEATS ||--o{ TICKETS : "assigned"
    PASSENGERS ||--o{ TICKETS : "travels on"
    PASSENGERS ||--o| LOYALTY_ACCOUNTS : "member"
    BOOKINGS ||--|{ TICKETS : "contains"
    BOOKINGS ||--o{ PAYMENTS : "paid by"
    TICKETS ||--o{ BAGGAGE : "checks"
    FLIGHTS ||--o{ FLIGHT_CREW : "staffed by"
    CREW_MEMBERS ||--o{ FLIGHT_CREW : "works"
    TICKETS ||--o{ TICKET_HISTORY : "logged in"
    FLIGHTS ||--o{ FLIGHT_STATUS_HISTORY : "logged in"

    AIRPORTS {
        int airport_id PK
        char iata_code UK
        varchar name
        varchar city
        varchar country
        varchar timezone
    }
    ROUTES {
        int route_id PK
        int origin_airport_id FK
        int destination_airport_id FK
        int distance_km
    }
    AIRCRAFT_MODELS {
        int model_id PK
        varchar manufacturer
        varchar model_name
        int range_km
    }
    SEATS {
        int seat_id PK
        int model_id FK
        varchar seat_no
        varchar cabin_class
    }
    AIRCRAFT {
        int aircraft_id PK
        varchar registration UK
        int model_id FK
        boolean in_service
    }
    FLIGHTS {
        int flight_id PK
        varchar flight_number
        int route_id FK
        int aircraft_id FK
        int model_id FK
        timestamptz departure_time
        timestamptz arrival_time
        varchar status
        numeric economy_fare
        numeric business_fare
    }
    PASSENGERS {
        int passenger_id PK
        varchar first_name
        varchar last_name
        varchar passport_no UK
        char nationality
        date date_of_birth
        varchar email UK
    }
    LOYALTY_ACCOUNTS {
        int passenger_id PK, FK
        varchar member_no UK
        varchar tier
        int miles
    }
    BOOKINGS {
        int booking_id PK
        char pnr UK
        varchar contact_email
        timestamptz created_at
        varchar status
    }
    TICKETS {
        int ticket_id PK
        char ticket_no UK
        int booking_id FK
        int passenger_id FK
        int flight_id FK
        int seat_id FK
        numeric fare
        varchar status
    }
    PAYMENTS {
        int payment_id PK
        int booking_id FK
        numeric amount
        varchar method
        timestamptz paid_at
    }
    BAGGAGE {
        int baggage_id PK
        int ticket_id FK
        varchar tag_no UK
        numeric weight_kg
    }
    CREW_MEMBERS {
        int crew_id PK
        varchar first_name
        varchar last_name
        varchar role
    }
    FLIGHT_CREW {
        int flight_id PK, FK
        int crew_id PK, FK
    }
    TICKET_HISTORY {
        bigint history_id PK
        int ticket_id FK
        varchar old_status
        varchar new_status
        int old_seat_id FK
        int new_seat_id FK
        timestamptz changed_at
    }
    FLIGHT_STATUS_HISTORY {
        bigint history_id PK
        int flight_id FK
        varchar old_status
        varchar new_status
        timestamptz changed_at
    }
```

## Normalization

- **1NF:** every column holds one value. Seats are rows in `seats`, not a list in a text field.
- **2NF:** tables with a composite key (`flight_crew`) have no columns that depend on only part of the key.
- **3NF:** no column depends on another non-key column. A ticket stores `seat_id`, and the cabin class comes from `seats`.
  A booking does not store its total: `v_booking_balance` adds up tickets and payments, so the total can never be out of date.
- `flights.model_id` and `tickets.model_id` are copies kept correct by composite foreign keys
  (`(aircraft_id, model_id)` and `(seat_id, model_id)`). They let the database itself refuse a seat
  that does not exist on the plane that flies the flight.

## Business rules and where they live

| Rule | How it is enforced |
| --- | --- |
| A seat is sold once per flight | Partial unique index `uq_ticket_seat_per_flight` (cancelled tickets do not count) |
| A passenger has one seat per flight | Partial unique index `uq_ticket_passenger_per_flight` |
| The seat exists on that aircraft | Composite foreign keys through `model_id` |
| A plane flies one flight at a time | Exclusion constraint `no_aircraft_overlap` (btree_gist) |
| A crew member works one flight at a time | Trigger `trg_crew_overlap` |
| No sales on cancelled or departed flights | Trigger `trg_ticket_flight_open` |
| Two agents cannot sell the same seat at the same moment | `book_ticket` locks the flight row with `SELECT ... FOR UPDATE` |
| History is kept | Triggers write `ticket_history` and `flight_status_history` |
| Arrival after departure, bag up to 32 kg, valid codes | `CHECK` constraints |

## How to run in pgAdmin

1. Right-click **Databases** > **Create** > **Database**, name it `turkish_airlines`, press **Save**.
2. Right-click `turkish_airlines` > **Query Tool**.
3. Open `01_schema.sql` (folder icon), press **F5**. Do the same for `02_functions_and_views.sql` and `03_seed.sql`.
   The seed takes about 15 seconds.
4. Open `04_queries.sql`. Select one query with the mouse and press **F5** to run only that query.
5. Open `05_transactions.sql` and run it block by block (T1, T2a, T2b...). Blocks marked `-- ERROR` are meant to fail,
   the error message shows the rule that stopped them.
6. Run `06_indexes.sql` and compare the plans: `Seq Scan` before, `Index Scan` after.
7. Run `07_roles.sql`, then `verify.sql`. In the second result every `problems` value is 0.
8. For `concurrency.sql` open a second Query Tool window and follow the numbered steps.

To start over, run 01, 02 and 03 again. Flight dates are counted from today, so there are always past and future flights.

With psql: `createdb turkish_airlines` and then `psql -d turkish_airlines -f run_all.sql` from this folder.

## Index results

Measured with EXPLAIN ANALYZE on the seed data (about 92,000 tickets and 140,000 history rows):

| Query | Before | After |
| --- | --- | --- |
| Trips of one passenger | Seq Scan, 10.3 ms | Index Scan on `idx_tickets_passenger`, 0.10 ms |
| Manifest of one flight | Seq Scan, 6.6 ms | Index Scan on `idx_tickets_flight`, 0.07 ms |
| Bags of one ticket | Seq Scan, 3.9 ms | Index Scan on `idx_baggage_ticket`, 0.05 ms |
| History of one ticket | Seq Scan, 8.7 ms | Index Scan on `idx_ticket_history_ticket`, 0.09 ms |
| Passenger by last name, any case | Seq Scan, 0.9 ms | Expression index `idx_passengers_last_name`, 0.04 ms |

## Backup and restore

Strategy: a full compressed backup every night, a plain SQL copy of the schema before every change to the
structure, and a test restore into a separate database once a week to check that the backup really works.
Roles from `07_roles.sql` belong to the server, not to the database, so they are not in the dump; run `07_roles.sql` after a restore on a new server.

**In pgAdmin:** right-click `turkish_airlines` > **Backup...**, format **Custom**, file `turkish_airlines.dump`.
To restore: create an empty database `turkish_airlines_restore`, right-click it > **Restore...**, choose the file.

**In the terminal:**

```bash
# Full backup, compressed custom format
pg_dump -Fc -d turkish_airlines -f turkish_airlines.dump

# Plain SQL backup of the airline schema (readable, can be opened in any editor)
pg_dump -d turkish_airlines --schema=airline -f turkish_airlines.sql

# Structure only, no data
pg_dump -d turkish_airlines --schema-only -f turkish_airlines_schema.sql

# Restore into a new database and check it
createdb turkish_airlines_restore
pg_restore -d turkish_airlines_restore turkish_airlines.dump
psql -d turkish_airlines_restore -f verify.sql

# Restore only one table, for example after a wrong DELETE
pg_restore -d turkish_airlines --data-only -t payments turkish_airlines.dump

# Export a report to CSV
psql -d turkish_airlines -c "\copy (SELECT * FROM airline.v_flight_board) TO 'flight_board.csv' CSV HEADER"
```

The full backup of the seed data is about 5 MB, the plain SQL file about 30 MB.
The restore was tested: `verify.sql` on the restored database gives the same row counts and 0 problems.

Built and tested on PostgreSQL 16.
