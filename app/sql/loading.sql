-- SPDX-License-Identifier: GPL-2.0-only
-- SQL DOOM port, 2026-12-27. See NOTICE.md for changes and original credits.
\ir palette.sql
-- Existing installations may predate TITLEPIC. Only read the missing image.
SELECT NOT EXISTS(SELECT FROM lump WHERE name='TITLEPIC')
 AND (pg_stat_file(:'iwad',true)).size IS NOT NULL AS fetch_title \gset
\if :fetch_title
 SELECT to_regclass('pg_temp.directory') IS NULL AS need_directory \gset
 \if :need_directory
  \ir directory.sql
 \endif
 INSERT INTO lump SELECT idx,'graphics',NULL,name,pg_read_binary_file(:'iwad',pos,size)
 FROM directory WHERE name='TITLEPIC' ON CONFLICT DO NOTHING;
\endif

-- Replace the former block-only cache on existing installations.
SELECT EXISTS(SELECT FROM pg_attribute WHERE attrelid=to_regclass('game.title_rows')
 AND attname='dither_line' AND NOT attisdropped) AS sized_title \gset
\if :sized_title
\else
 DROP MATERIALIZED VIEW IF EXISTS game.title_rows;
\endif
CREATE OR REPLACE VIEW game.title_sizes(width,height) AS VALUES
 (77,22),(77,26),(103,30),(159,50),(239,74);

-- Average the original palette in each half-cell, once per installation.
CREATE MATERIALIZED VIEW IF NOT EXISTS game.title_rows AS
WITH RECURSIVE art AS MATERIALIZED (
 SELECT data||''::bytea b FROM lump WHERE name='TITLEPIC' ORDER BY idx DESC LIMIT 1
), posts(x,p) AS (
 SELECT x,le32(b,8+4*x) FROM art CROSS JOIN LATERAL generate_series(0,u(b,0)-1) x
 UNION ALL
 SELECT x,p+4+get_byte(b,p+1) FROM posts CROSS JOIN art WHERE get_byte(b,p)<>255
), pixels AS MATERIALIZED (
 SELECT x,get_byte(b,p)+j py,u(b,0) sw,u(b,2) sh,3*get_byte(b,p+3+j) k
 FROM posts CROSS JOIN art CROSS JOIN LATERAL
 generate_series(0,CASE WHEN get_byte(b,p)=255 THEN -1 ELSE get_byte(b,p+1)-1 END) j
), scaled AS (
 SELECT width,height,x*width/sw col,py*(height-2)*2/sh y,k
 FROM pixels CROSS JOIN game.title_sizes
), colors AS (
 SELECT width,height,col,y,round(avg(get_byte(pal,k)))||';'||round(avg(get_byte(pal,k+1)))||';'||round(avg(get_byte(pal,k+2))) rgb
 FROM scaled CROSS JOIN (SELECT substring(data,1,768) pal FROM lump WHERE name='PLAYPAL') palette
 GROUP BY width,height,col,y
), cells AS (
 SELECT width,height,col,y/2 row_id,max(rgb) FILTER(WHERE y%2=0) fg,max(rgb) FILTER(WHERE y%2=1) bg
 FROM colors GROUP BY width,height,col,y/2
), samples AS (
 SELECT *,string_to_array(fg,';')::int[] a,string_to_array(bg,';')::int[] b FROM cells
), shades AS (
 SELECT *,(3*a[1]+6*a[2]+a[3])/10 u,(3*b[1]+6*b[2]+b[3])/10 l FROM samples
), inks AS MATERIALIZED (
 SELECT *,game.ascii_ink(CASE WHEN u>=l THEN fg ELSE bg END) paint FROM shades
)
SELECT width,height,row_id,string_agg(chr(27)||'[38;2;'||coalesce(fg,'0;0;0')||';48;2;'||coalesce(bg,'0;0;0')||'m'||chr(9600),'' ORDER BY col)||chr(27)||'[0m' line,
 string_agg(game.art_ink(paint,NULL,col,row_id),'' ORDER BY col)||chr(27)||'[0m' ascii_line,
 string_agg(game.art_ink(paint,tile,col,row_id),'' ORDER BY col)||chr(27)||'[0m' dither_line
FROM inks JOIN game.dither_tiles ON lum=(u+l)/2 GROUP BY width,height,row_id;

CREATE OR REPLACE FUNCTION game.loading(w int,h int,stage int,caption text)
RETURNS text LANGUAGE SQL STABLE AS $$
 WITH layout AS (
 SELECT width,height,1+(w-width)/2 x,1+(h-height)/2 y,chr(27) esc,
 width*greatest(0,least(stage,5))/5 filled
 FROM game.title_sizes WHERE width<=w AND height<=h ORDER BY height DESC LIMIT 1
 )
 SELECT coalesce((
 SELECT CASE WHEN stage=1 THEN esc||'[2J'||coalesce((
 SELECT string_agg(esc||'['||(y+row_id)||';'||x||'H'||CASE game.initial_style() WHEN 'dither' THEN dither_line WHEN 'ascii' THEN ascii_line ELSE line END,'' ORDER BY row_id)
 FROM game.title_rows r WHERE r.width=l.width AND r.height=l.height),esc||'[HDOOM') ELSE '' END ||
 esc||'['||(y+height-2)||';'||x||'H'||esc||'[38;2;255;197;89;48;2;34;22;18m'||
 rpad((SELECT '  '||code||'   /   '||title FROM game.stage),width-40)||lpad(caption||'  ',40)||esc||'[0m'||
 esc||'['||(y+height-1)||';'||x||'H'||esc||'[38;2;208;56;22m'||repeat(chr(9608),filled)||
 esc||'[38;2;59;47;42m'||repeat(chr(9617),width-filled)||esc||'[0m'||esc||'[H'
 FROM layout l),caption)
$$;
