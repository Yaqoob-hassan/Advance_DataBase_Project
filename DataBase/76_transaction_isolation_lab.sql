-- Part 9: transaction isolation lab.
-- These are two-session demonstrations. Run each block in the stated session.
-- The file itself contains read-only inspection queries and safe lab templates.

-- A. Check the server's default isolation level and current transaction settings.
SHOW default_transaction_isolation;
SHOW transaction_isolation;

-- B. READ COMMITTED (PostgreSQL default): each statement sees a fresh committed snapshot.
-- SESSION A:
-- BEGIN ISOLATION LEVEL READ COMMITTED;
-- SELECT COUNT(*) FROM proc.review_case WHERE status = 'open';
-- -- Ask Session B to insert/commit a test case in a dedicated disposable database.
-- SELECT COUNT(*) FROM proc.review_case WHERE status = 'open';
-- COMMIT;
-- Expected: the second SELECT can see Session B's committed change.

-- C. REPEATABLE READ: statements in one transaction use a stable snapshot.
-- SESSION A:
-- BEGIN ISOLATION LEVEL REPEATABLE READ;
-- SELECT COUNT(*) FROM proc.review_case WHERE status = 'open';
-- -- Session B commits a test row after the first SELECT.
-- SELECT COUNT(*) FROM proc.review_case WHERE status = 'open';
-- COMMIT;
-- Expected: the second SELECT does not see the row committed after A's snapshot.

-- D. SERIALIZABLE: PostgreSQL detects executions that cannot be equivalent to
-- a serial order. One transaction may fail with SQLSTATE 40001 and must be retried.
-- Use a disposable test table/database for write-skew demonstrations.
-- SESSION A and SESSION B (run concurrently):
-- BEGIN ISOLATION LEVEL SERIALIZABLE;
-- SELECT COUNT(*) FROM proc.review_case WHERE status = 'open';
-- -- Perform a coordinated test write in each session, then:
-- COMMIT;
-- Expected: a serialization failure is possible, not guaranteed for every workload.

-- E. Read-only view of configured roles and membership. No writes performed.
SELECT r.rolname AS granted_role, m.rolname AS member_role,
       a.admin_option
FROM pg_auth_members AS a
JOIN pg_roles AS r ON r.oid = a.roleid
JOIN pg_roles AS m ON m.oid = a.member
WHERE r.rolname IN ('wb_readonly', 'wb_analyst', 'wb_reviewer',
                    'wb_award_editor', 'wb_data_manager')
ORDER BY r.rolname, m.rolname;

-- F. Confirm current database isolation and relevant session identity.
SELECT current_database() AS database_name,
       current_user AS current_role,
       session_user AS login_role,
       current_setting('transaction_isolation') AS isolation_level;
