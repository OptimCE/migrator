-- ============================================================================
-- Migration: 2026-12-24 — what the worker must audit in the core, kept with the
-- change it describes.
-- source: administrative-document/scripts/sql/migrations/0008_audit_outbox.sql
-- Adapted for this runner: BEGIN/COMMIT and the schema_version INSERT removed
-- (migrator.py wraps the file in its transaction and writes the version row
-- from the manifest). Nothing else differs.
--
-- The core's audit_log is written after the local commit. A crash between the
-- two lost the line. It now waits here, in the transaction of the change, until
-- it is in the core (shared/audit_outbox.py).
--
-- The same crash left the core untold of an event's badges until the daily job:
-- processed_event keeps the procedures it is yet to be told of
-- (worker/core_events.py). It also keeps which correction an event was the last
-- of, so that the core is told of a meter moved between two operations once
-- both are corrected (engine/routing.py). An older annexe ignores both columns.
--
-- Runs as the annexe's own role (database.config: the URL of
-- OPTIMCE_ADMINISTRATIVE_DOCUMENT_DATABASE_URL, administrative_document_svc in the
-- compose deployment): audit_outbox then belongs to that role, which is all the
-- right the annexe has on it, and only processed_event's owner may add its columns.
--
-- Needs, in crm_db, migration 28 of the optimce-crm set (audit_log.idempotency_key)
-- before the images that write it start: the optimce-crm set runs first.
-- Every event of the new annexe writes processed_event's two columns: start its
-- images only after this migration. Idempotent; nothing to convert.
-- ============================================================================

CREATE TABLE IF NOT EXISTS audit_outbox (
    id              BIGSERIAL    PRIMARY KEY,
    id_community    INTEGER      NOT NULL,
    idempotency_key VARCHAR(128) NOT NULL,
    action          VARCHAR(128) NOT NULL,
    entity_type     VARCHAR(64)  NOT NULL,
    entity_id       VARCHAR(64)  NOT NULL,
    payload_json    JSONB        NOT NULL DEFAULT '{}'::jsonb,
    occurred_at     TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    CONSTRAINT uq_audit_outbox_key UNIQUE (idempotency_key)
);

ALTER TABLE processed_event ADD COLUMN IF NOT EXISTS to_sync INTEGER[];
ALTER TABLE processed_event ADD COLUMN IF NOT EXISTS ends_correction VARCHAR(128);

CREATE INDEX IF NOT EXISTS ix_processed_event_correction
    ON processed_event (id_community, ends_correction)
    WHERE ends_correction IS NOT NULL;
