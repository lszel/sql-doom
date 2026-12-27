-- SPDX-License-Identifier: GPL-2.0-only
-- SQL DOOM port, 2026-12-27. See NOTICE.md for changes and original credits.
-- A door's two faces share a sector.
\if :compile
CREATE TEMP VIEW level_source AS
WITH sides AS MATERIALIZED (SELECT id,sector FROM game.side WHERE level=(SELECT code FROM game.stage)),
sectors AS MATERIALIZED (SELECT id FROM game.sector WHERE level=(SELECT code FROM game.stage) AND floor_z=ceiling_z)
SELECT w.id,w.segment,w.dx,w.dy,w.light,
 CASE WHEN w.tex IN (SELECT tex FROM game.walls WHERE solid) THEN w.tex ELSE 'BROWN1' END tex,
 e.back=-1 OR (e.flags&1)=1 AS barrier,
 CASE WHEN e.back>=0 AND (e.flags&1)=0 THEN coalesce(a.id,b.id) END door,
 f.sector front_sector,g.sector back_sector
FROM game.walls w JOIN game.edge e ON e.level=(SELECT code FROM game.stage) AND e.id=w.id
JOIN sides f ON f.id=e.front LEFT JOIN sides g ON g.id=e.back
LEFT JOIN sectors a ON a.id=f.sector LEFT JOIN sectors b ON b.id=g.sector;
\set cache boundaries
\ir cache.sql
\endif

CREATE OR REPLACE FUNCTION game.visible_walls(eye point)
RETURNS SETOF game.boundaries LANGUAGE SQL STABLE AS $$
 SELECT * FROM game.boundaries WHERE barrier OR
 (door IS NOT NULL AND door NOT IN (
    SELECT door FROM game.boundaries WHERE door IS NOT NULL AND game.map_gap2(eye,segment)<=(137::bigint*137<<32)
 ))
$$;

-- Static ledges. Tagged floors and doors move during play and cannot
-- be classified from their initial WAD heights. Orient each line with
-- the lower floor on its right, as in the WAD sidedef convention.
\if :compile
CREATE TEMP VIEW level_source AS
WITH sectors AS MATERIALIZED (SELECT * FROM game.sector WHERE level=(SELECT code FROM game.stage) AND tag=0)
SELECT b.id,segment, (segment)[0] anchor,
 CASE WHEN f.floor_z<g.floor_z THEN 1 ELSE -1 END direction,
 least(f.ceiling_z,g.ceiling_z)-greatest(f.floor_z,g.floor_z)<56 low_ceiling
FROM game.boundaries b JOIN sectors f ON f.id=b.front_sector JOIN sectors g ON g.id=b.back_sector
WHERE NOT barrier AND door IS NULL AND (abs(f.floor_z-g.floor_z)>24
 OR least(f.ceiling_z,g.ceiling_z)-greatest(f.floor_z,g.floor_z)<56);
\set cache ledges
\ir cache.sql
\endif

CREATE OR REPLACE FUNCTION game.clear_path(origin point,destination point)
RETURNS boolean LANGUAGE SQL STABLE AS $$
 SELECT NOT EXISTS (
   SELECT FROM game.ledges
   CROSS JOIN LATERAL (SELECT (segment)[1]-anchor v,origin-anchor a,destination-anchor b) d
   WHERE segment ?# lseg(origin,destination)
   AND (low_ceiling OR direction*(v[0]*(b[1]-a[1])-v[1]*(b[0]-a[0]))>0)
 ) AND NOT EXISTS (
   SELECT FROM game.boundaries WHERE barrier
   AND (segment ?# lseg(origin,destination)
     OR (destination[0] BETWEEN least(((segment)[0])[0],((segment)[1])[0])-12 AND greatest(((segment)[0])[0],((segment)[1])[0])+12
         AND destination[1] BETWEEN least(((segment)[0])[1],((segment)[1])[1])-12 AND greatest(((segment)[0])[1],((segment)[1])[1])+12
         AND game.map_gap2(destination,segment)<(12::bigint*12<<32)
         AND game.map_gap2(destination,segment)<game.map_gap2(origin,segment)))
 )
$$;

CREATE OR REPLACE FUNCTION game.move(origin point, destination point)
RETURNS point LANGUAGE SQL STABLE AS $$
 SELECT CASE
  WHEN game.clear_path(origin,destination) THEN destination
  WHEN abs(destination[0]-origin[0])>=1 AND game.clear_path(origin,point(destination[0],origin[1]))
    THEN point(destination[0],origin[1])
  WHEN abs(destination[1]-origin[1])>=1 AND game.clear_path(origin,point(origin[0],destination[1]))
    THEN point(origin[0],destination[1])
  ELSE origin END
$$;
