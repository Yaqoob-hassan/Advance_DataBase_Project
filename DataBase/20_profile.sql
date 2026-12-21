TRUNCATE ctl.profile;

INSERT INTO ctl.profile (check_id, what, found)
SELECT 'P05',
       'Repeated nonblank contract and supplier pairs (rows beyond the first)',
       COALESCE(SUM(pair_count - 1), 0)::bigint
FROM (
    SELECT COUNT(*) AS pair_count
    FROM landing.award_line
    WHERE NULLIF(btrim(contract_no), '') IS NOT NULL
      AND NULLIF(btrim(supplier_id), '') IS NOT NULL
    GROUP BY btrim(contract_no), btrim(supplier_id)
    HAVING COUNT(*) > 1
) AS repeated_pairs
UNION ALL
SELECT 'P07', 'Nonblank signing dates not in MM/DD/YYYY text format', COUNT(*)::bigint
FROM landing.award_line
WHERE NULLIF(btrim(signed_on), '') IS NOT NULL
  AND btrim(signed_on) !~ '^[0-9]{2}/[0-9]{2}/[0-9]{4}$'
UNION ALL
SELECT 'P16', 'Lines without a borrower code (blank or whitespace)', COUNT(*)::bigint
FROM landing.award_line
WHERE NULLIF(btrim(borrower_code), '') IS NULL
UNION ALL
SELECT 'P17', 'Lines with borrower code NA', COUNT(*)::bigint
FROM landing.award_line
WHERE btrim(borrower_code) = 'NA'
UNION ALL
SELECT 'P18', 'Supplier economy missing, blank, or literal null', COUNT(*)::bigint
FROM landing.award_line
WHERE NULLIF(btrim(supplier_economy), '') IS NULL
   OR lower(btrim(supplier_economy)) = 'null'
UNION ALL
SELECT 'P20', 'Lines without a global practice (blank or whitespace)', COUNT(*)::bigint
FROM landing.award_line
WHERE NULLIF(btrim(practice), '') IS NULL
UNION ALL
SELECT 'P22', 'Method contains two or more consecutive spaces', COUNT(*)::bigint
FROM landing.award_line
WHERE method LIKE '%  %';

SELECT check_id, what, found
FROM ctl.profile
ORDER BY check_id;
