-- Migration: 2026-12-24 — audit_log: a key that makes a retried entry harmless.
-- Ported from crm-backend/database_script/2026-12-24_audit_log_idempotency_key.sql, without
-- its BEGIN/COMMIT: the runner wraps this file and its schema_version row in one transaction.
--
-- An annexe commits in its own database first, then writes its audit entry here. A
-- crash in between loses the entry, and a blind retry would write it twice. It can
-- now keep the entry until it lands, and insert it with a key:
--
--   INSERT INTO audit_log (..., idempotency_key) VALUES (..., :key)
--   ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING
--
-- The WHERE is needed: the index is partial, and Postgres picks it only when the
-- predicate is repeated. NULL (every writer that gives no key, crm-backend
-- included) never conflicts.
--
-- No screen and no export shows the column.
--
-- The grants do not change. ON CONFLICT reads the column, so it needs SELECT on it
-- besides INSERT; every annexe role already has SELECT on all of crm_db
-- (postgres/provision/30-crm-grants.sql, and its default privileges).
--
-- Apply it before the administrative-document images that give a key (its outbox,
-- migration 8 of the administrative-document set). crm-backend and its export worker
-- run the same with or without it: their entity leaves the column out, so their
-- INSERT never names it.
--
-- database_script/init.sql carries the same objects. Idempotent: safe to re-run.
--
-- `SET LOCAL lock_timeout`: ADD COLUMN takes ACCESS EXCLUSIVE on audit_log, and the
-- index build a SHARE lock that holds every audit write until it ends. With the
-- default of 0 an open transaction there makes this wait forever, and every later
-- write queues behind it. LOCAL, so it dies with the runner's transaction. Added here:
-- the upstream script has none.

SET LOCAL lock_timeout = '5s';

ALTER TABLE audit_log ADD COLUMN IF NOT EXISTS idempotency_key VARCHAR(128);

CREATE UNIQUE INDEX IF NOT EXISTS uq_audit_log_idempotency_key
    ON audit_log (idempotency_key) WHERE idempotency_key IS NOT NULL;
