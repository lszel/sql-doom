-- SPDX-License-Identifier: GPL-2.0-only
-- SQL DOOM port, 2026-12-27. See NOTICE.md for changes and original credits.
SET LOCAL search_path=game,wad,public;
SET LOCAL jit=off;
-- Texture layers reference PNAMES indices. Keep each patch's signed origin.
CREATE MATERIALIZED VIEW IF NOT EXISTS game.detail_layers AS
WITH defs AS MATERIALIZED (
 SELECT t.*,l.data,le32(l.data,4+4*t.id) p FROM wad.texture t
 JOIN wad.lump l ON l.name=t.source WHERE t.texture_name IN ( SELECT unnest(array[upper_tex,lower_tex,mid_tex]) FROM wad.side WHERE level=ANY(ARRAY(SELECT code FROM world.supported))
 EXCEPT SELECT texture_name FROM game.layers)
)
SELECT texture_name,width,height,i,s(d.data,p+22+10*i) ox,s(d.data,p+24+10*i) oy,
 label(n.data,4+8*u(d.data,p+26+10*i)) patch
FROM defs d CROSS JOIN LATERAL generate_series(0,layers-1) i
JOIN wad.lump n ON n.name='PNAMES';


SET LOCAL search_path=game,wad,public;
SET LOCAL jit=off;
-- Each column is a linked sequence of opaque runs, terminated by 255.
CREATE MATERIALIZED VIEW IF NOT EXISTS game.extra_columns AS
WITH RECURSIVE patches AS MATERIALIZED (
 SELECT DISTINCT ON (name) name,data FROM wad.lump WHERE kind='patch'
 AND name IN (SELECT upper(patch) FROM game.detail_layers) ORDER BY name,idx DESC
), runs(name,x,p) AS (
 SELECT name,x,le32(data,8+4*x) FROM patches CROSS JOIN LATERAL generate_series(0,u(data,0)-1) x
 UNION ALL
 SELECT r.name,r.x,r.p+4+get_byte(data,r.p+1) FROM runs r JOIN patches USING(name)
 WHERE get_byte(data,r.p)<>255
), ink AS MATERIALIZED (
 SELECT name,x,get_byte(data,p)+j y,get_byte(data,p+3+j) color
 FROM runs JOIN patches USING(name)
 CROSS JOIN LATERAL generate_series(0,CASE WHEN get_byte(data,p)=255 THEN -1 ELSE get_byte(data,p+1)-1 END) j
), visible AS (
 SELECT DISTINCT ON (texture_name,x+ox,y+oy) texture_name,x+ox tx,y+oy ty,color
 FROM ink JOIN game.detail_layers ON upper(patch)=name WHERE x+ox BETWEEN 0 AND width-1 AND y+oy BETWEEN 0 AND height-1
 ORDER BY texture_name,x+ox,y+oy,i DESC
)
SELECT texture_name,tx,array_agg(color ORDER BY ty) colors FROM visible GROUP BY texture_name,tx;
CREATE MATERIALIZED VIEW IF NOT EXISTS game.sky AS
WITH RECURSIVE patches AS MATERIALIZED (
 SELECT name,data FROM wad.lump WHERE name='SKY1'), runs(name,x,p) AS (
 SELECT name,x,le32(data,8+4*x) FROM patches CROSS JOIN LATERAL generate_series(0,u(data,0)-1) x
 UNION ALL
 SELECT r.name,r.x,r.p+4+get_byte(data,r.p+1) FROM runs r JOIN patches USING(name)
 WHERE get_byte(data,r.p)<>255
), ink AS MATERIALIZED (
 SELECT name,x,get_byte(data,p)+j y,get_byte(data,p+3+j) color
 FROM runs JOIN patches USING(name)
 CROSS JOIN LATERAL generate_series(0,CASE WHEN get_byte(data,p)=255 THEN -1 ELSE get_byte(data,p+1)-1 END) j
)
SELECT x,array_agg(color ORDER BY y) colors FROM ink GROUP BY x;
CREATE OR REPLACE VIEW game.texture_columns AS
SELECT * FROM game.color_pixels UNION ALL SELECT * FROM game.extra_columns;
CREATE OR REPLACE VIEW game.sizes AS
SELECT DISTINCT texture_name,width FROM game.layers UNION SELECT DISTINCT texture_name,width FROM game.detail_layers;
SET LOCAL search_path=public;
