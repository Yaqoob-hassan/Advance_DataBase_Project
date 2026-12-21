-- Rebuilds the raw landing table. Existing landing data is dropped.
DROP TABLE IF EXISTS landing.award_line;

CREATE TABLE landing.award_line (
    source_line      bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    as_of_date       text,
    fiscal_year      text,
    region           text,
    borrower         text,
    borrower_code    text,
    project_id       text,
    project_name     text,
    practice         text,
    category         text,
    method           text,
    contract_no      text,
    description      text,
    reference_no     text,
    signed_on        text,
    supplier_id      text,
    supplier         text,
    supplier_economy text,
    supplier_code    text,
    amount_usd       text,
    review           text,
    calendar_year    text
);

-- Requires psql and: psql -v csv=path/to/file.csv -f db/10_landing.sql
\copy landing.award_line (as_of_date, fiscal_year, region, borrower, borrower_code, project_id, project_name, practice, category, method, contract_no, description, reference_no, signed_on, supplier_id, supplier, supplier_economy, supplier_code, amount_usd, review, calendar_year) FROM :'csv' WITH (FORMAT csv, HEADER true, ENCODING 'UTF8');
