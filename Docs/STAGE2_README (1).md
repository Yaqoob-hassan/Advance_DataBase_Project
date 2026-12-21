# World Bank Contract Awards — Stage 2: Relational Schema Design

This is the **second 10% stage**, intended to be added to the Stage 1 project folder. It creates the normalized operational model in PostgreSQL 16 and documents the ER relationships and functional-dependency decisions.

## Folder placement

Copy the contents into the existing Stage 1 project root, keeping the same folder names:

```text
wb_awards_project/
├── Makefile
├── README.md                 # Stage 1 guide (keep it)
├── raw/
│   └── contract_awards_in_investment_project_financing_since_fy_2020_12-15-2026.csv
├── db/
│   ├── 00_setup.sql          # Stage 1 (keep)
│   ├── 10_landing.sql        # Stage 1 (keep)
│   ├── 20_profile.sql        # Stage 1 (keep)
│   ├── count_csv.py          # Stage 1 (keep)
│   ├── load_csv.py           # Stage 1 (keep)
│   └── 30_relational_schema.sql  # Stage 2 (new)
└── docs/
    ├── ERD.mmd              # Stage 2 Mermaid ER diagram source
    ├── ERD.png              # Stage 2 rendered diagram
    └── functional_dependencies.md
```

Do not replace the Stage 1 scripts. Add `30_relational_schema.sql` under `db/` and the documentation under `docs/`.

## Apply Stage 2

Run this from the project root, after Stage 1 has created and loaded the database:

```bash
psql -X -v ON_ERROR_STOP=1 -d wb_awards -f db/30_relational_schema.sql
```

Or use the new Makefile target if you merge the provided Makefile update:

```bash
make schema
```

The schema script is additive (`CREATE ... IF NOT EXISTS`) and does not drop Stage 1 data. It does not populate the normalized tables yet; loading and transformation from `landing.award_line` is Stage 4/5.

## Diagram

- `docs/ERD.png` is the ready-to-view diagram.
- `docs/ERD.mmd` is the editable Mermaid source. GitHub and Mermaid-compatible Markdown previews can render it.

## Model summary

- 14 normalized business/reference relations plus 3 supporting relations = 17 tables in `proc`.
- The award grain is one supplier on one contract; therefore `proc.award` has composite primary key `(contract_no, supplier_id)`.
- Supplier registration economy is attached to an award, not permanently to a supplier.
- Borrower economy is attached to a contract, not assumed from project ID.
- `fiscal_year` is generated from `signed_on` using the July–June fiscal-year rule.
- `insight.award_fact` is intentionally deferred to the later analytical/denormalisation stage.

## Validation status

The DDL was reviewed for PostgreSQL syntax and relationship consistency, but **it has not been executed against a live PostgreSQL 16 server in this environment** because `psql` is not installed here. Apply it to your local database and share any error output for correction before moving to ETL.
