-- SPDX-License-Identifier: GPL-2.0-only
-- SQL DOOM port, 2026-12-27. See NOTICE.md for changes and original credits.
SET LOCAL search_path=game,wad,public;
SET LOCAL jit=off;
\if :compile
CREATE TEMP VIEW level_source AS
WITH vertices AS MATERIALIZED (SELECT * FROM game.vertex WHERE level=(SELECT code FROM game.stage)),
sides AS MATERIALIZED (SELECT * FROM game.side WHERE level=(SELECT code FROM game.stage)),
sectors AS MATERIALIZED (SELECT * FROM game.sector WHERE level=(SELECT code FROM game.stage))
SELECT e.id,lseg(point(a.x,a.y),point(b.x,b.y)) AS segment,
       coalesce(nullif(f.mid_tex,'-'),nullif(f.upper_tex,'-'),nullif(f.lower_tex,'-'),'BROWN1') tex,
       f.dx,f.dy,c.light, e.back=-1 OR
       least(c.ceiling_z,d.ceiling_z)-greatest(c.floor_z,d.floor_z)<56 AS solid,
       (e.flags&1)=1 OR abs(c.floor_z-d.floor_z)>24 AS blocked
FROM game.edge e JOIN vertices a ON a.id=e.v1 JOIN vertices b ON b.id=e.v2
JOIN sides f ON f.id=e.front JOIN sectors c ON c.id=f.sector
LEFT JOIN sides g ON g.id=e.back LEFT JOIN sectors d ON d.id=g.sector
WHERE e.level=(SELECT code FROM game.stage);
\set cache walls
\ir cache.sql
\endif
\if :compile
CREATE TEMP VIEW level_source AS
SELECT point(x,y) pos,angle FROM game.thing WHERE level=(SELECT code FROM game.stage) AND type=1 ORDER BY id LIMIT 1;
\set cache start_pos
\ir cache.sql
\endif

-- Texture layers reference PNAMES indices. Keep each patch's signed origin.
CREATE MATERIALIZED VIEW IF NOT EXISTS layers AS
WITH edges AS MATERIALIZED (SELECT level,front,back FROM wad.edge WHERE level=ANY(ARRAY(SELECT code FROM world.supported))),
sides AS MATERIALIZED (SELECT * FROM wad.side WHERE level=ANY(ARRAY(SELECT code FROM world.supported))),
sectors AS MATERIALIZED (SELECT * FROM wad.sector WHERE level=ANY(ARRAY(SELECT code FROM world.supported))),
opaque AS MATERIALIZED (
 SELECT coalesce(nullif(f.mid_tex,'-'),nullif(f.upper_tex,'-'),nullif(f.lower_tex,'-'),'BROWN1') tex
 FROM edges e JOIN sides f ON (f.level,f.id)=(e.level,e.front)
 JOIN sectors a ON (a.level,a.id)=(e.level,f.sector)
 LEFT JOIN sides g ON (g.level,g.id)=(e.level,e.back)
 LEFT JOIN sectors b ON (b.level,b.id)=(e.level,g.sector)
 WHERE e.back=-1 OR least(a.ceiling_z,b.ceiling_z)-greatest(a.floor_z,b.floor_z)<56
), defs AS MATERIALIZED (
 SELECT t.*,l.data,le32(l.data,4+4*t.id) p FROM wad.texture t
 JOIN wad.lump l ON l.name=t.source WHERE t.texture_name IN (SELECT tex FROM opaque)
)
SELECT texture_name,width,height,i,s(d.data,p+22+10*i) ox,s(d.data,p+24+10*i) oy,
 upper(label(n.data,4+8*u(d.data,p+26+10*i))) patch
FROM defs d CROSS JOIN LATERAL generate_series(0,layers-1) i
JOIN wad.lump n ON n.name='PNAMES';
