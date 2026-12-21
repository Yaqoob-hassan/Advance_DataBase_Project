# Functional dependencies and normalisation rationale

This document follows the World Bank Contract Awards project proposal and its measured dependency tests. The relational schema is designed around the source grain: one row represents one supplier participating in one contract.

## Dependencies supported by the proposal's tests

| Determinant | Dependent | Design consequence |
|---|---|---|
| `contract_no` | `project_id`, `method`, `signed_on` | Store these contract-level facts once in `proc.contract`. |
| `signed_on` | `fiscal_year` | Generate `fiscal_year` from the signing date; do not accept a separately editable year. |
| `borrower` | `region` | Store region once in `proc.economy`, referenced by the contract's borrower. |
| `project_id` | `region` | A useful observed dependency, but borrower and project-name dependencies had exceptions; do not use it to determine borrower. |

## Dependencies that failed and must not be assumed

| Assumed dependency | Why it failed | Design consequence |
|---|---|---|
| `contract_no -> supplier_id` | Joint ventures can have multiple suppliers for one contract. | `proc.award` uses composite primary key `(contract_no, supplier_id)`. |
| `contract_no -> amount_usd` | Each supplier's share is a separate source row. | Store `share_usd` on `proc.award`, not `proc.contract`. |
| `project_id -> borrower` | Some projects occur under more than one borrower grouping. | Store borrower on `proc.contract`. |
| `project_id -> project_name` | Published names vary for some project IDs. | `proc.project` stores one canonical name; source variants remain traceable in the immutable landing data. |
| `supplier_id -> supplier name` | Supplier IDs have multiple published spellings. | `proc.supplier` stores the chosen canonical name; `proc.supplier_spelling` retains variants. |
| `supplier_id -> supplier economy` | Some suppliers appear under more than one economy. | Store registration economy on each `proc.award`. |

## Normalisation

- **1NF:** Multi-valued global-practice strings are decomposed into one row per project/practice in `proc.project_practice`. `position` preserves the lead-practice ordering.
- **2NF:** Contract-level attributes are stored in `proc.contract`; supplier participation and its amount/economy are stored in `proc.award`, whose key is `(contract_no, supplier_id)`.
- **3NF:** Project, supplier, economy, region, procurement category, procurement method, and practice labels are represented as separate relations. Region is dependent on economy, not repeated on every contract.
- **BCNF where practical:** Reference and associative relations use candidate keys. Historical spelling variants are retained in a separate relation rather than being mixed into canonical entity rows.

## Table count clarification

The proposal's narrative calls the normalised model “14 tables”, while its ER figure visibly includes additional operational support relations. This implementation makes that distinction explicit: **14 normalized business/reference tables** plus **3 support tables** (`project_limit`, `contract_flag`, `flag_type`) = **17 tables** in `proc`. The 14 business/reference tables are `region`, `economy`, `category`, `method`, `practice`, `practice_label`, `project`, `project_practice`, `contract`, `supplier`, `supplier_spelling`, `award`, `review_case`, and `award_version`.

## Source-identifier datatype note

`Supplier ID` is stored as `text`, not an integer. Inspection of the supplied CSV found numeric-looking IDs as well as 16-character hexadecimal/alphanumeric IDs used for masked individual suppliers. A numeric type would reject or alter valid source identifiers.
