CREATE SCHEMA IF NOT EXISTS audit;

CREATE TABLE IF NOT EXISTS audit.bronze_load_run (
    run_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    source_file_name TEXT NOT NULL,
    target_table TEXT NOT NULL,
    started_at_utc TIMESTAMPTZ NOT NULL,
    finished_at_utc TIMESTAMPTZ NULL,
    status TEXT NOT NULL,
    rows_read BIGINT NULL,
    rows_loaded BIGINT NULL,
    error_message TEXT NULL
);
