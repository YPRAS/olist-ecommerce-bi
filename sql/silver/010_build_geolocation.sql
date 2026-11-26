-- Build silver.geolocation and silver.geolocation_prefix from Bronze.
-- The observation table keeps every row. The prefix table is the only
-- geolocation result that may later be joined to customers or sellers.
-- A failed check rolls this whole script back.

DROP TABLE IF EXISTS silver.geolocation_prefix;
DROP TABLE IF EXISTS silver.geolocation;

CREATE TABLE silver.geolocation (
    geolocation_zip_code_prefix TEXT NOT NULL,
    geolocation_lat NUMERIC NOT NULL,
    geolocation_lng NUMERIC NOT NULL,
    geolocation_city TEXT NOT NULL,
    geolocation_state TEXT NOT NULL,
    coordinate_in_bounds BOOLEAN NOT NULL,
    source_file_name TEXT NOT NULL,
    source_row_number BIGINT NOT NULL,
    transformed_at_utc TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT geolocation_source_row_key UNIQUE (source_row_number),
    CONSTRAINT geolocation_zip_prefix_length CHECK (
        char_length(geolocation_zip_code_prefix) = 5
    )
);

INSERT INTO silver.geolocation (
    geolocation_zip_code_prefix,
    geolocation_lat,
    geolocation_lng,
    geolocation_city,
    geolocation_state,
    coordinate_in_bounds,
    source_file_name,
    source_row_number
)
SELECT
    NULLIF(btrim(geolocation_zip_code_prefix), ''),
    NULLIF(btrim(geolocation_lat), '')::NUMERIC,
    NULLIF(btrim(geolocation_lng), '')::NUMERIC,
    NULLIF(btrim(geolocation_city), ''),
    NULLIF(btrim(geolocation_state), ''),
    (
        NULLIF(btrim(geolocation_lat), '')::NUMERIC BETWEEN -35 AND 6
        AND NULLIF(btrim(geolocation_lng), '')::NUMERIC BETWEEN -74 AND -32
    ),
    NULLIF(btrim(source_file_name), ''),
    source_row_number
FROM bronze.olist_geolocation;

CREATE TABLE silver.geolocation_prefix (
    geolocation_zip_code_prefix TEXT NOT NULL,
    geolocation_lat NUMERIC NOT NULL,
    geolocation_lng NUMERIC NOT NULL,
    geolocation_city TEXT NOT NULL,
    geolocation_state TEXT NOT NULL,
    coordinate_status TEXT NOT NULL,
    coordinate_row_count INTEGER NOT NULL,
    source_row_count INTEGER NOT NULL,
    transformed_at_utc TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT geolocation_prefix_pkey PRIMARY KEY (geolocation_zip_code_prefix),
    CONSTRAINT geolocation_prefix_status_known CHECK (
        coordinate_status IN (
            'within_screening_bounds',
            'outside_screening_bounds'
        )
    ),
    CONSTRAINT geolocation_prefix_counts_valid CHECK (
        coordinate_row_count > 0
        AND coordinate_row_count <= source_row_count
    )
);

WITH prefix_flags AS (
    SELECT
        geolocation_zip_code_prefix,
        BOOL_OR(coordinate_in_bounds) AS has_in_bounds,
        COUNT(*) AS source_row_count
    FROM silver.geolocation
    GROUP BY geolocation_zip_code_prefix
),
coordinate_rows AS (
    SELECT observations.*
    FROM silver.geolocation AS observations
    JOIN prefix_flags
        ON prefix_flags.geolocation_zip_code_prefix
            = observations.geolocation_zip_code_prefix
    WHERE observations.coordinate_in_bounds
        OR NOT prefix_flags.has_in_bounds
),
coordinate_means AS (
    SELECT
        geolocation_zip_code_prefix,
        AVG(geolocation_lat) AS geolocation_lat,
        AVG(geolocation_lng) AS geolocation_lng,
        COUNT(*) AS coordinate_row_count
    FROM coordinate_rows
    GROUP BY geolocation_zip_code_prefix
),
selected_city AS (
    SELECT DISTINCT ON (geolocation_zip_code_prefix)
        geolocation_zip_code_prefix,
        geolocation_city
    FROM (
        SELECT
            geolocation_zip_code_prefix,
            geolocation_city,
            COUNT(*) AS city_rows
        FROM coordinate_rows
        GROUP BY geolocation_zip_code_prefix, geolocation_city
    ) AS city_counts
    ORDER BY geolocation_zip_code_prefix, city_rows DESC, geolocation_city
),
selected_state AS (
    SELECT DISTINCT ON (geolocation_zip_code_prefix)
        geolocation_zip_code_prefix,
        geolocation_state
    FROM (
        SELECT
            geolocation_zip_code_prefix,
            geolocation_state,
            COUNT(*) AS state_rows
        FROM coordinate_rows
        GROUP BY geolocation_zip_code_prefix, geolocation_state
    ) AS state_counts
    ORDER BY geolocation_zip_code_prefix, state_rows DESC, geolocation_state
)
INSERT INTO silver.geolocation_prefix (
    geolocation_zip_code_prefix,
    geolocation_lat,
    geolocation_lng,
    geolocation_city,
    geolocation_state,
    coordinate_status,
    coordinate_row_count,
    source_row_count
)
SELECT
    prefix_flags.geolocation_zip_code_prefix,
    coordinate_means.geolocation_lat,
    coordinate_means.geolocation_lng,
    selected_city.geolocation_city,
    selected_state.geolocation_state,
    CASE
        WHEN prefix_flags.has_in_bounds THEN 'within_screening_bounds'
        ELSE 'outside_screening_bounds'
    END,
    coordinate_means.coordinate_row_count,
    prefix_flags.source_row_count
FROM prefix_flags
JOIN coordinate_means
    ON coordinate_means.geolocation_zip_code_prefix
        = prefix_flags.geolocation_zip_code_prefix
JOIN selected_city
    ON selected_city.geolocation_zip_code_prefix
        = prefix_flags.geolocation_zip_code_prefix
JOIN selected_state
    ON selected_state.geolocation_zip_code_prefix
        = prefix_flags.geolocation_zip_code_prefix;

DO $geolocation_checks$
DECLARE
    observation_rows BIGINT;
    observation_prefixes BIGINT;
    outside_rows BIGINT;
    bounds_mismatch BIGINT;
    min_row BIGINT;
    max_row BIGINT;
    distinct_rows BIGINT;
    prefix_rows BIGINT;
    outside_prefixes BIGINT;
    untraced_prefixes BIGINT;
BEGIN
    SELECT
        COUNT(*),
        COUNT(DISTINCT geolocation_zip_code_prefix),
        COUNT(*) FILTER (WHERE NOT coordinate_in_bounds)
    INTO observation_rows, observation_prefixes, outside_rows
    FROM silver.geolocation;

    IF observation_rows <> 1000163
        OR observation_prefixes <> 19015
        OR outside_rows <> 29 THEN
        RAISE EXCEPTION
            'geolocation observation check failed: rows %, prefixes %, outside %',
            observation_rows,
            observation_prefixes,
            outside_rows;
    END IF;

    SELECT COUNT(*)
    INTO bounds_mismatch
    FROM silver.geolocation
    WHERE coordinate_in_bounds IS DISTINCT FROM (
        geolocation_lat BETWEEN -35 AND 6
        AND geolocation_lng BETWEEN -74 AND -32
    );

    IF bounds_mismatch <> 0 THEN
        RAISE EXCEPTION
            'coordinate_in_bounds does not match the screening bounds: %',
            bounds_mismatch;
    END IF;

    SELECT MIN(source_row_number), MAX(source_row_number), COUNT(DISTINCT source_row_number)
    INTO min_row, max_row, distinct_rows
    FROM silver.geolocation;

    IF min_row <> 1 OR max_row <> 1000163 OR distinct_rows <> 1000163 THEN
        RAISE EXCEPTION
            'geolocation source_row_number check failed: min %, max %, distinct %',
            min_row, max_row, distinct_rows;
    END IF;

    SELECT
        COUNT(*),
        COUNT(*) FILTER (WHERE coordinate_status = 'outside_screening_bounds')
    INTO prefix_rows, outside_prefixes
    FROM silver.geolocation_prefix;

    IF prefix_rows <> 19015 OR outside_prefixes <> 4 THEN
        RAISE EXCEPTION
            'geolocation prefix check failed: rows %, outside %',
            prefix_rows,
            outside_prefixes;
    END IF;

    SELECT COUNT(*)
    INTO untraced_prefixes
    FROM silver.geolocation_prefix AS prefixes
    LEFT JOIN silver.geolocation AS observations
        ON observations.geolocation_zip_code_prefix
            = prefixes.geolocation_zip_code_prefix
    WHERE observations.geolocation_zip_code_prefix IS NULL;

    IF untraced_prefixes <> 0 THEN
        RAISE EXCEPTION
            'geolocation prefix rows do not trace to an observation: %',
            untraced_prefixes;
    END IF;
END
$geolocation_checks$;
