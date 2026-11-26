CREATE SCHEMA IF NOT EXISTS gold;

COMMENT ON SCHEMA gold IS
    'Business star schema built from Silver. Power BI reads this schema. Builds replace tables and do not change Silver or Bronze.';
