-- SPDX-License-Identifier: GPL-2.0-only
-- SQL DOOM port, 2026-12-27. See NOTICE.md for changes and original credits.
CREATE SCHEMA IF NOT EXISTS world;
-- Match the lock order of live frames before replacing dependent views.
SELECT to_regclass('game.run') IS NOT NULL AS has_run \gset
\if :has_run
 LOCK TABLE game.run IN ACCESS EXCLUSIVE MODE;
\endif
-- Replace the previous single-map caches once. No game state, WAD data
-- or saves are removed. A failed migration rolls back with bootstrap.
SELECT EXISTS(SELECT FROM pg_class WHERE oid=to_regclass('game.walls') AND relkind='m') AS legacy \gset
\if :legacy
 DROP FUNCTION IF EXISTS game.visible_walls(point);
 DROP VIEW IF EXISTS game.gates,game.texture_columns,game.sizes;
 DROP MATERIALIZED VIEW IF EXISTS game.map_grid,game.sprite_bank,game.pixels,game.detail_pixels,
 game.switch_columns,game.extra_columns,game.detail_layers,game.color_pixels,game.layers,
 game.stage_grid,
 game.map_bounds,
 game.surfaces,
 game.sound_links,
 game.fx_edges,
 game.object_floor,
 game.portals,
 game.bsp_occluders,
 game.bsp_nodes,
 game.bsp_partition,
 game.bsp_tree,
 game.manual_doors,
 game.scrollers,
 game.moving_edges,
 game.triggers,
 game.exits,
 game.regions,
 game.fx_catalog,
 game.catalog,
 game.ledges,
 game.boundaries,
 game.start_pos,
 game.walls;
 DROP TABLE IF EXISTS game.stage;
\endif
CREATE TABLE IF NOT EXISTS world.levels(
 level_id smallint PRIMARY KEY CHECK(level_id BETWEEN 1 AND 36),
 code text UNIQUE NOT NULL, title text NOT NULL, compiled boolean NOT NULL DEFAULT false
);
INSERT INTO world.levels(level_id,code,title)
 SELECT DISTINCT (9*(substr(level,2,1)::int-1)+right(level,1)::int)::smallint,level,
 CASE level WHEN 'E1M1' THEN 'HANGAR' WHEN 'E1M2' THEN 'NUCLEAR PLANT' ELSE level END
 FROM wad.lump WHERE kind='map' ON CONFLICT DO NOTHING;
CREATE OR REPLACE VIEW world.supported AS SELECT * FROM world.levels WHERE level_id IN (1,2);
-- Single-player campaign. All input, clock and renderer connections see
-- the same committed map. Episode and map numbers follow from the index.
CREATE TABLE IF NOT EXISTS game.campaign (
 singleton boolean PRIMARY KEY DEFAULT true CHECK(singleton),
 level_id smallint NOT NULL REFERENCES world.levels,
 episode smallint GENERATED ALWAYS AS (1+(level_id-1)/9) STORED,
 map_number smallint GENERATED ALWAYS AS (1+(level_id-1)%9) STORED
);
INSERT INTO game.campaign(level_id) VALUES(1) ON CONFLICT DO NOTHING;
CREATE OR REPLACE FUNCTION game.level_id() RETURNS smallint LANGUAGE SQL STABLE PARALLEL SAFE AS $$
 SELECT level_id FROM game.campaign
$$;
CREATE OR REPLACE VIEW game.stage AS
 SELECT level_id,code,title FROM world.levels WHERE level_id=game.level_id();
