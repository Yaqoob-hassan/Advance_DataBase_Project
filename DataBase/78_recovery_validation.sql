-- Part 10: post-restore validation. Read-only; run against the restored database.
\echo '1. PostgreSQL server and database'
SELECT current_database() AS database_name,
       current_user AS connected_user,
       version() AS postgres_version;

\echo '2. Core schema presence'
SELECT schema_name
FROM information_schema.schemata
WHERE schema_name IN ('landing', 'proc', 'insight', 'ctl')
ORDER BY schema_name;

\echo '3. Core table row counts'
SELECT 'landing.award_line' AS object_name, count(*) AS row_count
FROM landing.award_line
UNION ALL
SELECT 'proc.contract', count(*) FROM proc.contract
UNION ALL
SELECT 'proc.supplier', count(*) FROM proc.supplier
UNION ALL
SELECT 'proc.award', count(*) FROM proc.award
UNION ALL
SELECT 'insight.award_fact', count(*) FROM insight.award_fact
ORDER BY object_name;

\echo '4. Existing reconciliation results'
SELECT check_id, expected, actual, ok, checked_at
FROM ctl.reconcile
ORDER BY check_id;

\echo '5. Audit history and flags'
SELECT count(*) AS award_version_rows FROM proc.award_version;
SELECT flag, count(*) AS flagged_contracts
FROM proc.contract_flag
GROUP BY flag
ORDER BY flag;

\echo '6. Materialized view freshness timestamp is not stored by PostgreSQL automatically.'
\echo 'Compare insight.mv_region_month with source data using project-specific reconciliation queries.'

\echo '7. Check role groups exist'
SELECT rolname, rolcanlogin
FROM pg_roles
WHERE rolname IN ('wb_readonly', 'wb_analyst', 'wb_reviewer',
                  'wb_award_editor', 'wb_data_manager')
ORDER BY rolname;
