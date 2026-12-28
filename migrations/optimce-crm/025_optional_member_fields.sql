-- Migration: 2026-12-17 — most fields of a member become optional.
-- Ported from crm-backend/database_script/2026-12-17_optional_member_fields.sql, without
-- its BEGIN/COMMIT: the runner wraps this file and its schema_version row in one transaction.
--
-- A manager could not record a member before holding every detail: IBAN, national
-- register number, email, both addresses, a company's VAT number and legal
-- representative. Only the core stays mandatory: type, name, status and, for an
-- individual, the first name. A missing field is now a warning on the record
-- (crm-backend, src/shared/member/completeness.ts), never a refusal.
--
--   * member.iban, member.id_home_address, member.id_billing_address
--   * individual.nrn, individual.email
--   * company.vat_number, company.id_manager
--
-- A field nobody filled in is NULL, never ''. No unique constraint covers any of
-- these columns, so several members without a value do not collide. Existing rows
-- are left alone: the completeness rule reads a blank string as missing too.
--
-- No ADD CONSTRAINT "individual has an email or ...": a rule over existing rows
-- would make every legacy row that breaks it impossible to update.
--
-- Idempotent: DROP NOT NULL on a nullable column does nothing.
--
-- Run this BEFORE the crm-backend image that carries it: that version writes NULL
-- where the previous one refused the request. The previous version runs on the new
-- schema, but answers 500 on the detail of a member that has no address.
--
-- `SET LOCAL lock_timeout`: DROP NOT NULL takes ACCESS EXCLUSIVE on the three tables,
-- for a catalogue change only. With the default of 0 an open transaction there makes
-- this wait forever, and every later read queues behind it. LOCAL, so it dies with the
-- runner's transaction. Added here: the upstream script has none.

SET LOCAL lock_timeout = '5s';

ALTER TABLE member ALTER COLUMN iban DROP NOT NULL;
ALTER TABLE member ALTER COLUMN id_home_address DROP NOT NULL;
ALTER TABLE member ALTER COLUMN id_billing_address DROP NOT NULL;

ALTER TABLE individual ALTER COLUMN nrn DROP NOT NULL;
ALTER TABLE individual ALTER COLUMN email DROP NOT NULL;

ALTER TABLE company ALTER COLUMN vat_number DROP NOT NULL;
ALTER TABLE company ALTER COLUMN id_manager DROP NOT NULL;
