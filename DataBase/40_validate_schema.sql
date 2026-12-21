-- Stage 3: verify that the Stage 2 relational schema was created as designed.
-- Run after db/30_relational_schema.sql. PostgreSQL 15/16.

CREATE TABLE IF NOT EXISTS ctl.schema_validation (
    check_id text PRIMARY KEY,
    expected text NOT NULL,
    actual text NOT NULL,
    passed boolean NOT NULL,
    details text NOT NULL,
    checked_at timestamptz NOT NULL DEFAULT now()
);

TRUNCATE TABLE ctl.schema_validation;

WITH expected_tables(table_name) AS (
    VALUES
      ('region'), ('economy'), ('category'), ('method'), ('practice'),
      ('practice_label'), ('project'), ('project_practice'), ('contract'),
      ('supplier'), ('supplier_spelling'), ('award'), ('review_case'),
      ('flag_type'), ('contract_flag'), ('project_limit'), ('award_version')
), checks AS (
    SELECT 'T01_TABLES'::text AS check_id,
           '17 tables in schema proc'::text AS expected,
           count(*)::text || ' tables found' AS actual,
           count(*) = 17 AS passed,
           'Checks the complete 17-table model.'::text AS details
    FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
    WHERE n.nspname='proc' AND c.relkind='r'
    UNION ALL
    SELECT 'T02_REQUIRED_TABLES', 'All 17 named tables exist',
           count(*)::text || ' of 17 found', count(*)=17,
           'Checks exact table names, not only the total.'
    FROM expected_tables e
    WHERE EXISTS (
      SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
      WHERE n.nspname='proc' AND c.relkind='r' AND c.relname=e.table_name
    )
    UNION ALL
    SELECT 'T03_PRIMARY_KEYS', '17 primary keys',
           count(*)::text || ' primary keys found', count(*)=17,
           'Every operational/reference/support table must have a primary key.'
    FROM pg_constraint con JOIN pg_class c ON c.oid=con.conrelid
    JOIN pg_namespace n ON n.oid=c.relnamespace
    WHERE n.nspname='proc' AND con.contype='p'
    UNION ALL
    SELECT 'T04_FOREIGN_KEYS', '18 foreign keys',
           count(*)::text || ' foreign keys found', count(*)=18,
           'Checks the declared relationship count in the relational model.'
    FROM pg_constraint con JOIN pg_class c ON c.oid=con.conrelid
    JOIN pg_namespace n ON n.oid=c.relnamespace
    WHERE n.nspname='proc' AND con.contype='f'
    UNION ALL
    SELECT 'T05_AWARD_COMPOSITE_KEY', '(contract_no, supplier_id)',
           COALESCE((SELECT string_agg(a.attname, ', ' ORDER BY k.ord)
             FROM pg_constraint con
             CROSS JOIN LATERAL unnest(con.conkey) WITH ORDINALITY AS k(attnum,ord)
             JOIN pg_attribute a ON a.attrelid=con.conrelid AND a.attnum=k.attnum
             WHERE con.conrelid='proc.award'::regclass AND con.contype='p'), 'MISSING'),
           (SELECT array_agg(a.attname ORDER BY k.ord)=ARRAY['contract_no','supplier_id']::name[]
             FROM pg_constraint con
             CROSS JOIN LATERAL unnest(con.conkey) WITH ORDINALITY AS k(attnum,ord)
             JOIN pg_attribute a ON a.attrelid=con.conrelid AND a.attnum=k.attnum
             WHERE con.conrelid='proc.award'::regclass AND con.contype='p'),
           'The award grain is one supplier participation in one contract.'
    UNION ALL
    SELECT 'T06_SUPPLIER_ID_TYPE', 'text',
           (SELECT format_type(a.atttypid,a.atttypmod) FROM pg_attribute a
             WHERE a.attrelid='proc.supplier'::regclass AND a.attname='supplier_id' AND NOT a.attisdropped),
           (SELECT a.atttypid='text'::regtype FROM pg_attribute a
             WHERE a.attrelid='proc.supplier'::regclass AND a.attname='supplier_id' AND NOT a.attisdropped),
           'Supplier IDs are stored as text to preserve alphanumeric identifiers.'
    UNION ALL
    SELECT 'T07_GENERATED_FY', 'generated stored column',
           COALESCE((SELECT CASE a.attgenerated WHEN 's' THEN 'generated stored' WHEN '' THEN 'not generated' ELSE a.attgenerated::text END
             FROM pg_attribute a WHERE a.attrelid='proc.contract'::regclass AND a.attname='fiscal_year' AND NOT a.attisdropped), 'MISSING'),
           EXISTS (SELECT 1 FROM pg_attribute a WHERE a.attrelid='proc.contract'::regclass AND a.attname='fiscal_year' AND a.attgenerated='s' AND NOT a.attisdropped),
           'Fiscal year is derived from signing date rather than manually entered.'
    UNION ALL
    SELECT 'T08_EXPLICIT_INDEXES', '10 named performance indexes',
           count(*)::text || ' named indexes found', count(*)=10,
           'Checks the ten explicit indexes created by Stage 2 (primary-key indexes excluded).'
    FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
    WHERE n.nspname='proc' AND c.relkind='i' AND c.relname IN (
      'ix_contract_project','ix_contract_borrower_fy','ix_contract_method',
      'ix_contract_category','ix_award_supplier','ix_award_economy',
      'ix_project_practice_practice','ix_contract_words',
      'ix_review_case_status_priority','ix_contract_flag_flag'
    )
)
INSERT INTO ctl.schema_validation(check_id,expected,actual,passed,details)
SELECT check_id,expected,COALESCE(actual,'NULL'),COALESCE(passed,false),details FROM checks;

DO $$
DECLARE failed_count integer;
BEGIN
  SELECT count(*) INTO failed_count FROM ctl.schema_validation WHERE NOT passed;
  IF failed_count > 0 THEN
    RAISE EXCEPTION 'Stage 3 schema validation failed: % check(s). Inspect ctl.schema_validation.', failed_count;
  END IF;
END $$;

-- Human-readable validation summary.
SELECT check_id, expected, actual, passed, details
FROM ctl.schema_validation
ORDER BY check_id;
