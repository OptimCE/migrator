-- Migration: 2026-12-13 — a sharing operation's territory follows its type.
-- Ported from crm-backend/database_script/2026-12-13_sharing_operation_territory.sql, without
-- its BEGIN/COMMIT: the runner wraps this file and its schema_version row in one transaction.
--
-- The rule depends on the operation's type and is enforced by crm-backend, not here:
-- a building (type 1) covers one commune at most and may record its address; a CER (type 2)
-- covers one commune, or several with the legal ground that allows it (AGW of 17 March 2023,
-- art. 24); a CEC (type 3) covers any number. CER and CEC may name neighbourhoods.
--
--   * sharing_operation.id_building_address: the building of a type 1 operation. SET NULL,
--     because address rows are shared (deduplicated) and losing one must not delete it.
--   * sharing_operation.proximity_basis: 1 high-voltage substation, 2 installation across
--     communes, 3 wind turbine within 9 km of an adjacent commune.
--   * sharing_operation_municipality.districts: neighbourhood names, free text.
--
-- No CHECK ties the type to the number of communes: legacy operations that break the rule
-- must stay updatable.
--
-- crm-backend maps the three columns on its entities: run this BEFORE the crm-backend image
-- that carries them starts, or every read of a sharing operation fails.
--
-- All additive (nullable, or NOT NULL with a constant default: no table rewrite).
-- Idempotent: safe to re-run.
--
-- `SET LOCAL lock_timeout`: ADD COLUMN takes ACCESS EXCLUSIVE on both tables. With the
-- default of 0 an open transaction there makes this wait forever, and every later read
-- queues behind it. LOCAL, so it dies with the runner's transaction.

SET LOCAL lock_timeout = '5s';

ALTER TABLE sharing_operation
    ADD COLUMN IF NOT EXISTS id_building_address INT NULL
    REFERENCES address (id) ON DELETE SET NULL;

ALTER TABLE sharing_operation
    ADD COLUMN IF NOT EXISTS proximity_basis SMALLINT NULL;

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint WHERE conname = 'ck_sharing_operation_proximity_basis'
    ) THEN
        ALTER TABLE sharing_operation
            ADD CONSTRAINT ck_sharing_operation_proximity_basis
            CHECK (proximity_basis IS NULL OR proximity_basis IN (1, 2, 3));
    END IF;
END
$$;

CREATE INDEX IF NOT EXISTS idx_sharing_operation_building_address
    ON sharing_operation (id_building_address)
    WHERE id_building_address IS NOT NULL;

ALTER TABLE sharing_operation_municipality
    ADD COLUMN IF NOT EXISTS districts TEXT [] NOT NULL DEFAULT '{}';
