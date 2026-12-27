-- SPDX-License-Identifier: GPL-2.0-only
-- SQL DOOM port, 2026-12-27. See NOTICE.md for changes and original credits.
SET LOCAL search_path=game,wad,public;
SET LOCAL jit=off;

-- Keep the WAD spawn id for future per-session entity state.
CREATE OR REPLACE VIEW game.sprite_types AS SELECT * FROM (VALUES
 (9,'SPOS',true,true),(3001,'TROO',true,true),(3004,'POSS',true,true),
 (10,'PLAYW',false,false),(12,'PLAYW',false,false),(15,'PLAYN',false,false),
 (24,'POL5A',false,false),(35,'CBRAA',false,false),(48,'ELECA',false,false),
 (2001,'SHOTA',false,false),(2002,'MGUNA',false,false),(2003,'LAUNA',false,false),
 (2007,'CLIPA',false,false),(2008,'SHELA',false,false),
 (2011,'STIMA',false,false),(2012,'MEDIA',false,false),
 (2014,'BON1',false,true),(2015,'BON2',false,true),
 (2018,'ARM1',false,true),(2019,'ARM2',false,true),(2023,'PSTRA',false,false),
 (2028,'COLUA',false,false),(2035,'BAR1',false,true),
 (2046,'BROKA',false,false),(2048,'AMMOA',false,false),(2049,'SBOXA',false,false)
) k(type,base,directional,animate);
\if :compile
CREATE TEMP VIEW level_source AS
SELECT t.id,t.x,t.y,t.angle,t.type,t.flags,k.base,k.directional,k.animate
FROM game.thing t JOIN game.sprite_types k USING(type)
WHERE t.level=(SELECT code FROM game.stage) AND t.flags&16=0;
\set cache catalog
\ir cache.sql
\endif

CREATE MATERIALIZED VIEW IF NOT EXISTS game.sprite_bank AS
WITH RECURSIVE patches AS MATERIALIZED (
 SELECT name,data,u(data,0) w,u(data,2) h,s(data,4) ox,s(data,6) oy
 FROM wad.lump WHERE kind='sprite' AND (name ~ '^(TROO[C-M]|POSS[C-L]|SPOS[C-L]|BEXP[A-E]|BAL1[AB])' OR EXISTS (
 SELECT FROM game.sprite_types WHERE left(name,5)=base OR (animate AND left(name,4)=base AND substr(name,5,1) IN ('A','B'))))
), runs(name,x,p) AS (
 SELECT name,x,le32(data,8+4*x) FROM patches CROSS JOIN LATERAL generate_series(0,w-1) x
 UNION ALL
 SELECT r.name,r.x,r.p+4+get_byte(data,r.p+1) FROM runs r JOIN patches USING(name)
 WHERE get_byte(data,r.p)<>255
), ink AS (
 SELECT name,x,get_byte(data,p)+j y,get_byte(data,p+3+j) color
 FROM runs JOIN patches USING(name)
 CROSS JOIN LATERAL generate_series(0,CASE WHEN get_byte(data,p)=255 THEN -1 ELSE get_byte(data,p+1)-1 END) j
), images AS MATERIALIZED (
 SELECT name,w,h,ox,oy,array_agg(color::smallint ORDER BY y,x) pixels
 FROM patches CROSS JOIN LATERAL generate_series(0,w-1) x
 CROSS JOIN LATERAL generate_series(0,h-1) y LEFT JOIN ink USING(name,x,y)
 GROUP BY name,w,h,ox,oy
)
SELECT left(name,6) code,false mirror,w,h,ox,oy,pixels FROM images
UNION ALL
SELECT left(name,4)||right(name,2),true,w,h,w-ox,oy,pixels FROM images WHERE length(name)=8;

SET LOCAL search_path=public;
