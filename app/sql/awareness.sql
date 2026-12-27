-- SPDX-License-Identifier: GPL-2.0-only
-- SQL DOOM port, 2026-12-27. See NOTICE.md for changes and original credits.
-- Test the ray from the player's eye to the target's torso against each
-- crossed opening. A lower platform no longer lets bullets pass a high sill.
CREATE OR REPLACE FUNCTION game.sight(eye point,sector_id int,target point,player_id text)
RETURNS boolean LANGUAGE SQL STABLE SET jit=off AS $$
 WITH crossings AS MATERIALIZED (
 SELECT p.door,p.opaque,CASE p.door WHEN p.f THEN ghi WHEN p.g THEN fhi ELSE least(fhi,ghi) END top_z,greatest(coalesce(u.altitude,flo),coalesce(v.altitude,glo)) bottom_z,
 CASE WHEN p.door=p.f THEN flo ELSE glo END gate_base,
 (((game.fx(p.ax-eye[0])*p.dy::bigint-game.fx(p.ay-eye[1])*p.dx::bigint)<<16)/
 nullif(game.fx(target[0]-eye[0])*p.dy::bigint-game.fx(target[1]-eye[1])*p.dx::bigint,0)) fraction
 FROM game.portals p LEFT JOIN game.floor_state u ON u.sid=player_id AND u.zone=p.f
 LEFT JOIN game.floor_state v ON v.sid=player_id AND v.zone=p.g WHERE p.segment ?# lseg(eye,target)
 ), heights AS MATERIALIZED (
 SELECT coalesce(u.altitude,origin.floor_z)+41 src,coalesce(v.altitude,dest.floor_z)+30 dst FROM game.regions origin
 JOIN game.regions dest ON dest.id=(SELECT game.region(target))
 LEFT JOIN game.floor_state u ON u.sid=player_id AND u.zone=origin.id
 LEFT JOIN game.floor_state v ON v.sid=player_id AND v.zone=dest.id WHERE origin.id=sector_id
 )
 SELECT CASE WHEN NOT EXISTS(SELECT FROM crossings) THEN true
 WHEN EXISTS(SELECT FROM crossings WHERE opaque) THEN false
 ELSE NOT EXISTS (
 SELECT FROM crossings CROSS JOIN heights
 LEFT JOIN game.door_gap(eye,player_id) d ON d.gate=door
 WHERE (src::bigint<<16)+fraction*(dst-src) NOT BETWEEN (bottom_z::bigint<<16) AND (least(top_z,gate_base+gap)::bigint<<16)
 ) END
$$;

-- P_LookForPlayers: rear half-plane except within approximate melee range.
CREATE OR REPLACE FUNCTION game.in_view(origin point, facing int, target point)
RETURNS boolean LANGUAGE SQL STABLE STRICT AS $$
 SELECT dx*cx+dy*sy>=0
 OR greatest(abs(dx),abs(dy))+(least(abs(dx),abs(dy))>>1)<=4194304
 FROM (SELECT game.fx(target[0]-origin[0]) dx,game.fx(target[1]-origin[1]) dy) d
 JOIN game.directions ON angle_id=((facing%360)+360)%360
$$;

-- P_RecursiveSound: a route can cross at most one ML_SOUNDBLOCK line.
\if :compile
CREATE TEMP VIEW level_source AS
 SELECT DISTINCT l.src,l.dst,(e.flags&64)>>6 cost
 FROM game.boundaries b JOIN game.edge e ON e.level=(SELECT code FROM game.stage) AND e.id=b.id
 CROSS JOIN LATERAL (VALUES (b.front_sector,b.back_sector),(b.back_sector,b.front_sector)) l(src,dst)
 WHERE l.src<>l.dst AND (e.flags&4)<>0;
\set cache sound_links
\ir cache.sql
\endif

CREATE OR REPLACE FUNCTION game.audible(player_id text, start_zone int)
RETURNS SETOF int LANGUAGE SQL STABLE SET jit=off AS $$
 WITH RECURSIVE heights AS MATERIALIZED (
 SELECT r.id,coalesce(f.altitude,r.floor_z) bottom_z,coalesce(r.floor_z+d.gap,r.ceiling_z) top_z
 FROM game.regions r LEFT JOIN game.floor_state f ON f.zone=r.id AND f.sid=player_id
 LEFT JOIN game.door_state d ON d.gate=r.id AND d.sid=player_id
 ), openings AS MATERIALIZED (
 SELECT l.* FROM game.sound_links l JOIN heights a ON a.id=l.src JOIN heights b ON b.id=l.dst
 WHERE greatest(a.bottom_z,b.bottom_z)<least(a.top_z,b.top_z)
 ), flood(zone,spent) AS (
 SELECT start_zone,0
 UNION
 SELECT o.dst,f.spent+o.cost FROM flood f JOIN openings o ON o.src=f.zone WHERE f.spent+o.cost<=1
 )
 SELECT DISTINCT zone FROM flood
$$;

CREATE OR REPLACE FUNCTION game.noise_alert(player_id text) RETURNS void LANGUAGE SQL SET jit=off AS $$
 WITH source AS MATERIALIZED (
 SELECT * FROM game.run WHERE id=player_id AND mode='play' AND ready_tick<=elapsed
 ), heard AS MATERIALIZED (
 SELECT game.audible(player_id,sector) zone FROM source
 )
 UPDATE game.actor a SET alert=true,last_seen=h.pos,next_attack=h.elapsed+42
 FROM source h,game.catalog t
 WHERE a.sid=h.id AND a.hp>0 AND NOT a.alert AND t.id=a.obj AND t.directional
 AND game.region(a.pos) IN (SELECT zone FROM heard)
 AND ((t.flags&8)=0 OR game.sight(h.pos,h.sector,a.pos,player_id))
$$;
