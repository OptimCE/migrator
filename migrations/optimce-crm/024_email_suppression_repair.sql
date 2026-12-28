-- Migration: 2026-12-16 — repair email_suppression.
-- Ported from crm-backend/database_script/2026-12-16_email_suppression_repair.sql, without
-- its BEGIN/COMMIT: the runner wraps this file and its schema_version row in one transaction.
--
-- Data only, no schema change. Undoes two defects of notification-dispatch:
--
--   1. Wrong reason. Brevo's unsubscribedViaMA and unsubscribedViaEmail were stored as
--      1 HARD_BOUNCE. They become 3 UNSUBSCRIBED; the address stays blocked.
--
--   2. Valid addresses blocked. Any `invalid_parameter` answer to a send blocked the
--      recipient, even when the sender or the replyTo was at fault. The row does not keep
--      the code, so all the rows written at send time by the Brevo transport are removed.
--      An address Brevo really blocks comes back by itself: the worker's first pass after a
--      start reads Brevo's whole list.
--
-- Run this BEFORE the fixed notification-dispatch image starts, or restart that worker
-- afterwards: later passes only read the last day.
--
-- Idempotent: safe to re-run, and a no-op where the upstream script was applied by hand.

-- `detail` is "brevo blockedContacts: {'code': 'unsubscribedViaMA', ...}".
UPDATE email_suppression
SET reason = 3
WHERE
    reason = 1
    AND detail LIKE 'brevo blockedContacts: %'
    AND detail LIKE '%''code'': ''unsubscribedVia%';

-- `detail` is "[permanent] brevo 400: <message>".
DELETE FROM email_suppression
WHERE
    reason = 1
    AND detail LIKE '[permanent] brevo %';
