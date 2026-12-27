-- SPDX-License-Identifier: GPL-2.0-only
-- SQL DOOM port, 2026-12-27. See NOTICE.md for changes and original credits.
-- level_source contains only this map. Keep the existing game.* row
-- types, so rendering and collision queries never join different maps.
CREATE TABLE IF NOT EXISTS world.:"cache" (
 level_id smallint NOT NULL, LIKE pg_temp.level_source
) PARTITION BY LIST(level_id);
-- Map-local IDs repeat across levels. BSP nodes have two directed sides.
SELECT format('ALTER TABLE world.%I ADD PRIMARY KEY(level_id,id%s)', :'cache',
 CASE WHEN :'cache'='bsp_child' THEN ',side' ELSE '' END)
WHERE :'cache' IN ('vertex','edge','side','sector','thing','seg','subsector','bsp_child',
 'walls','boundaries','catalog','fx_catalog','regions','portals','object_floor','surfaces')
 AND NOT EXISTS (SELECT FROM pg_index WHERE indrelid=('world.'||:'cache')::regclass AND indisprimary)
\gexec
SELECT format('%s_%s', :'cache', :level_id) AS child \gset
CREATE TABLE world.:"child" PARTITION OF world.:"cache" FOR VALUES IN (:level_id);
INSERT INTO world.:"child" SELECT :level_id, s.* FROM pg_temp.level_source s;
SELECT format('CREATE OR REPLACE VIEW game.%I AS SELECT %s FROM world.%I WHERE level_id=(SELECT game.level_id())',
 :'cache',string_agg(quote_ident(attname),', ' ORDER BY attnum), :'cache')
FROM pg_attribute WHERE attrelid='pg_temp.level_source'::regclass AND attnum>0 AND NOT attisdropped
\gexec
DROP VIEW pg_temp.level_source;
ANALYZE world.:"child";
