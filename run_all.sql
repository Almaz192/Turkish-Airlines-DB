-- Runs the whole project in psql:  psql -d turkish_airlines -f run_all.sql
-- In pgAdmin open and run the files one by one instead.
\set ON_ERROR_STOP on
\i 01_schema.sql
\i 02_functions_and_views.sql
\i 03_seed.sql
\unset ON_ERROR_STOP
\i 04_queries.sql
\i 05_transactions.sql
\i 06_indexes.sql
\i 07_roles.sql
\i verify.sql
