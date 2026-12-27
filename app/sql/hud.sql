-- SPDX-License-Identifier: GPL-2.0-only
-- SQL DOOM port, 2026-12-27. See NOTICE.md for changes and original credits.
SET LOCAL search_path=game,wad,public;
CREATE MATERIALIZED VIEW IF NOT EXISTS game.hud_art AS
WITH RECURSIVE patches AS MATERIALIZED (
 SELECT DISTINCT ON (name) name,data FROM wad.lump WHERE kind='hud'
 ORDER BY name,idx DESC
), runs(name,x,p) AS (
 SELECT name,x,le32(data,8+4*x) FROM patches CROSS JOIN LATERAL generate_series(0,u(data,0)-1) x
 UNION ALL
 SELECT r.name,r.x,r.p+4+get_byte(data,r.p+1) FROM runs r JOIN patches USING(name)
 WHERE get_byte(data,r.p)<>255
), ink AS MATERIALIZED (
 SELECT name,x,get_byte(data,p)+j y,get_byte(data,p+3+j) color
 FROM runs JOIN patches USING(name)
 CROSS JOIN LATERAL generate_series(0,CASE WHEN get_byte(data,p)=255 THEN -1 ELSE get_byte(data,p+1)-1 END) j
), scaled AS (
 SELECT name,x*tw/u(p.data,0) cx,y*th/u(p.data,2) py,
   round(avg(get_byte(l.data,3*color)))||';'||round(avg(get_byte(l.data,3*color+1)))||';'||round(avg(get_byte(l.data,3*color+2))) rgb
 FROM ink JOIN patches p USING(name)
 CROSS JOIN LATERAL (SELECT CASE name WHEN 'STBAR' THEN 77 ELSE 10 END tw,10 th) dims
 CROSS JOIN (SELECT data FROM wad.lump WHERE name='PLAYPAL') l
 GROUP BY 1,2,3
), halves AS (
 SELECT name,cx,py/2 cy,max(rgb) FILTER(WHERE py%2=0) top_rgb,max(rgb) FILTER(WHERE py%2=1) bottom_rgb
 FROM scaled GROUP BY 1,2,3
)
SELECT name,cx,cy,'38;2;'||coalesce(top_rgb,bottom_rgb)||';48;2;'||coalesce(bottom_rgb,top_rgb) style FROM halves;
SET LOCAL search_path=public;

-- 3 by 5 red digits, two pixel rows per terminal cell.
CREATE OR REPLACE FUNCTION game.digits(value text, y int) RETURNS text LANGUAGE sql IMMUTABLE AS $$
 WITH font AS (
 SELECT ord, (ARRAY['111101101101111','010110010010111','111001111100111','111001111001111',
 '101101111001001','111100111001111','111100111101111','111001001001001','111101111101111',
 '111101111001111','101001010100101','000000000000000'])[strpos('0123456789% ',ch)] bits
 FROM unnest(string_to_array(value,NULL)) WITH ORDINALITY t(ch,ord)
 ), digits AS (
 SELECT ord,string_agg((ARRAY[' ',chr(9600),chr(9604),chr(9608)])
 [1+substr(bits||'000',6*y+x,1)::int+2*substr(bits||'000',6*y+x+3,1)::int],'' ORDER BY x) digit
 FROM font CROSS JOIN generate_series(1,3) x GROUP BY ord
 )
 SELECT string_agg(digit,' ' ORDER BY ord) FROM digits
$$;

CREATE OR REPLACE FUNCTION game.live_hud(face int, ammo int, hp int, armor int,bullets int,shells int,shotgun boolean,view_name text)
RETURNS text LANGUAGE SQL STABLE AS $$
 WITH panel AS (
 SELECT chr(27)||'[38;2;255;52;38;48;2;56;51;49m' red,
 chr(27)||'[38;2;220;211;187;48;2;58;54;51m' label,
 chr(27)||'[38;2;255;204;58;48;2;41;37;35m' gold,
 chr(27)||'[38;2;22;19;18;48;2;119;110;98m'||chr(9612) sep
 ), portrait AS (
 SELECT b.cy,string_agg(chr(27)||'['||coalesce(f.style,b.style)||'m'||chr(9600),'' ORDER BY b.cx) head
 FROM (SELECT * FROM game.hud_art WHERE name='STBAR' AND cx BETWEEN 36 AND 45) b
 LEFT JOIN (SELECT * FROM game.hud_art WHERE name=CASE WHEN hp=0 THEN 'STFDEAD0'
 ELSE (CASE face WHEN 3 THEN 'STFOUCH' WHEN 4 THEN 'STFKILL' WHEN 5 THEN 'STFEVL' ELSE 'STFST' END)||
 greatest(0,least(4,(100-hp)/20))||CASE WHEN face<3 THEN face::text ELSE '' END END) f ON f.cx=b.cx-36 AND f.cy=b.cy
 GROUP BY b.cy
 ), lines AS (
 SELECT cy,
 CASE WHEN cy=0 THEN chr(27)||'[38;2;165;157;142;48;2;75;70;65m'||repeat(chr(9600),38)||head||chr(27)||'[38;2;165;157;142;48;2;75;70;65m'||CASE WHEN view_name IS NULL THEN repeat(chr(9600),29)
 ELSE repeat(chr(9600),3)||gold||rpad('  VIEW  '||view_name,23)||chr(27)||'[38;2;165;157;142;48;2;75;70;65m'||repeat(chr(9600),3) END
 ELSE
 CASE WHEN cy=4 THEN label||'   AMMO    ' ELSE red||game.digits(lpad(ammo::text,3),cy-1) END||sep||
 CASE WHEN cy=4 THEN label||'    HEALTH     ' ELSE red||game.digits(lpad(hp::text,3)||'%',cy-1) END||sep||
 CASE cy WHEN 1 THEN gold||'  2'||CASE WHEN shotgun THEN gold ELSE label END||' 3'||label||' 4  ' WHEN 3 THEN label||'  5 6 7  ' WHEN 4 THEN label||'  ARMS   ' ELSE label||'         ' END||sep||
 head||sep||
 CASE WHEN cy=4 THEN label||'     ARMOR     ' ELSE red||game.digits(lpad(armor::text,3)||'%',cy-1) END||sep||
 label||' '||sep||gold||
 CASE cy WHEN 1 THEN 'BUL'||lpad(bullets::text,3)||' 200' WHEN 2 THEN 'SHEL'||lpad(shells::text,2)||'  50' WHEN 3 THEN 'RCKT 0  50' ELSE 'CELL 0 300' END END line
 FROM portrait CROSS JOIN panel
 )
 SELECT string_agg(line||chr(27)||'[0m','|' ORDER BY cy) FROM lines
$$;

CREATE OR REPLACE FUNCTION game.live_hud(face int,ammo int,hp int,armor int,bullets int,shells int,shotgun boolean)
RETURNS text LANGUAGE SQL STABLE AS $$
 SELECT game.live_hud(face,ammo,hp,armor,bullets,shells,shotgun,NULL)
$$;

CREATE OR REPLACE FUNCTION game.hud(face int, ammo int, hp int, armor int)
RETURNS text LANGUAGE SQL STABLE AS $$ SELECT game.live_hud(face,ammo,hp,armor,ammo,0,false) $$;
