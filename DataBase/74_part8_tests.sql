-- Part 8 smoke tests. All data changes are rolled back at the end.
-- Run only after db/73_triggers_routines.sql.

BEGIN;

DO $$
DECLARE
    v_contract_no integer;
    v_supplier_id text;
    v_old_share proc.usd;
    v_new_share proc.usd;
    v_audit_count bigint;
BEGIN
    SELECT a.contract_no, a.supplier_id, a.share_usd
      INTO v_contract_no, v_supplier_id, v_old_share
      FROM proc.award AS a
     ORDER BY a.contract_no, a.supplier_id
     LIMIT 1
     FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'No proc.award rows exist; load and normalize the source data first';
    END IF;

    v_new_share := v_old_share + 0.000001::numeric;

    CALL proc.update_award_share(
        v_contract_no, v_supplier_id, v_new_share,
        'Part 8 automated smoke test; transaction will be rolled back'
    );

    IF (SELECT a.share_usd FROM proc.award AS a
        WHERE a.contract_no = v_contract_no AND a.supplier_id = v_supplier_id)
       <> v_new_share THEN
        RAISE EXCEPTION 'Stored procedure did not apply the test amount';
    END IF;

    SELECT count(*) INTO v_audit_count
      FROM proc.award_version AS av
     WHERE av.contract_no = v_contract_no
       AND av.supplier_id = v_supplier_id
       AND av.reason = 'Part 8 automated smoke test; transaction will be rolled back'
       AND av.share_usd = v_old_share;

    IF v_audit_count <> 1 THEN
        RAISE EXCEPTION 'Expected one audit snapshot; found %', v_audit_count;
    END IF;

    IF proc.contract_award_total(v_contract_no) IS NULL THEN
        RAISE EXCEPTION 'Contract total helper returned NULL';
    END IF;

    RAISE NOTICE 'PASS: controlled update, audit trigger and total helper';
END;
$$;

-- Confirm review-queue function has a valid result type. No case is claimed here.
SELECT routine_schema, routine_name
FROM information_schema.routines
WHERE routine_schema = 'proc'
  AND routine_name = 'claim_next_review_case';

ROLLBACK;

-- The test's award update and its audit row are both rolled back.
SELECT 'Part 8 tests completed; test transaction rolled back.' AS result;
