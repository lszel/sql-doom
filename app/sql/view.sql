-- SPDX-License-Identifier: GPL-2.0-only
-- SQL DOOM port, 2026-12-27. See NOTICE.md for changes and original credits.
\if :compile
CREATE TEMP VIEW level_source AS
SELECT r.id,r.light,r.special,r.ceiling_tex='F_SKY1' sky,
 greatest(22,least(100,CASE WHEN r.ceiling_z=r.floor_z THEN 72
 ELSE r.ceiling_z-r.floor_z END)-41) roof,f.data bottom,c.data top
FROM game.regions r JOIN wad.lump f ON f.kind='flat' AND f.name=r.floor_tex
JOIN wad.lump c ON c.kind='flat' AND c.name=r.ceiling_tex;
\set cache surfaces
\ir cache.sql
\endif
\ir weapons.sql

CREATE OR REPLACE FUNCTION game.room_view(eye point,heading int,phase int,player_id text,
 zone int,weapon int,firing boolean,walking boolean,damaged boolean)
RETURNS text LANGUAGE SQL STABLE SET jit=off SET work_mem='16MB' SET enable_mergejoin=off AS $$
WITH camera AS MATERIALIZED (
 SELECT cx c,sy s,hw,hh,focal::bigint focal,
 coalesce((SELECT CASE WHEN elapsed<invuln_end THEN 32*256 WHEN elapsed<light_end THEN 0 END FROM game.run WHERE id=player_id),-1) fixed_map,
 coalesce((SELECT dither FROM game.visual WHERE sid=player_id),false) dither,
 coalesce((SELECT ascii_mode AND NOT dither FROM game.visual WHERE sid=player_id),false) use_ascii FROM game.viewport() JOIN game.directions ON angle_id=(heading%360+360)%360
), skybox AS MATERIALIZED (
 SELECT col i,colors FROM camera JOIN game.sky_angle ON lens=focal AND col BETWEEN -hw AND hw
 JOIN game.sky ON x=(((offset_fx-heading::bigint*16777216/90+32768)>>16)::int&255)
), spans AS MATERIALIZED (
 SELECT * FROM game.strips(eye,heading,zone,player_id)
), nearest AS MATERIALIZED (
 SELECT DISTINCT ON (p.col,p.py) p.col,p.py,p.color
 FROM game.live_samples(eye,heading,phase,player_id,zone) p JOIN spans w ON w.col=p.col AND p.py BETWEEN w.py_lo AND w.py_hi
 WHERE p.z<w.z ORDER BY p.col,p.py,p.z,p.obj
), lighting AS MATERIALIZED (
 SELECT data||''::bytea AS data FROM wad.lump WHERE name='COLORMAP'
), effects AS MATERIALIZED (
 SELECT coalesce((SELECT elapsed FROM game.run WHERE id=player_id),0) tick
), coolant AS MATERIALIZED (
 SELECT data||''::bytea frame FROM wad.lump CROSS JOIN effects
 WHERE kind='flat' AND name='NUKAGE'||(1+(tick/8)%3)
), used AS MATERIALIZED (
 SELECT id,sky,ceiling_tex,CASE WHEN special=7 THEN 'NUKAGE'||(1+(tick/8)%3) ELSE floor_tex END floor_tex,
 CASE special WHEN 1 THEN light-CASE WHEN tick%119 BETWEEN 64 AND 72 THEN 38 ELSE 0 END
 WHEN 8 THEN light-30-(SELECT ((30*cx+32768)>>16)::int FROM game.fine WHERE angle_id=((tick::bigint*13037973/100000)&8191))
 WHEN 12 THEN light-CASE WHEN tick%42<8 THEN 48 ELSE 0 END
 ELSE light END light,
 CASE WHEN special=7 THEN (SELECT frame FROM coolant) ELSE bottom||''::bytea END floor_data,
 top||''::bytea AS ceiling_data
 FROM game.surfaces JOIN (SELECT id,floor_tex,ceiling_tex FROM game.regions) r USING(id) CROSS JOIN effects WHERE id IN (SELECT region FROM spans)
), plane_edges AS (
 -- R_FindPlane / R_CheckPlane: keep disjoint visible intervals, even
 -- when separate sectors share height, effective light and flat.
 SELECT col,region,light,band.*
 FROM spans a JOIN used u ON u.id=a.region
 CROSS JOIN LATERAL (VALUES
 (true,ceiling,ceiling_tex,py_lo,least(py_hi,near_top-1)),
 (false,ground,floor_tex,greatest(py_lo,near_bottom),py_hi)
 ) band(upper_plane,rise,flat,y0,y1)
 WHERE y0<=y1 AND NOT (upper_plane AND sky)
), runs_y AS (
 -- Collapse adjacent columns with identical top and bottom before
 -- expanding scanlines. Gaps remain separate in the multirange.
 SELECT upper_plane,rise,flat,light,y0,y1,min(region) src,
 range_agg(int4range(col,col+1)) xs
 FROM plane_edges GROUP BY upper_plane,rise,flat,light,y0,y1
), plane_rows AS MATERIALIZED (
 -- R_MakeSpans: merge adjacent pieces of the same plane on each row.
 SELECT upper_plane,rise,flat,light,py,min(src) src,range_agg(xs) xs
 FROM runs_y CROSS JOIN LATERAL generate_series(y0,y1) py
 GROUP BY upper_plane,rise,flat,light,py
), gradients AS MATERIALIZED (
 -- R_MapPlane: one texture origin, x/y step and light table per row.
 SELECT py,xs,src,upper_plane,game.fx(eye[0])+((c*dist)>>16) x0,
 -game.fx(eye[1])-((s*dist)>>16) y0,
 ((s*dist)>>16)/focal xstep,((c*dist)>>16)/focal ystep,
 CASE WHEN fixed_map>=0 THEN fixed_map ELSE 256*least(25,greatest(0,(255-light)/16+(dist/(190*65536))::int-
 CASE WHEN firing AND weapon<>1 AND dist<280*65536 THEN 8 ELSE 0 END)) END shade
 FROM plane_rows CROSS JOIN camera
 CROSS JOIN LATERAL (SELECT (focal*rise<<17)/(CASE WHEN upper_plane THEN 1-2*py ELSE 2*py-1 END) dist) d
), mapped AS MATERIALIZED (
 SELECT a.*,game.fx(a.z) z_fx, (a.tx%width+width)%width tex_x FROM spans a JOIN game.sizes t ON t.texture_name=a.wall
 WHERE greatest(py_lo,near_top)<=least(py_hi,near_bottom-1)
), textured AS MATERIALIZED (
 SELECT a.*,coalesce(p.colors,ARRAY[96]) colors,z_fx/focal wall_step,coalesce(cardinality(p.colors),1) th,
 CASE WHEN fixed_map>=0 THEN fixed_map ELSE 256*least(25,greatest(0,(255-light)/16+(z_fx/(190*65536))::int-
 CASE WHEN firing AND weapon<>1 AND z_fx<280*65536 THEN 8 ELSE 0 END)) END shade
 FROM mapped a JOIN used u ON u.id=a.region
 LEFT JOIN game.texture_columns p ON p.texture_name=a.wall AND p.tx=a.tex_x
 CROSS JOIN camera
), samples AS NOT MATERIALIZED (
 SELECT col,py,get_byte(m.data,shade+colors[1+(((ty+(((2*py-1)*wall_step)>>17)::int)%th)+th)%th]) base
 FROM textured CROSS JOIN lighting m
 CROSS JOIN LATERAL generate_series(greatest(py_lo,near_top),least(py_hi,near_bottom-1)) py
 UNION ALL
 SELECT col,py,get_byte(m.data,shade+get_byte(CASE WHEN upper_plane THEN ceiling_data ELSE floor_data END,
 ((u0>>16)::int&63)+64*((v0>>16)::int&63)))
 FROM gradients JOIN used u ON u.id=src CROSS JOIN lighting m
 CROSS JOIN LATERAL unnest(xs) piece
 CROSS JOIN LATERAL generate_series(lower(piece),upper(piece)-1) col
 CROSS JOIN LATERAL (SELECT x0+col*xstep u0,y0+col*ystep v0) coords
 UNION ALL
 SELECT col,py,colors[greatest(1,least(128,70+CASE WHEN focal=118 THEN (py*100+CASE WHEN py<0 THEN -59 ELSE 59 END)/118 ELSE py*2 END))]
 FROM spans JOIN used u ON u.id=region AND sky JOIN skybox ON i=col CROSS JOIN camera
 CROSS JOIN LATERAL generate_series(py_lo,least(py_hi,near_top-1)) py
 OFFSET 0
), pose AS MATERIALIZED (
 SELECT body,flash,hw FROM camera CROSS JOIN LATERAL game.weapon_pose(weapon,
 coalesce((SELECT r.ready_tick-r.elapsed FROM game.run r WHERE r.id=player_id AND r.attack_weapon=$6),0),firing)
), overlays AS MATERIALIZED (
 SELECT DISTINCT ON (w.col,w.rownum) w.col+CASE WHEN walking THEN phase*2-1 ELSE 0 END col,
 w.rownum,w.upper_i,w.lower_i,w.style,w.paint,w.lum
 FROM pose p JOIN game.weapon_cells w ON w.hw=p.hw AND (w.name=p.body OR w.name=p.flash)
 ORDER BY w.col,w.rownum,(w.name=p.flash) NULLS FIRST
), indexed_overlay AS MATERIALIZED (
 SELECT col,py,coalesce(weapon_color,color) ink
 FROM nearest FULL JOIN (
 SELECT col,rownum*2+half py,CASE half WHEN 0 THEN upper_i ELSE lower_i END weapon_color
 FROM overlays CROSS JOIN generate_series(0,1) half
 ) gun USING(col,py)
), indexed_lines AS (
 -- U+0100..U+01FF carry the 256 palette indices. Two additional
 -- codes represent the red damage border. All are safe in psql -At.
 SELECT string_agg(CASE WHEN col=-119 AND (py&1)=0 THEN CASE WHEN py=-68 THEN '@' ELSE '|@' END ELSE '' END||chr(256+CASE
 WHEN damaged AND (abs(col)=119 OR abs(py>>1)=34) THEN 256+(py&1)
 ELSE coalesce(o.ink,base) END),'' ORDER BY (py>>1)*478+col*2+(py&1)) line
 FROM samples LEFT JOIN indexed_overlay o USING(col,py)
), block_cells AS (
 -- ULTRA block output needs neither brightness gradients nor character
 -- masks. Pack the 239 x 69 grid in display order, starting at zero.
 SELECT ((py>>1)+34)*239+col+119 k,
 max(coalesce(o.ink,base)) FILTER(WHERE (py&1)=0) u,
 max(coalesce(o.ink,base)) FILTER(WHERE (py&1)=1) l
 FROM samples LEFT JOIN indexed_overlay o USING(col,py) GROUP BY 1
), block_colors AS (
 SELECT k,k%239=0 first_cell,
 CASE WHEN damaged AND (k%239 IN (0,238) OR k/239 IN (0,68))
 THEN '232;29;13' ELSE a.rgb END fg,
 CASE WHEN damaged AND (k%239 IN (0,238) OR k/239 IN (0,68))
 THEN '147;12;4' ELSE b.rgb END bg
 FROM block_cells JOIN game.tones a ON a.idx=u JOIN game.tones b ON b.idx=l
), block_runs AS (
 SELECT k,first_cell,fg,bg,lag(fg) OVER w prev_fg,lag(bg) OVER w prev_bg
 FROM block_colors WINDOW w AS (ORDER BY k)
), block_lines AS (
 SELECT string_agg(CASE WHEN first_cell AND k>0 THEN chr(27)||'[0m|' ELSE '' END ||
 CASE WHEN first_cell OR (fg<>prev_fg AND bg<>prev_bg)
 THEN chr(27)||'[38;2;'||fg||';48;2;'||bg||'m'
 WHEN fg<>prev_fg THEN chr(27)||'[38;2;'||fg||'m'
 WHEN bg<>prev_bg THEN chr(27)||'[48;2;'||bg||'m'
 ELSE '' END||chr(9600),'' ORDER BY k)||chr(27)||'[0m' line FROM block_runs
), cells AS MATERIALIZED (
 SELECT col,(py>>1) rownum,
 coalesce(sum(CASE WHEN n.color IS NULL THEN 0 WHEN py%2=0 THEN 1 ELSE 2 END),0)::int coverage,
 max(coalesce(n.color,base)) FILTER(WHERE py%2=0) upper_i,
 max(coalesce(n.color,base)) FILTER(WHERE py%2<>0) lower_i
 FROM samples LEFT JOIN nearest n USING(col,py) GROUP BY 1,2
), pigment AS MATERIALIZED (
 SELECT col,rownum,use_ascii,dither,damaged AND (abs(col)=hw OR abs(rownum)=hh) hurt,
 style,u.rgb top_rgb,l.rgb bottom_rgb,o.paint tool,o.lum tool_lum,u.lum-l.lum contrast,
 CASE WHEN style IS NOT NULL THEN 3 ELSE coverage END mask,
 (u.lum+l.lum)/2 lightness,
 CASE WHEN coverage=1 THEN u.paint WHEN coverage=2 THEN l.paint
 WHEN u.lum>=l.lum THEN u.paint ELSE l.paint END bright
 FROM cells LEFT JOIN overlays o USING(col,rownum)
 JOIN game.character_palette u ON u.idx=cells.upper_i JOIN game.character_palette l ON l.idx=cells.lower_i CROSS JOIN camera
), neighbours AS (
 -- Only the character renderer needs horizontal gradients. The two
 -- source samples inside a cell supply the vertical component.
 SELECT *,lag(mask,1,mask) OVER w ml,lead(mask,1,mask) OVER w mr,
 lightness-lag(lightness,1,lightness) OVER w dx,
 lightness-lead(lightness,1,lightness) OVER w dr
 FROM pigment WHERE use_ascii WINDOW w AS (PARTITION BY rownum ORDER BY col)
), painted AS MATERIALIZED (
 SELECT col,rownum,CASE WHEN hurt THEN '38;2;232;29;13;48;2;147;12;4'
 ELSE coalesce(style,'38;2;'||top_rgb||';48;2;'||bottom_rgb) END ink,chr(9600) glyph
 FROM pigment WHERE NOT use_ascii AND NOT dither
 UNION ALL
 SELECT col,rownum,CASE WHEN hurt THEN '38;2;232;29;13;48;2;147;12;4'
 ELSE substr(coalesce(tool,bright),2) END,
 substr(tile,1+4*(rownum&3)+(col&3),1)
 FROM pigment p JOIN game.dither_tiles b ON b.lum=coalesce(p.tool_lum,p.lightness)
 WHERE dither
 UNION ALL
 SELECT col,rownum,CASE WHEN hurt THEN '38;2;232;29;13;48;2;147;12;4'
 WHEN mask<>0 THEN '1;'||substr(coalesce(tool,bright),2)
 ELSE substr(bright,2) END,
 CASE WHEN hurt THEN '#'
 -- Keep even a single sprite sample visible against a brighter wall.
 WHEN mask IN (1,2) AND ml=0 AND mr=0 THEN '*'
 WHEN mask=1 AND ml=3 OR mask=2 AND mr=3 THEN '/'
 WHEN mask=1 AND mr=3 OR mask=2 AND ml=3 THEN chr(92)
 WHEN mask=1 THEN '^' WHEN mask=2 THEN '_'
 WHEN mask=3 AND ml=0 AND mr=0 THEN '!'
 WHEN mask=3 AND ml=0 THEN '(' WHEN mask=3 AND mr=0 THEN ')'
 WHEN mask=3 THEN substr(':=+ox%#@',1+least(7,greatest(0,
 (strpos('   ..,:-~=+*ox%#@',left(coalesce(tool,bright),1))-1)/2)),1)
 -- Trace the lighter side only, avoiding double strokes on wall edges.
 WHEN greatest(dx,dr)>40 AND abs(contrast)>26 THEN
 CASE WHEN (dx>dr)=(contrast>0) THEN '/' ELSE chr(92) END
 WHEN greatest(dx,dr)>43 THEN chr(9474)
 WHEN contrast>42 THEN '-' WHEN contrast< -42 THEN '_'
 ELSE left(bright,1) END FROM neighbours
), runs AS (
 SELECT *,lag(ink) OVER (PARTITION BY rownum ORDER BY col) prev FROM painted
), lines AS (
 -- In BLOCK mode a cell has two independent half-pixel colours.
 -- Keep the unchanged half in the terminal's current graphics state.
 SELECT rownum,string_agg(CASE WHEN ink=prev THEN ''
 WHEN glyph=chr(9600) AND split_part(ink,';48;2;',2)=split_part(prev,';48;2;',2)
 THEN chr(27)||'['||split_part(ink,';48;2;',1)||'m'
 WHEN glyph=chr(9600) AND split_part(ink,';48;2;',1)=split_part(prev,';48;2;',1)
 THEN chr(27)||'[48;2;'||split_part(ink,';48;2;',2)||'m'
 ELSE chr(27)||'['||ink||'m' END||glyph,'' ORDER BY col) line
 FROM runs GROUP BY rownum
)
SELECT CASE WHEN hw=119 AND NOT use_ascii AND NOT dither AND current_setting('game.indexed',true)='1'
 THEN (SELECT line FROM indexed_lines)
 WHEN hw=119 AND NOT use_ascii AND NOT dither THEN (SELECT line FROM block_lines)
 ELSE (SELECT string_agg(line||chr(27)||'[0m','|' ORDER BY rownum) FROM lines) END FROM camera
$$;
