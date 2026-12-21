# Stage 3 notes — design decisions and viva points

1. `proc.award` has a composite primary key `(contract_no, supplier_id)` because a source line represents one supplier's participation in one contract. The CSV profiling found no duplicate contract/supplier pairs.
2. `proc.contract` stores the borrower because a project can be associated with more than one borrower grouping. The proposal's dependency analysis found exceptions to project_id -> borrower.
3. `proc.award.economy_id` stores the supplier's registration economy at award level because supplier_id does not uniquely determine supplier economy in the observed data.
4. Supplier IDs are text, not integer, to preserve source identifiers exactly.
5. `proc.contract.fiscal_year` is generated from `signed_on`: July–December map to the following named fiscal year; January–June map to the same calendar year.
6. Stage 3 validates catalog metadata and declared relationships. It does not prove that future ETL values are semantically correct; Stage 4/5 must reconcile source and target counts and values.

The project proposal's schema section explains the functional dependency tests and the 1NF/2NF/3NF choices. Treat its reported figures as proposal/report figures until reproduced by the local scripts.
