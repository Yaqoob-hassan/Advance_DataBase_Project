-- Stage 5: post-cleaning reconciliation. Source landing rows remain immutable.
-- The checks distinguish source preservation from curated anomaly exclusion.

DELETE FROM ctl.reconcile WHERE check_id LIKE 'CLEAN_%';

INSERT INTO ctl.reconcile(check_id, statement, expected, actual)
SELECT 'CLEAN_SOURCE_ROWS_PRESERVED',
       'Cleaning does not delete or modify landing records.',
       COALESCE((SELECT records::text FROM ctl.csv_facts ORDER BY counted_at DESC LIMIT 1), 'MISSING_CSV_MANIFEST'),
       (SELECT count(*)::text FROM landing.award_line)
UNION ALL
SELECT 'CLEAN_AWARD_ROWS_PRESERVED',
       'Every source line remains represented by one normalized award row.',
       (SELECT count(*)::text FROM landing.award_line),
       (SELECT count(*)::text FROM proc.award)
UNION ALL
SELECT 'CLEAN_SOURCE_LINE_TRACE',
       'Each normalized award retains a unique source_line.',
       (SELECT count(*)::text FROM landing.award_line),
       (SELECT count(DISTINCT source_line)::text FROM proc.award)
UNION ALL
SELECT 'CLEAN_CONTRACTS_PRESERVED',
       'Cleaning flags do not delete contracts.',
       (SELECT count(DISTINCT btrim(contract_no))::text FROM landing.award_line),
       (SELECT count(*)::text FROM proc.contract)
UNION ALL
SELECT 'CLEAN_SUPPLIERS_PRESERVED',
       'Cleaning flags do not delete suppliers.',
       (SELECT count(DISTINCT btrim(supplier_id))::text FROM landing.award_line),
       (SELECT count(*)::text FROM proc.supplier)
UNION ALL
SELECT 'CLEAN_PROJECTS_PRESERVED',
       'Cleaning flags do not delete projects.',
       (SELECT count(DISTINCT btrim(project_id))::text FROM landing.award_line),
       (SELECT count(*)::text FROM proc.project)
UNION ALL
SELECT 'CLEAN_PUBLISHED_AMOUNT_PRESERVED',
       'Published award values are not overwritten by cleaning.',
       (SELECT sum(amount_usd::numeric)::numeric(30,6)::text FROM landing.award_line),
       (SELECT sum(share_usd)::numeric(30,6)::text FROM proc.award)
UNION ALL
SELECT 'CLEAN_UNIT_ERROR_FLAGS',
       'Two manually reviewed unit-error contracts are flagged.',
       '2',
       (SELECT count(DISTINCT contract_no)::text FROM proc.contract_flag WHERE flag = 'UNIT_ERROR')
UNION ALL
SELECT 'CLEAN_NO_NEGATIVE_AMOUNTS',
       'No normalized award has a negative amount.',
       '0',
       (SELECT count(*)::text FROM proc.award WHERE share_usd < 0)
UNION ALL
SELECT 'CLEAN_NO_ORPHAN_AWARDS',
       'All awards reference existing contracts and suppliers.',
       '0',
       (SELECT count(*)::text
          FROM proc.award a
          LEFT JOIN proc.contract c USING (contract_no)
          LEFT JOIN proc.supplier s USING (supplier_id)
         WHERE c.contract_no IS NULL OR s.supplier_id IS NULL);

DO $$
DECLARE failed_count integer;
BEGIN
    SELECT count(*) INTO failed_count
    FROM ctl.reconcile
    WHERE check_id LIKE 'CLEAN_%' AND NOT ok;
    IF failed_count > 0 THEN
        RAISE EXCEPTION 'Stage 5 reconciliation failed: % check(s). Inspect ctl.reconcile.', failed_count;
    END IF;
END $$;

SELECT check_id, expected, actual, ok
FROM ctl.reconcile
WHERE check_id LIKE 'CLEAN_%'
ORDER BY check_id;
