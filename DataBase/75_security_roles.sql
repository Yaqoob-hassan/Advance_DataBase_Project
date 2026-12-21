-- Part 9: role-based access control and least-privilege grants.
-- PostgreSQL 16+. Run as the database owner/administrator after Parts 1-8.
-- Creates NOLOGIN group roles only; it does not create users or change passwords.
-- Re-runnable and additive. It does not alter business rows.

BEGIN;

DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'wb_readonly') THEN
        CREATE ROLE wb_readonly NOLOGIN;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'wb_analyst') THEN
        CREATE ROLE wb_analyst NOLOGIN;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'wb_reviewer') THEN
        CREATE ROLE wb_reviewer NOLOGIN;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'wb_award_editor') THEN
        CREATE ROLE wb_award_editor NOLOGIN;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'wb_data_manager') THEN
        CREATE ROLE wb_data_manager NOLOGIN;
    END IF;
END
$$;

-- Group roles must never be usable as direct login identities.
ALTER ROLE wb_readonly NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION;
ALTER ROLE wb_analyst NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION;
ALTER ROLE wb_reviewer NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION;
ALTER ROLE wb_award_editor NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION;
ALTER ROLE wb_data_manager NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION;

-- Run the audit trigger function with its owner's rights so award editors do not
-- need direct INSERT privileges on the history table. Install this script as the
-- owner of proc.award_version (normally the same owner who installed Part 8).
ALTER FUNCTION proc.audit_award_share_change() SECURITY DEFINER;
ALTER FUNCTION proc.audit_award_share_change() SET search_path = pg_catalog, proc;

-- Remove implicit PUBLIC access to project schemas and existing routines.
REVOKE ALL ON SCHEMA landing, proc, insight, ctl FROM PUBLIC;
REVOKE ALL ON ALL TABLES IN SCHEMA landing, proc, insight, ctl FROM PUBLIC;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA landing, proc, insight, ctl FROM PUBLIC;
REVOKE EXECUTE ON ALL FUNCTIONS IN SCHEMA proc, insight FROM PUBLIC;
REVOKE EXECUTE ON ALL PROCEDURES IN SCHEMA proc, insight FROM PUBLIC;

-- Schema visibility. No application role receives CREATE on a schema.
GRANT USAGE ON SCHEMA proc, insight TO wb_readonly, wb_analyst, wb_reviewer,
    wb_award_editor, wb_data_manager;

-- Read-only: curated analytical layer only.
GRANT SELECT ON ALL TABLES IN SCHEMA insight TO wb_readonly;

-- Analyst: normalized source tables plus the curated insight layer, read-only.
GRANT SELECT ON ALL TABLES IN SCHEMA proc, insight TO wb_analyst;

-- Reviewer: read-only business visibility and narrowly scoped review workflow updates.
GRANT SELECT ON ALL TABLES IN SCHEMA proc, insight TO wb_reviewer;
GRANT UPDATE (status, reviewer, taken_at) ON proc.review_case TO wb_reviewer;
GRANT EXECUTE ON FUNCTION proc.claim_next_review_case(text) TO wb_reviewer;
GRANT EXECUTE ON PROCEDURE proc.close_review_case(integer, text, text) TO wb_reviewer;

-- Award editor: read-only visibility plus permission to change only the award amount.
-- Audit insertion is performed by the trigger function; its owner must own/insert
-- into proc.award_version. The editor is not granted direct INSERT on that table.
GRANT SELECT ON ALL TABLES IN SCHEMA proc, insight TO wb_award_editor;
GRANT UPDATE (share_usd) ON proc.award TO wb_award_editor;
GRANT EXECUTE ON PROCEDURE proc.update_award_share(integer, text, proc.usd, text)
    TO wb_award_editor;

-- Data manager: broad DML access, but not schema ownership or superuser privileges.
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA proc, insight
    TO wb_data_manager;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA proc, insight TO wb_data_manager;

-- Prevent future objects created by the role running this script from silently
-- becoming PUBLIC-executable. Default grants apply only to this object creator.
ALTER DEFAULT PRIVILEGES IN SCHEMA proc REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC;
ALTER DEFAULT PRIVILEGES IN SCHEMA insight REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC;
ALTER DEFAULT PRIVILEGES IN SCHEMA proc GRANT SELECT ON TABLES TO wb_analyst;
ALTER DEFAULT PRIVILEGES IN SCHEMA insight GRANT SELECT ON TABLES TO wb_readonly, wb_analyst;

-- Explicitly expose the read-only contract total helper to analysts and readers.
GRANT EXECUTE ON FUNCTION proc.contract_award_total(integer)
    TO wb_readonly, wb_analyst, wb_reviewer, wb_award_editor, wb_data_manager;

COMMIT;

-- Verification: inspect effective grants and role attributes.
SELECT rolname, rolcanlogin, rolsuper, rolcreatedb, rolcreaterole
FROM pg_roles
WHERE rolname IN ('wb_readonly', 'wb_analyst', 'wb_reviewer',
                  'wb_award_editor', 'wb_data_manager')
ORDER BY rolname;

SELECT grantee, table_schema, table_name, privilege_type
FROM information_schema.role_table_grants
WHERE grantee IN ('wb_readonly', 'wb_analyst', 'wb_reviewer',
                  'wb_award_editor', 'wb_data_manager')
  AND table_schema IN ('proc', 'insight')
ORDER BY grantee, table_schema, table_name, privilege_type;

SELECT grantee, routine_schema, routine_name, privilege_type
FROM information_schema.role_routine_grants
WHERE grantee IN ('wb_readonly', 'wb_analyst', 'wb_reviewer',
                  'wb_award_editor', 'wb_data_manager')
  AND routine_schema = 'proc'
ORDER BY grantee, routine_name;
