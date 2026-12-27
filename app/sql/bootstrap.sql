-- SPDX-License-Identifier: GPL-2.0-only
-- SQL DOOM port, 2026-12-27. See NOTICE.md for changes and original credits.
\set ON_ERROR_STOP on
\if :{?loading}
\else
 \set loading 0
\endif
BEGIN;
SET LOCAL client_min_messages=warning;
SELECT pg_advisory_xact_lock(8782401) AS locked \gset
CREATE SCHEMA IF NOT EXISTS wad;
SET LOCAL search_path=wad,public;
CREATE TABLE IF NOT EXISTS lump(idx int PRIMARY KEY, kind text, level text, name text, data bytea);
CREATE UNIQUE INDEX IF NOT EXISTS map_part ON lump(level,name) WHERE kind='map';
-- Once imported, keep using that edition for any missing assets.
WITH source AS (
 SELECT count(DISTINCT level) maps FROM lump WHERE kind='map'
)
SELECT CASE WHEN maps=9 THEN '/assets/DOOM1.WAD'
 WHEN maps=36 OR (pg_stat_file('/assets/DOOM.WAD',true)).size IS NOT NULL
 THEN '/assets/DOOM.WAD' ELSE '/assets/DOOM1.WAD' END iwad
FROM source \gset
SELECT count(DISTINCT level) IN (9,36)
  AND count(*) FILTER (WHERE kind='map')=10*count(DISTINCT level)
  AND count(DISTINCT kind) FILTER (WHERE kind IN ('map','patch','flat','sprite','graphics'))=5 AND to_regclass('wad.texture') IS NOT NULL
  AND to_regclass('wad.thing') IS NOT NULL AS ready FROM lump \gset
\if :ready
  \if :loading
  \else
  \echo WAD already imported.
  \endif
  SELECT count(*)<32 AS add_hud FROM lump WHERE kind='hud' \gset
  \if :add_hud
    \ir directory.sql
    INSERT INTO lump SELECT idx,'hud',NULL,name,pg_read_binary_file(:'iwad',pos,size)
    FROM directory WHERE (name='STBAR' OR name ~ '^STF(ST[0-4][012]|(OUCH|KILL|EVL)[0-4]|DEAD0)$') ON CONFLICT DO NOTHING;
  \endif
\else
  DO $missing$ BEGIN
    IF (pg_stat_file('/assets/DOOM.WAD',true)).size IS NULL AND
       (pg_stat_file('/assets/DOOM1.WAD',true)).size IS NULL THEN
      RAISE EXCEPTION 'Missing IWAD. Provide wad/DOOM.WAD (Ultimate) or wad/DOOM1.WAD (shareware 1.9).';
    END IF;
  END $missing$;
  \echo Importing :iwad ...
  \ir wad.sql
\endif
CREATE SCHEMA IF NOT EXISTS game;
\ir levels.sql
\ir loading.sql
-- Compile missing maps in one transaction. Other connections never see
-- the temporary selection used to build the partition views.
SELECT level_id AS active_level FROM game.campaign FOR UPDATE \gset
\set show_progress :loading
\if :loading
 SELECT game.loading(:cols,:rows,1,'LOADING GEOMETRY');
\endif
\ir build.sql
UPDATE game.campaign SET level_id=:active_level WHERE level_id<>:active_level;
COMMIT;
\if :loading
 SELECT game.loading(:cols,:rows,5,(SELECT 'ENTERING '||title FROM game.stage));
\endif
