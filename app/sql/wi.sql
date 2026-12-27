-- SPDX-License-Identifier: GPL-2.0-only
-- SQL DOOM port, 2026-12-27. See NOTICE.md for changes and original credits.
-- Episode 1 intermission patches from the player's IWAD (wi_stuff.c).
SELECT to_regclass('game.wi_pixels') IS NULL AS import_wi \gset
\if :import_wi
 SET LOCAL search_path=wad,public;
 SELECT to_regclass('pg_temp.directory') IS NULL AS need_directory \gset
 \if :need_directory
  \ir directory.sql
 \endif
 INSERT INTO wad.lump(idx,kind,name,data)
 SELECT idx,'intermission',name,pg_read_binary_file(:'iwad',pos,size)
 FROM directory WHERE name ~ '^WI(MAP0|A00[0-9]0[0-2]|LV0[01]|F|ENTER|OST[KI]|SCRT2|TIME|PAR|NUM[0-9]|PCNT|COLON|SUCKS|SPLAT|URH0)$'
 ON CONFLICT DO NOTHING;
 CREATE MATERIALIZED VIEW game.wi_pixels AS
 WITH RECURSIVE art AS MATERIALIZED (
 SELECT name,data||''::bytea b FROM wad.lump WHERE kind='intermission'
 ), posts(name,x,p) AS (
 SELECT name,x,wad.le32(b,8+4*x) FROM art CROSS JOIN LATERAL generate_series(0,wad.u(b,0)-1) x
 UNION ALL
 SELECT name,x,p+4+get_byte(b,p+1) FROM posts JOIN art USING(name) WHERE get_byte(b,p)<>255
 )
 SELECT name,x-wad.s(b,4) x,get_byte(b,p)+j-wad.s(b,6) y,get_byte(b,p+3+j) idx
 FROM posts JOIN art USING(name) CROSS JOIN LATERAL
 generate_series(0,CASE WHEN get_byte(b,p)=255 THEN -1 ELSE get_byte(b,p+1)-1 END) j;
 CREATE INDEX ON game.wi_pixels(name);
 ANALYZE game.wi_pixels;
 -- Background samples for both halves of each terminal cell.
 CREATE MATERIALIZED VIEW game.wi_background AS
 SELECT w,h,col,py,p.idx FROM (VALUES (77,52),(103,60),(159,100),(239,148)) size(w,h)
 CROSS JOIN LATERAL generate_series(0,w-1) col CROSS JOIN LATERAL generate_series(0,h-1) py
 JOIN game.wi_pixels p ON p.name='WIMAP0' AND p.x=(2*col+1)*160/w AND p.y=(2*py+1)*100/h;
 CREATE INDEX ON game.wi_background(w);
 ANALYZE game.wi_background;
 SET LOCAL search_path=public;
\endif

CREATE UNLOGGED TABLE IF NOT EXISTS game.intermission (
 sid text PRIMARY KEY REFERENCES game.run ON DELETE CASCADE,
 started timestamptz NOT NULL DEFAULT clock_timestamp(), entering timestamptz,
 fast boolean NOT NULL DEFAULT false, kills int,items int,secrets int,seconds int,par int
);
CREATE OR REPLACE FUNCTION game.wi_start(player_id text) RETURNS void LANGUAGE SQL AS $$
 INSERT INTO game.intermission(sid,kills,items,secrets,seconds,par)
 SELECT r.id,100*r.kills/greatest(1,monsters),100*collected/greatest(1,total),
 100*cardinality(r.secrets)/greatest(1,(SELECT count(*) FROM game.regions WHERE special=9)),
 r.elapsed/35,CASE game.level_id() WHEN 1 THEN 30 WHEN 2 THEN 75 END
 FROM game.run r JOIN game.difficulty d ON d.sid=r.id
 CROSS JOIN LATERAL (
 SELECT count(*) FILTER(WHERE directional) monsters,
 count(*) FILTER(WHERE bonus) total,count(*) FILTER(WHERE bonus AND id=ANY(r.taken)) collected
 FROM (SELECT id,directional,type IN (2013,2014,2015,2023) bonus FROM game.catalog WHERE flags&d.skill<>0) things
 ) tally WHERE r.id=player_id AND r.mode='won'
 ON CONFLICT DO NOTHING;
 DELETE FROM game.held WHERE sid=player_id;
$$;

-- Original single-player pacing: a 35-tic pause before each counter,
-- two percentage points or three seconds per tic starting at -1.
CREATE OR REPLACE FUNCTION game.wi_counts(i game.intermission,t int)
RETURNS TABLE(k int,b int,s int,tm int,par_time int,done boolean) LANGUAGE SQL IMMUTABLE AS $$
 WITH offsets AS (
 SELECT t-35 a,t-70-(i.kills+2)/2 b0
 ), stages AS (
 SELECT *,b0-35-(i.items+2)/2 c,b0-70-(i.items+2)/2-(i.secrets+2)/2 d FROM offsets
 )
 SELECT CASE WHEN i.fast THEN i.kills WHEN a>0 THEN least(i.kills,2*a-1) END,
 CASE WHEN i.fast THEN i.items WHEN b0>0 THEN least(i.items,2*b0-1) END,
 CASE WHEN i.fast THEN i.secrets WHEN c>0 THEN least(i.secrets,2*c-1) END,
 CASE WHEN i.fast THEN i.seconds WHEN d>0 THEN least(i.seconds,3*d-1) END,
 CASE WHEN i.fast THEN i.par WHEN d>0 THEN least(i.par,3*d-1) END,
 i.fast OR d>=(greatest(i.seconds,i.par)+3)/3+35 FROM stages
$$;
CREATE OR REPLACE FUNCTION game.wi_tics(started timestamptz) RETURNS int LANGUAGE SQL STABLE AS $$
 SELECT greatest(0,floor(extract(epoch FROM statement_timestamp()-started)*35)::int)
$$;
