-- Stage 4: reconcile the immutable landing rows with normalized target tables.
-- Every check is stored in ctl.reconcile. A failed check stops the script.

DELETE FROM ctl.reconcile WHERE check_id LIKE 'ETL_%';

INSERT INTO ctl.reconcile(check_id, statement, expected, actual)
SELECT 'ETL_SOURCE_TO_AWARD_ROWS',
       'Every source supplier-contract line becomes exactly one proc.award row.',
       (SELECT count(*)::text FROM landing.award_line),
       (SELECT count(*)::text FROM proc.award)
UNION ALL
SELECT 'ETL_DISTINCT_CONTRACTS',
       'Distinct World Bank contract numbers match proc.contract rows.',
       (SELECT count(DISTINCT contract_no)::text FROM landing.award_line),
       (SELECT count(*)::text FROM proc.contract)
UNION ALL
SELECT 'ETL_DISTINCT_SUPPLIERS',
       'Distinct source supplier IDs match proc.supplier rows.',
       (SELECT count(DISTINCT supplier_id)::text FROM landing.award_line),
       (SELECT count(*)::text FROM proc.supplier)
UNION ALL
SELECT 'ETL_DISTINCT_PROJECTS',
       'Distinct source project IDs match proc.project rows.',
       (SELECT count(DISTINCT project_id)::text FROM landing.award_line),
       (SELECT count(*)::text FROM proc.project)
UNION ALL
SELECT 'ETL_AMOUNT_TOTAL',
       'Published award amount total is preserved to cents.',
       (SELECT to_char(sum(amount_usd::numeric), 'FM999999999999999999999999999999990.000000') FROM landing.award_line),
       (SELECT to_char(sum(share_usd), 'FM999999999999999999999999999999990.000000') FROM proc.award)
UNION ALL
SELECT 'ETL_SOURCE_LINE_TRACE',
       'Every source line number is present once in proc.award.',
       (SELECT count(*)::text FROM landing.award_line),
       (SELECT count(DISTINCT source_line)::text FROM proc.award)
UNION ALL
SELECT 'ETL_ORPHAN_AWARDS',
       'No award has a missing contract or supplier parent.',
       '0',
       (SELECT count(*)::text FROM proc.award a
         LEFT JOIN proc.contract c USING (contract_no)
         LEFT JOIN proc.supplier s USING (supplier_id)
        WHERE c.contract_no IS NULL OR s.supplier_id IS NULL)
UNION ALL
SELECT 'ETL_PRACTICE_PROJECT_LINKS',
       'Every project_practice row references existing project and practice rows.',
       '0',
       (SELECT count(*)::text FROM proc.project_practice pp
         LEFT JOIN proc.project p USING (project_id)
         LEFT JOIN proc.practice pr USING (practice_id)
        WHERE p.project_id IS NULL OR pr.practice_id IS NULL);

DO $$
DECLARE failed_count integer;
BEGIN
    SELECT count(*) INTO failed_count
    FROM ctl.reconcile
    WHERE check_id LIKE 'ETL_%' AND NOT ok;
    IF failed_count > 0 THEN
        RAISE EXCEPTION 'Stage 4 reconciliation failed: % check(s). Inspect ctl.reconcile.', failed_count;
    END IF;
END $$;

SELECT check_id, expected, actual, ok, checked_at
FROM ctl.reconcile
WHERE check_id LIKE 'ETL_%'
ORDER BY check_id;
