-- SPDX-License-Identifier: GPL-2.0-only
-- SQL DOOM port, 2026-12-27. See NOTICE.md for changes and original credits.
-- Timing in 35 Hz tics. Start the visual recoil on the command that
-- applies damage. The rest of the sequence ends on the next refire.
CREATE OR REPLACE FUNCTION game.weapon_pose(weapon int,remaining int,flashing boolean)
RETURNS TABLE(body text,flash text) LANGUAGE SQL IMMUTABLE AS $$
 SELECT CASE weapon
 WHEN 1 THEN CASE WHEN remaining>13 THEN 'PUNGB0' WHEN remaining>9 THEN 'PUNGC0'
 WHEN remaining>4 THEN 'PUNGD0' WHEN remaining>0 OR flashing THEN 'PUNGB0' ELSE 'PUNGA0' END
 WHEN 3 THEN CASE WHEN remaining>27 THEN 'SHTGA0' WHEN remaining>22 THEN 'SHTGB0'
 WHEN remaining>17 THEN 'SHTGC0' WHEN remaining>13 THEN 'SHTGD0'
 WHEN remaining>8 THEN 'SHTGC0' WHEN remaining>3 THEN 'SHTGB0' ELSE 'SHTGA0' END
 ELSE CASE WHEN remaining>8 THEN 'PISGB0' WHEN remaining>4 THEN 'PISGC0'
 WHEN remaining>0 OR flashing THEN 'PISGB0' ELSE 'PISGA0' END END,
 CASE WHEN weapon=2 AND (remaining>7 OR (remaining<=0 AND flashing)) THEN 'PISFA0'
 WHEN weapon=3 AND (remaining>33 OR (remaining<=0 AND flashing)) THEN 'SHTFA0'
 WHEN weapon=3 AND remaining>30 THEN 'SHTFB0' END
$$;

-- WAD patch offsets are relative to the original 320 x 168 view. Anchor
-- the idle weapon at the bottom centre and apply each frame's displacement
-- relative to it. All three renderers use exactly the same samples.
CREATE MATERIALIZED VIEW IF NOT EXISTS game.weapon_cells AS
WITH RECURSIVE src AS MATERIALIZED (
 SELECT name,data,wad.u(data,0) w,wad.u(data,2) h,-wad.s(data,4) ox,-wad.s(data,6) oy,
 CASE left(name,3) WHEN 'PIS' THEN 'PISGA0' WHEN 'SHT' THEN 'SHTGA0' ELSE 'PUNGA0' END idle
 FROM wad.lump WHERE kind='sprite' AND name ~ '^(PUNG[A-D]|PISG[A-C]|PISFA|SHTG[A-D]|SHTF[AB])0$'
), runs(name,x,p) AS (
 SELECT name,x,wad.le32(data,8+4*x) FROM src CROSS JOIN LATERAL generate_series(0,w-1) x
 UNION ALL
 SELECT r.name,x,p+4+get_byte(data,p+1) FROM runs r JOIN src USING(name)
 WHERE get_byte(data,p)<>255
), ink AS (
 SELECT name,x,get_byte(data,p)+j y,get_byte(data,p+3+j)::smallint color
 FROM runs JOIN src USING(name)
 CROSS JOIN LATERAL generate_series(0,CASE WHEN get_byte(data,p)=255 THEN -1 ELSE get_byte(data,p+1)-1 END) j
), patches AS MATERIALIZED (
 SELECT name,array_agg(color ORDER BY y,x) pixels
 FROM src CROSS JOIN LATERAL generate_series(0,w-1) x
 CROSS JOIN LATERAL generate_series(0,h-1) y LEFT JOIN ink USING(name,x,y)
 GROUP BY name
), scaled AS MATERIALIZED (
 SELECT s.name,s.w,s.h,hw,hh,round(s.w*sx)::int tw,2*round(s.h*sy/2)::int th,
 round((s.ox+s.w/2.0-a.ox-a.w/2.0)*sx)::int offset_x,
 round((s.oy+s.h-a.oy-a.h)*sy/2)::int offset_y
 FROM src s JOIN src a ON a.name=s.idle
 CROSS JOIN (VALUES(38,10,1.0),(51,12,1.25),(79,22,2.0),(119,34,3.0)) dims(hw,hh,scale)
 CROSS JOIN LATERAL (SELECT scale*CASE s.idle WHEN 'PUNGA0' THEN 23 WHEN 'SHTGA0' THEN 21 ELSE 15 END/a.w sx,
 scale*CASE s.idle WHEN 'PUNGA0' THEN 12 ELSE 16 END/a.h sy) ratios
), samples AS (
 SELECT name,hw,x-tw/2+offset_x col,hh-(th/2-1-y/2)+offset_y rownum,y%2 half,
 pixels[1+((2*y+1)*h/(2*th))*w+(2*x+1)*w/(2*tw)] idx
 FROM scaled JOIN patches USING(name)
 CROSS JOIN LATERAL generate_series(0,tw-1) x CROSS JOIN LATERAL generate_series(0,th-1) y
 WHERE abs(x-tw/2+offset_x)<=hw AND abs(hh-(th/2-1-y/2)+offset_y)<=hh
), pairs AS (
 SELECT name,hw,col,rownum,max(idx) FILTER(WHERE half=0) a,max(idx) FILTER(WHERE half=1) b
 FROM samples WHERE idx IS NOT NULL GROUP BY name,hw,col,rownum
)
SELECT name,hw,col,rownum,u.idx upper_i,l.idx lower_i,
 '38;2;'||u.rgb||';48;2;'||l.rgb style,game.ascii_ink(r||';'||g||';'||b0) paint,
 (3*r+6*g+b0)/10 lum
FROM pairs JOIN game.tones u ON u.idx=coalesce(a,b) JOIN game.tones l ON l.idx=coalesce(b,a)
CROSS JOIN LATERAL (SELECT string_to_array(u.rgb,';')::int[] top_rgb,string_to_array(l.rgb,';')::int[] bot_rgb) channels
CROSS JOIN LATERAL (SELECT (top_rgb[1]+bot_rgb[1])/2 r,(top_rgb[2]+bot_rgb[2])/2 g,(top_rgb[3]+bot_rgb[3])/2 b0) average;
CREATE UNIQUE INDEX IF NOT EXISTS weapon_cells_lookup ON game.weapon_cells(hw,name,col,rownum);
ANALYZE game.weapon_cells;
