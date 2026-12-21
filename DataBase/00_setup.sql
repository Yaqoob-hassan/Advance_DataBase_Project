CREATE SCHEMA IF NOT EXISTS landing;
CREATE SCHEMA IF NOT EXISTS proc;
CREATE SCHEMA IF NOT EXISTS insight;
CREATE SCHEMA IF NOT EXISTS ctl;

CREATE TABLE IF NOT EXISTS ctl.rule_log (
    rule          text PRIMARY KEY,
    problem       text,
    action        text,
    rows_affected bigint,
    why           text
);

CREATE TABLE IF NOT EXISTS ctl.reconcile (
    check_id   text PRIMARY KEY,
    statement  text,
    expected   text,
    actual     text,
    ok         boolean GENERATED ALWAYS AS (expected = actual) STORED
);

CREATE TABLE IF NOT EXISTS ctl.csv_facts (
    file        text,
    sha256      text,
    records     bigint,
    text_lines  bigint
);

CREATE TABLE IF NOT EXISTS ctl.profile (
    check_id text PRIMARY KEY,
    what     text NOT NULL,
    found    bigint NOT NULL
);
