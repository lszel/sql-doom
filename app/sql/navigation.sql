-- SPDX-License-Identifier: GPL-2.0-only
-- SQL DOOM port, 2026-12-27. See NOTICE.md for changes and original credits.
-- Retire the experimental sector planner on upgrades.
DROP FUNCTION IF EXISTS game.route_step(text,point,point);
DROP FUNCTION IF EXISTS game.detour(text,point,float8);
DROP MATERIALIZED VIEW IF EXISTS game.routes;

-- P_NewChaseDir: east=0, north=2, west=4, south=6. NULL is DI_NODIR.
DROP FUNCTION IF EXISTS game.chase_step(text,point,point,int,int,int);
CREATE OR REPLACE FUNCTION game.chase_try(player_id text,origin point,target point,
 old_dir int,remaining int,roll int)
RETURNS TABLE(dest point,dir int,ticks int,gate int,draws int) LANGUAGE SQL STABLE SET jit=off AS $$
 WITH delta AS (
 SELECT game.fx(target[0]-origin[0]) dx,game.fx(target[1]-origin[1]) dy,(old_dir+4)%8 reverse_dir
 ), axes AS (
 SELECT *,CASE WHEN dx>655360 THEN 0 WHEN dx< -655360 THEN 4 END xdir,
 CASE WHEN dy>655360 THEN 2 WHEN dy< -655360 THEN 6 END ydir,
 game.random_byte(roll+1)>200 OR abs(dy)>abs(dx) swap FROM delta
 ), choices AS (
 SELECT *,CASE WHEN xdir IS NOT NULL AND ydir IS NOT NULL
 THEN CASE WHEN xdir=0 AND ydir=6 THEN 7 ELSE (xdir+ydir)/2 END END diagonal
 FROM axes
 ), ordered AS (
 SELECT d,min(n) priority FROM choices CROSS JOIN LATERAL unnest(
 ARRAY[CASE WHEN remaining>0 THEN old_dir END,diagonal,
 CASE WHEN swap THEN ydir ELSE xdir END,CASE WHEN swap THEN xdir ELSE ydir END,old_dir]
 || CASE WHEN (game.random_byte(roll+2)&1)>0 THEN ARRAY[0,1,2,3,4,5,6,7] ELSE ARRAY[7,6,5,4,3,2,1,0] END
 || ARRAY[reverse_dir]) WITH ORDINALITY t(d,n)
 WHERE d IS NOT NULL AND (d IS DISTINCT FROM reverse_dir OR n=14)
 GROUP BY d ORDER BY min(n)
 ), probes AS (
 SELECT d,priority,game.fx_point(game.fx(origin[0])+8*(ARRAY[65536,47000,0,-47000,-65536,-47000,0,47000])[d+1],
 game.fx(origin[1])+8*(ARRAY[0,47000,65536,47000,0,-47000,-65536,-47000])[d+1]) p FROM ordered
 )
 SELECT CASE WHEN door.id IS NULL THEN p ELSE origin END,d,
 CASE WHEN priority=1 THEN remaining-1 ELSE game.random_byte(roll+used)&15 END,door.id,used
 FROM probes CROSS JOIN LATERAL (SELECT CASE WHEN priority=1 THEN 0 WHEN priority=2 THEN 1 WHEN priority<=5 THEN 2 ELSE 3 END used) u LEFT JOIN LATERAL (
 SELECT m.gate id FROM game.manual_doors m JOIN game.boundaries b ON b.door=m.gate
 LEFT JOIN game.door_state u ON u.sid=player_id AND u.gate=m.gate
 WHERE b.segment ?# lseg(origin,p) AND coalesce(u.gap,0)<56 LIMIT 1
 ) door ON true
 WHERE (door.id IS NOT NULL OR game.move(origin,p,player_id)~=p)
 AND (abs(p[0]-target[0])>=36 OR abs(p[1]-target[1])>=36)
 LIMIT 1
$$;
