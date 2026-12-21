-- Part 9: non-destructive privilege smoke tests.
-- Run as the database owner/administrator after db/75_security_roles.sql.
-- Uses catalog privilege checks; it does not SET ROLE or alter business data.

SELECT
    has_schema_privilege('wb_readonly', 'insight', 'USAGE') AS readonly_can_use_insight,
    has_schema_privilege('wb_readonly', 'proc', 'USAGE') AS readonly_can_use_proc,
    has_table_privilege('wb_readonly', 'insight.award_fact', 'SELECT') AS readonly_can_read_award_fact,
    has_table_privilege('wb_readonly', 'proc.award', 'UPDATE') AS readonly_can_update_award,
    has_table_privilege('wb_award_editor', 'proc.award', 'UPDATE') AS editor_has_some_award_update,
    has_column_privilege('wb_award_editor', 'proc.award', 'share_usd', 'UPDATE') AS editor_can_update_share,
    has_column_privilege('wb_award_editor', 'proc.award', 'economy_id', 'UPDATE') AS editor_can_update_economy,
    has_table_privilege('wb_award_editor', 'proc.award_version', 'INSERT') AS editor_can_insert_audit_directly,
    has_column_privilege('wb_reviewer', 'proc.review_case', 'status', 'UPDATE') AS reviewer_can_update_status,
    has_column_privilege('wb_reviewer', 'proc.review_case', 'priority', 'UPDATE') AS reviewer_can_update_priority;

-- Expected results when Part 7 and Part 8 objects exist:
-- readonly_can_use_insight = true; readonly_can_use_proc = true (USAGE is shared)
-- readonly_can_read_award_fact = true; readonly_can_update_award = false
-- editor_can_update_share = true; editor_can_update_economy = false
-- editor_can_insert_audit_directly = false
-- reviewer_can_update_status = true; reviewer_can_update_priority = false
-- Note: wb_readonly has schema USAGE on proc so it can call the explicitly
-- granted total helper; table-level SELECT remains restricted to insight.

SELECT
    has_function_privilege('wb_analyst', 'proc.contract_award_total(integer)', 'EXECUTE') AS analyst_can_call_total,
    has_function_privilege('wb_reviewer', 'proc.claim_next_review_case(text)', 'EXECUTE') AS reviewer_can_claim_case,
    has_function_privilege('wb_award_editor', 'proc.update_award_share(integer,text,proc.usd,text)', 'EXECUTE') AS editor_can_call_update;
