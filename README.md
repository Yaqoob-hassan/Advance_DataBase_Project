# World Bank Contract Awards — Database Management System

A comprehensive PostgreSQL database project focused on the analysis, management, cleaning, normalization, and performance optimization of World Bank contract award data.

This project transforms raw procurement records into a structured relational database and provides analytical queries, automated data management, access control, transaction management, and database backup and recovery capabilities.

---

## Project Overview

The project uses the **World Bank Contract Awards in Investment Project Financing** dataset to demonstrate practical database management concepts through a complete database development workflow.

It covers the complete lifecycle of a relational database system, from raw data ingestion and profiling to advanced SQL analytics, performance engineering, database security, and disaster recovery.

### Project Objectives

- Import and manage large-scale procurement datasets.
- Perform data profiling, validation, cleaning, and reconciliation.
- Design a normalized relational database.
- Establish primary keys, foreign keys, constraints, and relationships.
- Develop advanced SQL queries for procurement analysis.
- Implement views, materialized views, indexes, and query optimization.
- Automate database operations using triggers and stored procedures.
- Demonstrate transaction management and concurrency control.
- Implement role-based access control and database security.
- Develop backup, verification, and recovery procedures.

---

## Technology Stack

| Technology | Purpose |
|---|---|
| PostgreSQL | Relational database management |
| SQL | Database design, querying, and administration |
| Python | CSV processing and data loading utilities |
| Bash | Backup and recovery automation |
| Git & GitHub | Version control and project management |
| Graphviz | Database and workflow diagrams |
| Mermaid | Editable architecture and process diagrams |
| Visual Studio Code | Development environment |

---

## Dataset Information

**Dataset:** World Bank Contract Awards in Investment Project Financing

The project was designed around the following source dataset statistics:

| Attribute | Value |
|---|---:|
| Original records | 302,567 |
| Original columns | 21 |
| Distinct contracts | 289,955 |
| Distinct suppliers | 193,750 |
| Distinct projects | 3,190 |
| Regions | 8 |
| Procurement categories | 4 |
| Procurement methods | 18 |

**Important:** These figures describe the source dataset and should be treated as expected reference values until verified against the actual CSV file and completed database load.

The original CSV file is not necessarily included in this repository. Place it in the `raw/` directory before executing the data-loading workflow.

---

## Project Structure

```text
wb_awards_project/
│
├── README.md
├── Makefile
│
├── raw/
│   └── contract_awards_in_investment_project_financing_since_fy_2020_12-15-2026.csv
│
├── db/
│   ├── 00_setup.sql
│   ├── 10_landing.sql
│   ├── 20_profile.sql
│   ├── 30_relational_schema.sql
│   ├── 40_validate_schema.sql
│   ├── 50_etl_normalize.sql
│   ├── 51_reconcile_etl.sql
│   ├── 52_cleaning_rules.sql
│   ├── 53_reconcile_cleaning.sql
│   ├── 70_questions.sql
│   ├── 71_performance_engineering.sql
│   ├── 72_performance_benchmarks.sql
│   ├── 73_triggers_routines.sql
│   ├── 74_part8_tests.sql
│   ├── 75_security_roles.sql
│   ├── 76_transaction_isolation_lab.sql
│   ├── 77_security_tests.sql
│   └── 78_recovery_validation.sql
│
├── docs/
│   ├── ERD.png
│   ├── ETL_FLOW.png
│   ├── CLEANING_FLOW.png
│   ├── ADVANCED_SQL_FLOW.png
│   ├── PERFORMANCE_FLOW.png
│   ├── TRANSACTION_CONCURRENCY_FLOW.png
│   ├── SECURITY_RBAC_FLOW.png
│   ├── BACKUP_RECOVERY_FLOW.png
│   └── [Additional documentation and diagram sources]
│
├── scripts/
│   ├── backup_database.sh
│   ├── restore_database.sh
│   └── verify_backup.sh
│
└── backups/
    └── [Generated database backups]
```

---

## Project Modules

The project is divided into ten major parts.

### Part 1 — Database Foundation and Data Profiling

- Database initialization.
- Raw data ingestion.
- Dataset profiling.
- Column and data-type analysis.
- Initial data quality assessment.

### Part 2 — Relational Database Design and Normalization

- Entity identification.
- Relational schema design.
- Primary and foreign keys.
- Functional dependencies.
- Database normalization.
- Entity Relationship Diagram (ERD).

### Part 3 — Schema and Relationship Validation

- Table structure validation.
- Referential integrity checks.
- Constraint validation.
- Relationship verification.
- Database design consistency.

### Part 4 — ETL and Data Loading

- Extract, Transform, Load (ETL) implementation.
- Staging and landing data.
- Data transformation.
- Entity mapping.
- Normalized data loading.
- ETL reconciliation.

### Part 5 — Data Cleaning and Reconciliation

- Data quality rules.
- Duplicate identification.
- Supplier and project data standardization.
- Financial data validation.
- Suspicious record identification.
- Cleaning reconciliation.

### Part 6 — Advanced SQL Queries

Demonstrates advanced PostgreSQL querying techniques, including:

- Common Table Expressions (CTEs).
- Recursive CTEs.
- Window functions.
- Aggregate functions.
- GROUPING SETS and ROLLUP.
- Set operations.
- Supplier and procurement analysis.
- Competition and joint venture analysis.

### Part 7 — Views, Indexing and Performance Optimization

- Standard SQL views.
- Materialized views.
- B-tree indexes.
- Composite indexes.
- Partial indexes.
- GIN indexes.
- Partitioned analytical tables.
- EXPLAIN ANALYZE.
- Query performance benchmarking.

### Part 8 — Triggers, Stored Procedures and Concurrency Control

- Database triggers.
- Audit history.
- Stored procedures.
- Database functions.
- Transaction management.
- Row-level locking.
- SELECT FOR UPDATE.
- Concurrent transaction handling.

### Part 9 — Database Security and Transaction Isolation

- Role-Based Access Control (RBAC).
- Database roles and permissions.
- Least-privilege access.
- Read-only and analyst roles.
- Reviewer and editor permissions.
- READ COMMITTED.
- REPEATABLE READ.
- SERIALIZABLE isolation levels.
- Security validation.

### Part 10 — Backup, Recovery and Disaster Recovery

- PostgreSQL logical backups.
- Custom-format database dumps.
- Backup integrity verification.
- SHA-256 checksums.
- Database restoration.
- Restore testing.
- Recovery validation.
- Recovery Point Objective (RPO).
- Recovery Time Objective (RTO).

---

## Database Architecture

The database follows a relational design that separates procurement entities and their relationships.

The primary schema is:

```text
proc
│
├── region
├── economy
├── category
├── method
├── practice
├── practice_label
│
├── project
├── project_practice
├── contract
├── supplier
├── supplier_spelling
│
├── award
├── review_case
├── flag_type
├── contract_flag
├── project_limit
└── award_version
```

An additional `insight` schema contains analytical views, materialized views, and derived analytical tables.

The design separates source data, normalized operational data, and analytical structures to support data integrity and efficient analysis.

---

## Installation and Setup

### Prerequisites

Install the following:

- PostgreSQL
- PostgreSQL command-line utilities (`psql`, `pg_dump`, `pg_restore`)
- Python 3
- Git
- Visual Studio Code
- Bash environment for backup and recovery scripts

### 1. Clone the Repository

```bash
git clone https://github.com/YOUR-USERNAME/YOUR-REPOSITORY.git
```

Navigate into the project:

```bash
cd YOUR-REPOSITORY
```

### 2. Add the Dataset

Place the original World Bank CSV file inside:

```text
raw/
```

Keep the original filename unchanged unless the loading scripts are updated accordingly.

### 3. Configure PostgreSQL

Make sure your PostgreSQL server is running and your database credentials are configured.

Review the database connection settings in the Makefile and relevant scripts before execution.

### 4. Initialize the Database

```bash
make database
```

**Warning:** This command drops and recreates the project database. Do not execute it if you need to preserve existing database data.

### 5. Execute the Project Modules

Run the following commands in the intended sequence:

```bash
make cleaning
make queries
make performance
make benchmark
make routines
make part8-test
make security
make security-test
make isolation-lab
```

The exact target definitions and prerequisites are documented in the Makefile and individual stage README files.

---

## Backup and Recovery

The project includes shell scripts for database backup and restoration.

Create a backup:

```bash
make backup
```

Verify a backup:

```bash
make verify-backup DUMP=backups/your_backup_filename.dump
```

Restore into a separate test database:

```bash
make restore-drill DUMP=backups/your_backup_filename.dump TARGET_DB=wb_awards_restore_test
```

Validate the restored database:

```bash
psql -X -v ON_ERROR_STOP=1 -d wb_awards_restore_test -f db/78_recovery_validation.sql
```

Always test recovery using a separate database instead of overwriting your original working database.

---

## Key Database Concepts Demonstrated

| Concept | Implementation |
|---|---|
| Database normalization | Relational schema design |
| Referential integrity | Primary and foreign key constraints |
| ETL | Data extraction and transformation |
| Data quality | Cleaning and reconciliation rules |
| Advanced SQL | CTEs and window functions |
| Indexing | B-tree, composite, partial and GIN |
| Partitioning | Analytical table partitioning |
| Automation | Triggers and stored procedures |
| Auditability | Award version history |
| Concurrency | Row-level locking |
| Security | Role-Based Access Control |
| Isolation | PostgreSQL transaction isolation |
| Disaster recovery | Logical backup and restore |

---

## Project Status and Validation

The project has been organized into ten development modules.

The SQL scripts, backup utilities, and diagrams should be executed and validated against the target PostgreSQL environment before treating the project as fully operational.

Performance results, data reconciliation totals, and successful recovery results should be reported only after actual execution.

---

## Future Improvements

Potential extensions include:

- Continuous Write-Ahead Logging (WAL) archiving.
- Point-in-Time Recovery (PITR).
- Automated scheduled backups.
- PostgreSQL replication.
- More advanced procurement dashboards.
- Additional data quality monitoring.
- Automated database testing.
- Query performance monitoring.

---

## Academic Project

**Project:** World Bank Contract Awards Database Management System  
**Domain:** Database Management Systems (DBMS)  
**Database:** PostgreSQL  
**Focus:** Relational Database Design, ETL, Advanced SQL, Performance Optimization, Security and Recovery

This project demonstrates the application of database management concepts to a real-world procurement dataset through a structured, end-to-end implementation.

---

**Note:** This repository is intended for educational and academic purposes. Always validate database operations against your own PostgreSQL environment before using the system with important data.
