-- SPDX-License-Identifier: GPL-2.0-only
-- SQL DOOM port, 2026-12-27. See NOTICE.md for changes and original credits.
\ir directory.sql
CREATE TEMP TABLE stage AS
WITH entries AS (
 SELECT *,max(name) FILTER (WHERE name ~ '^E[1-4]M[1-9]$') OVER (ORDER BY idx) level_name,
 sum(CASE name WHEN 'S_START' THEN 1 WHEN 'S_END' THEN -1 ELSE 0 END) OVER (ORDER BY idx) sprites,
 sum(CASE name WHEN 'P_START' THEN 1 WHEN 'P_END' THEN -1 ELSE 0 END) OVER (ORDER BY idx) patches,
 sum(CASE name WHEN 'F_START' THEN 1 WHEN 'F_END' THEN -1 ELSE 0 END) OVER (ORDER BY idx) flats
 FROM directory
), selected AS (
 SELECT *, CASE
 WHEN name IN ('THINGS','LINEDEFS','SIDEDEFS','VERTEXES','SEGS','SSECTORS','NODES','SECTORS','REJECT','BLOCKMAP') THEN 'map'
 WHEN name IN ('PLAYPAL','COLORMAP','PNAMES','TEXTURE1','TEXTURE2','TITLEPIC') THEN 'graphics'
 WHEN (name='STBAR' OR name ~ '^STF(ST[0-4][012]|(OUCH|KILL|EVL)[0-4]|DEAD0)$') THEN 'hud'
 WHEN sprites=1 THEN 'sprite' WHEN patches=1 THEN 'patch' WHEN flats=1 THEN 'flat' END kind
 FROM entries WHERE size>0
)
SELECT idx,kind,CASE WHEN kind='map' THEN level_name END level,name,
 pg_read_binary_file(:'iwad',pos,size) data FROM selected WHERE kind IS NOT NULL;
