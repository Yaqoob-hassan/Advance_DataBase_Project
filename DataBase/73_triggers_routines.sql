-- Part 8: triggers, stored procedures, audit history and safe work-queue claiming.
-- PostgreSQL 16+. Run after Parts 1-5 have created and populated proc.*.
-- This setup is additive and does not rewrite or truncate business data.

BEGIN;

-- 1. Audit trigger: preserve the OLD award amount whenever share_usd changes.
-- proc.award_version already exists from Part 2 and references the live award.
CREATE OR REPLACE FUNCTION proc.audit_award_share_change()
RETURNS trigger
LANGUAGE plpgsql
AS $$
DECLARE
    v_reason text;
BEGIN
    IF NEW.share_usd IS DISTINCT FROM OLD.share_usd THEN
        v_reason := NULLIF(btrim(current_setting('app.change_reason', true)), '');
        INSERT INTO proc.award_version
            (contract_no, supplier_id, changed_at, share_usd, changed_by, reason)
        VALUES
            (OLD.contract_no, OLD.supplier_id, clock_timestamp(), OLD.share_usd,
             session_user, COALESCE(v_reason, 'Direct UPDATE; no reason supplied'));
    END IF;
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_award_share_audit ON proc.award;
CREATE TRIGGER trg_award_share_audit
BEFORE UPDATE OF share_usd ON proc.award
FOR EACH ROW
WHEN (OLD.share_usd IS DISTINCT FROM NEW.share_usd)
EXECUTE FUNCTION proc.audit_award_share_change();

COMMENT ON FUNCTION proc.audit_award_share_change() IS
    'Stores the previous award amount in proc.award_version before a changed share_usd is written.';

-- 2. Controlled award amount update. SELECT FOR UPDATE serializes concurrent
-- updates to the same award row. The audit trigger records the previous value.
CREATE OR REPLACE PROCEDURE proc.update_award_share(
    IN p_contract_no integer,
    IN p_supplier_id text,
    IN p_new_share_usd proc.usd,
    IN p_reason text
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_current_share proc.usd;
BEGIN
    IF p_reason IS NULL OR btrim(p_reason) = '' THEN
        RAISE EXCEPTION 'A non-empty change reason is required';
    END IF;

    SELECT a.share_usd
      INTO v_current_share
      FROM proc.award AS a
     WHERE a.contract_no = p_contract_no
       AND a.supplier_id = p_supplier_id
     FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Award not found for contract % and supplier %',
            p_contract_no, p_supplier_id;
    END IF;

    -- Transaction-local setting: the trigger reads this value for its audit row.
    PERFORM set_config('app.change_reason', btrim(p_reason), true);

    UPDATE proc.award
       SET share_usd = p_new_share_usd
     WHERE contract_no = p_contract_no
       AND supplier_id = p_supplier_id;

    RAISE NOTICE 'Award updated. Previous amount: %, new amount: %',
        v_current_share, p_new_share_usd;
END;
$$;

-- 3. Atomically claim one review item. SKIP LOCKED lets concurrent workers
-- take different open cases instead of waiting on the same row.
CREATE OR REPLACE FUNCTION proc.claim_next_review_case(p_reviewer text)
RETURNS TABLE (
    claimed_case_id integer,
    claimed_contract_no integer,
    claimed_priority numeric(8,3),
    claimed_status text,
    claimed_reviewer text,
    claimed_taken_at timestamptz
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_case_id integer;
BEGIN
    IF p_reviewer IS NULL OR btrim(p_reviewer) = '' THEN
        RAISE EXCEPTION 'Reviewer name must not be empty';
    END IF;

    SELECT rc.case_id
      INTO v_case_id
      FROM proc.review_case AS rc
     WHERE rc.status = 'open'
     ORDER BY rc.priority DESC, rc.case_id
     FOR UPDATE SKIP LOCKED
     LIMIT 1;

    IF NOT FOUND THEN
        RETURN;
    END IF;

    RETURN QUERY
    UPDATE proc.review_case AS rc
       SET status = 'in_progress',
           reviewer = btrim(p_reviewer),
           taken_at = clock_timestamp()
     WHERE rc.case_id = v_case_id
    RETURNING rc.case_id, rc.contract_no, rc.priority, rc.status,
              rc.reviewer, rc.taken_at;
END;
$$;

-- 4. Complete a review only when it is currently assigned to this reviewer.
CREATE OR REPLACE PROCEDURE proc.close_review_case(
    IN p_case_id integer,
    IN p_reviewer text,
    IN p_final_status text DEFAULT 'closed'
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_rows integer;
BEGIN
    IF p_final_status NOT IN ('closed', 'rejected') THEN
        RAISE EXCEPTION 'Final status must be closed or rejected';
    END IF;

    UPDATE proc.review_case
       SET status = p_final_status
     WHERE case_id = p_case_id
       AND status = 'in_progress'
       AND reviewer = p_reviewer;

    GET DIAGNOSTICS v_rows = ROW_COUNT;
    IF v_rows = 0 THEN
        RAISE EXCEPTION
            'Case % is not in progress under reviewer % (or does not exist)',
            p_case_id, p_reviewer;
    END IF;
END;
$$;

-- 5. Read-only helper function: current supplier-participation total for a contract.
CREATE OR REPLACE FUNCTION proc.contract_award_total(p_contract_no integer)
RETURNS numeric(24,6)
LANGUAGE sql
STABLE
AS $$
    SELECT COALESCE(SUM(a.share_usd), 0)::numeric(24,6)
      FROM proc.award AS a
     WHERE a.contract_no = p_contract_no;
$$;

COMMENT ON PROCEDURE proc.update_award_share(integer, text, proc.usd, text) IS
    'Updates one award amount under a row lock; the audit trigger stores the prior amount.';
COMMENT ON FUNCTION proc.claim_next_review_case(text) IS
    'Claims the highest-priority available review case using FOR UPDATE SKIP LOCKED.';
COMMENT ON PROCEDURE proc.close_review_case(integer, text, text) IS
    'Closes or rejects a case only for the reviewer currently assigned to it.';

COMMIT;

-- Quick metadata checks (no business rows are modified).
SELECT routine_schema, routine_name, routine_type
FROM information_schema.routines
WHERE routine_schema = 'proc'
  AND routine_name IN (
      'audit_award_share_change', 'update_award_share',
      'claim_next_review_case', 'close_review_case', 'contract_award_total'
  )
ORDER BY routine_name;

SELECT trigger_name, event_manipulation, event_object_table, action_timing
FROM information_schema.triggers
WHERE trigger_schema = 'proc'
  AND trigger_name = 'trg_award_share_audit';
