-- SPDX-License-Identifier: GPL-2.0-only
-- SQL DOOM port, 2026-12-27. See NOTICE.md for changes and original credits.
SET LOCAL search_path=game,wad,public;
SET LOCAL jit=off;
-- Each column is a linked sequence of opaque runs, terminated by 255.
CREATE MATERIALIZED VIEW color_pixels AS
WITH RECURSIVE patches AS MATERIALIZED (
 SELECT DISTINCT ON (name) name,data FROM wad.lump WHERE kind='patch'
 AND name IN (SELECT patch FROM layers) ORDER BY name,idx DESC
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
 FROM ink JOIN layers ON patch=name WHERE x+ox BETWEEN 0 AND width-1 AND y+oy BETWEEN 0 AND height-1
 ORDER BY texture_name,x+ox,y+oy,i DESC
)
SELECT texture_name,tx,array_agg(color ORDER BY ty) colors FROM visible GROUP BY texture_name,tx;
CREATE UNIQUE INDEX ON color_pixels(texture_name,tx);

ANALYZE color_pixels;
