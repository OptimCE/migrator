-- Migration: 2026-12-24 — regulatory_link_status: several stays of one subject in one procedure.
-- Ported from crm-backend/database_script/2026-12-24_regulatory_episode_no.sql, without
-- its BEGIN/COMMIT: the runner wraps this file and its schema_version row in one transaction.
--
-- 1. THE NUMBER OF THE STAY
--
-- A procedure of the administrative annexe may hold two entries of a meter in the
-- same operation (in, out, in). With one row per procedure and subject, only one
-- of the stays could be shown, and the days of a finished one were lost.
--
--   episode_no  the number of the stay in its procedure, from 1. Rows written
--               before this migration are stay 1; a key (subject_type 2) is always 1.
--
-- uq_regulatory_link_episode becomes
-- UNIQUE (id_dossier_origin, subject_type, subject_ref, episode_no).
-- ex_regulatory_link_one_operation does not change: it compares rows whatever
-- their procedure, so two stays of one procedure may not overlap either.
--
-- The grants do not change: the annexe's role has INSERT on the table and UPDATE
-- on the four effect columns. It sets episode_no when it opens the episode and
-- never moves it. postgres/provision/30-crm-grants.sql needs no new line.
--
-- 2. THE ALIGNMENT KEEPS TO THE STAY
--
-- align_meter_data_with_regulatory (migration 19) turned every later waiting row
-- of the meter in the operation active when the episode had no valid_to, across
-- the days out: in from D1 with an exit still in a draft, the record of the
-- comeback on D3 became active, and billing and live data read it as such. It
-- now keeps to the rows that follow one another without a day out of the
-- operation, from the first that reaches valid_from. Its trigger and its rights
-- do not change. CREATE OR REPLACE keeps the function's owner (crm_svc, which
-- this runner connects as) and its SECURITY DEFINER.
--
-- ORDER. Stop administrative-document (API and worker) BEFORE this migration
-- runs, and start its new images after it. The older annexe upserts with
-- ON CONFLICT (id_dossier_origin, subject_type, subject_ref), which no longer
-- matches a constraint: each of its writes would fail. crm-backend goes before or
-- after, as it likes: none of its versions reads episode_no.
--
-- Rollback, while no row has episode_no > 1: put the three-column key back
-- (DROP CONSTRAINT uq_regulatory_link_episode, ADD it on the three columns); the
-- column and the function may stay, an older annexe ignores both.
--
-- database_script/init.sql carries the same objects. Idempotent: safe to re-run.
--
-- `SET LOCAL lock_timeout`: ADD COLUMN and ADD CONSTRAINT take ACCESS EXCLUSIVE on
-- regulatory_link_status. With the default of 0 an open transaction there makes this
-- wait forever, and every later read queues behind it. LOCAL, so it dies with the
-- runner's transaction. Added here: the upstream script has none.

SET LOCAL lock_timeout = '5s';

ALTER TABLE regulatory_link_status
    ADD COLUMN IF NOT EXISTS episode_no SMALLINT NOT NULL DEFAULT 1;

ALTER TABLE regulatory_link_status
    DROP CONSTRAINT IF EXISTS ck_regulatory_link_episode_no,
    ADD CONSTRAINT ck_regulatory_link_episode_no CHECK (episode_no >= 1),
    DROP CONSTRAINT IF EXISTS uq_regulatory_link_episode,
    ADD CONSTRAINT uq_regulatory_link_episode UNIQUE (id_dossier_origin, subject_type, subject_ref, episode_no);

CREATE OR REPLACE FUNCTION align_meter_data_with_regulatory() RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
    r        RECORD;
    v_target INT;
    v_next   DATE;  -- the day the next row of the same stay starts on
BEGIN
    FOR r IN
        SELECT id, start_date, end_date, status
          FROM meter_data
         WHERE id_community = NEW.id_community
           AND id_sharing_operation = NEW.id_sharing_operation
           AND ean = NEW.subject_ref
           AND (end_date IS NULL OR end_date >= NEW.valid_from)
           AND (NEW.valid_to IS NULL OR start_date <= NEW.valid_to)
         ORDER BY start_date
         FOR UPDATE
    LOOP
        EXIT WHEN r.start_date <> v_next;  -- out in between: another stay (never on the first row, v_next is NULL)
        v_next := r.end_date + 1;
        CONTINUE WHEN r.status NOT IN (3, 4);
        v_target := r.id;
        IF r.start_date < NEW.valid_from THEN
            v_target := meter_data_split(r.id, NEW.valid_from);
        END IF;
        IF NEW.valid_to IS NOT NULL AND (r.end_date IS NULL OR r.end_date > NEW.valid_to) THEN
            PERFORM meter_data_split(v_target, NEW.valid_to + 1);
        END IF;
        UPDATE meter_data SET status = 1 WHERE id = v_target;
    END LOOP;
    RETURN NULL;
END;
$$;
