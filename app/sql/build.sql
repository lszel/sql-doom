-- SPDX-License-Identifier: GPL-2.0-only
-- SQL DOOM port, 2026-12-27. See NOTICE.md for changes and original credits.
SET LOCAL search_path=wad,public;
UPDATE game.campaign SET level_id=(SELECT min(level_id) FROM world.supported WHERE NOT compiled)
 WHERE EXISTS (SELECT FROM world.supported WHERE NOT compiled);
SELECT level_id,code AS level,NOT compiled AS compile FROM world.supported WHERE level_id=game.level_id() \gset
\if :compile
 CREATE TEMP VIEW level_source AS SELECT * FROM wad.vertex WHERE level=:'level';
 \set cache vertex
 \ir cache.sql
 CREATE TEMP VIEW level_source AS SELECT * FROM wad.edge WHERE level=:'level';
 \set cache edge
 \ir cache.sql
 CREATE TEMP VIEW level_source AS SELECT * FROM wad.side WHERE level=:'level';
 \set cache side
 \ir cache.sql
 CREATE TEMP VIEW level_source AS SELECT * FROM wad.sector WHERE level=:'level';
 \set cache sector
 \ir cache.sql
 CREATE TEMP VIEW level_source AS SELECT * FROM wad.thing WHERE level=:'level';
 \set cache thing
 \ir cache.sql
\endif
\ir world.sql
SELECT to_regclass('game.color_pixels') IS NULL AS build_colors \gset
\if :build_colors
  \ir color.sql
\endif
SET LOCAL search_path=public;
\if :show_progress
 SELECT game.loading(:cols,:rows,2,'LOADING HUD AND OBJECTS');
\endif
\ir fixed.sql
\ir hud.sql
\ir passages.sql
\ir objects.sql
\ir session.sql
\if :show_progress
 SELECT game.loading(:cols,:rows,3,'LOADING TEXTURES');
\endif
SELECT to_regclass('game.extra_columns') IS NULL OR to_regclass('game.sizes') IS NULL AS build_details \gset
\if :build_details
  \ir detail.sql
\endif
\if :show_progress
 SELECT game.loading(:cols,:rows,4,'INITIALIZING GAME');
\endif
\ir switches.sql
\ir bsp.sql
\ir visibility.sql
\ir portal.sql
\ir awareness.sql
\ir random.sql
\ir navigation.sql
\ir attacks.sql
\ir combat.sql
\ir wi.sql
\ir save.sql
\ir control.sql
\ir cheats.sql
\ir keys.sql
\ir sprites.sql
\ir view.sql
\ir wi_render.sql
\ir render.sql
\ir ansi.sql
\ir display.sql
\if :compile
 UPDATE world.levels SET compiled=true WHERE level_id=:level_id;
\endif
SELECT EXISTS(SELECT FROM world.supported WHERE NOT compiled) AS more_maps \gset
\if :more_maps
 \set show_progress 0
 \ir build.sql
\endif
