-- SPDX-License-Identifier: GPL-2.0-only
-- SQL DOOM port, 2026-12-27. See NOTICE.md for changes and original credits.
-- Coordinates refer to the 320 x 200 canvas of the original WIMAP0.
CREATE OR REPLACE FUNCTION game.wi_scene(i game.intermission,t int,remaining int)
RETURNS TABLE(z int,patch text,x int,y int) LANGUAGE SQL STABLE AS $$
 WITH counters AS MATERIALIZED (SELECT * FROM game.wi_counts(i,t)),
 labels AS (
 SELECT val,rx,ry FROM counters CROSS JOIN LATERAL (VALUES
 (k::text||'%',283,50),(b::text||'%',283,68),(s::text||'%',283,86),
 (CASE WHEN tm>=3600 THEN '!' ELSE tm/60||':'||lpad((tm%60)::text,2,'0') END,144,168),
 (par_time/60||':'||lpad((par_time%60)::text,2,'0'),304,168)
 ) field(val,rx,ry) WHERE remaining IS NULL AND val IS NOT NULL
 ), digits AS (
 SELECT rx,ry,j,substr(val,j,1) ch FROM labels CROSS JOIN LATERAL generate_series(1,length(val)) j
 )
 SELECT 1,'WIA00'||n||'0'||(((t+n*7)/11)%3),ax,ay FROM (VALUES
 (0,224,104),(1,184,160),(2,112,136),(3,72,112),(4,88,96),
 (5,64,48),(6,192,40),(7,136,16),(8,80,16),(9,64,24)) anim(n,ax,ay)
 UNION ALL
 SELECT 3,name,lx,ly FROM (VALUES
 ('WILV0'||(game.level_id()-1),CASE game.level_id() WHEN 1 THEN 116 ELSE 75 END,2),
 ('WIF',114,17),('WIOSTK',50,50),('WIOSTI',50,68),('WISCRT2',50,86),
 ('WITIME',16,168),('WIPAR',176,168)) headers(name,lx,ly) WHERE remaining IS NULL
 UNION ALL
 SELECT 4,CASE ch WHEN '%' THEN 'WIPCNT' WHEN ':' THEN 'WICOLON' WHEN '!' THEN 'WISUCKS' ELSE 'WINUM'||ch END,
 rx-sum(CASE ch WHEN '%' THEN 13 WHEN ':' THEN 5 WHEN '!' THEN 72 ELSE 11 END)
 OVER (PARTITION BY rx,ry ORDER BY j DESC)::int,ry FROM digits
 UNION ALL
 SELECT 3,name,lx,ly FROM (VALUES ('WISPLAT',185,164),('WIENTER',104,2),
 ('WILV01',75,17),('WIURH0',148,143)) markers(name,lx,ly)
 WHERE remaining IS NOT NULL AND (name<>'WIURH0' OR (remaining&31)<20)
$$;

CREATE OR REPLACE FUNCTION game.wi_screen(player_id text) RETURNS text LANGUAGE SQL STABLE SET jit=off AS $$
 WITH state AS MATERIALIZED (
 SELECT i,2*hw+1 w,4*hh+12 h,game.wi_tics(started) t,
 CASE WHEN entering IS NOT NULL THEN greatest(0,140-game.wi_tics(entering)) END remaining
 FROM game.intermission i CROSS JOIN game.viewport() WHERE sid=player_id
 ), layers AS MATERIALIZED (
 SELECT a.* FROM state CROSS JOIN LATERAL game.wi_scene(i,t,remaining) a
 ), painted AS (
 SELECT (a.x+p.x)*w/320 col,(a.y+p.y)*h/200 py,a.z,p.idx
 FROM layers a JOIN game.wi_pixels p ON p.name=a.patch CROSS JOIN state
 ), overlay AS MATERIALIZED (
 SELECT DISTINCT ON (col,py) col,py,idx FROM painted ORDER BY col,py,z DESC,idx
 ), cells AS (
 SELECT b.col,b.py/2 y,max(coalesce(o.idx,b.idx)) FILTER(WHERE b.py%2=0) u,
 max(coalesce(o.idx,b.idx)) FILTER(WHERE b.py%2=1) l
 FROM game.wi_background b JOIN state USING(w,h) LEFT JOIN overlay o USING(col,py)
 GROUP BY 1,2
 ), lines AS (
 SELECT y,string_agg(CASE WHEN style.dither OR style.ascii_mode THEN
 game.art_ink(CASE WHEN a.lum>=b.lum THEN a.paint ELSE b.paint END,
 CASE WHEN style.dither THEN tile END,col,y)
 ELSE chr(27)||'[38;2;'||a.rgb||';48;2;'||b.rgb||'m'||chr(9600) END,'' ORDER BY col)||chr(27)||'[0m' line
 FROM cells JOIN game.character_palette a ON a.idx=u JOIN game.character_palette b ON b.idx=l
 LEFT JOIN game.visual style ON style.sid=player_id
 LEFT JOIN game.dither_tiles d ON style.dither AND d.lum=(a.lum+b.lum)/2 GROUP BY y
 )
 SELECT string_agg(line,'|' ORDER BY y) FROM lines
$$;
