-- SPDX-License-Identifier: GPL-2.0-only
-- SQL DOOM port, 2026-12-27. See NOTICE.md for changes and original credits.
-- DR normal (linedef special 1): two units per tic, 150 tics at the top.
\if :compile
CREATE TEMP VIEW level_source AS
 SELECT b.door gate,min(r.ceiling_z)-d.floor_z-4 height
 FROM game.boundaries b JOIN game.edge e ON e.level=(SELECT code FROM game.stage) AND e.id=b.id
 JOIN game.regions r ON r.id=b.front_sector JOIN game.regions d ON d.id=b.door
 WHERE e.special=1 GROUP BY b.door,d.floor_z;
\set cache manual_doors
\ir cache.sql
\endif

-- Locked DR doors can be opened by the player with IDKFA, never by monsters.
CREATE OR REPLACE VIEW game.locked_doors AS
 SELECT b.door gate,min(r.ceiling_z)-d.floor_z-4 height
 FROM game.boundaries b JOIN game.edge e ON e.id=b.id
 JOIN game.regions r ON r.id=b.front_sector JOIN game.regions d ON d.id=b.door
 WHERE e.special IN (26,27,28) GROUP BY b.door,d.floor_z;

CREATE OR REPLACE VIEW game.gates AS
 SELECT gate,height,2 AS speed,false AS stay FROM game.manual_doors
 UNION ALL SELECT gate,height,2,false FROM game.locked_doors
 UNION ALL SELECT zone,destination,speed,special=109 FROM game.triggers WHERE special IN (63,109);

CREATE OR REPLACE FUNCTION game.use_door(player_id text) RETURNS void LANGUAGE SQL SET jit=off AS $$
 WITH nearby AS (
 SELECT r.id,b.door FROM game.run r JOIN game.boundaries b ON b.door IS NOT NULL AND box((b.segment)[0],(b.segment)[1]) && box(r.pos-point(64,64),r.pos+point(64,64))
 AND game.map_gap2(r.pos,b.segment)<=(64::bigint*64<<32)
 JOIN (SELECT gate,false locked FROM game.manual_doors UNION ALL SELECT gate,true FROM game.locked_doors) d ON d.gate=b.door AND (NOT d.locked OR r.all_keys)
 CROSS JOIN LATERAL (SELECT game.map_nearest(r.pos,b.segment) pt) closest
 WHERE r.id=player_id AND r.mode='play'
 AND NOT EXISTS(SELECT FROM game.boundaries w WHERE w.barrier
 AND w.segment ?# lseg(r.pos,closest.pt))
 ORDER BY game.map_gap2(r.pos,b.segment) LIMIT 1
 ), opened AS (
 INSERT INTO game.door_state(sid,gate,gap,direction)
 SELECT id,door,0,1 FROM nearby
 ON CONFLICT(sid,gate) DO UPDATE SET direction=CASE WHEN game.door_state.direction=-1 THEN 1 ELSE -1 END,wait_ticks=0
 RETURNING sid,direction
 )
 UPDATE game.run SET message=CASE WHEN direction=1 THEN 'OPENING DOOR' ELSE 'CLOSING DOOR' END,
 message_until=clock_timestamp()+interval '600 ms' FROM opened WHERE id=sid
$$;

CREATE OR REPLACE FUNCTION game.tick_doors(player_id text) RETURNS void LANGUAGE SQL SET jit=off AS $$
 WITH moving AS MATERIALIZED (
 SELECT s.*,d.height,d.speed,d.stay, s.direction=-1 AND s.gap<=56 AND
 (r.sector=s.gate OR EXISTS(
 SELECT FROM game.boundaries b WHERE b.door=s.gate AND (game.map_gap2(r.pos,b.segment)<(16::bigint*16<<32) OR
 EXISTS(SELECT FROM game.actor a WHERE a.sid=s.sid AND a.hp>0 AND
 (game.map_gap2(a.pos,b.segment)<(16::bigint*16<<32) OR (game.map_gap2(a.pos,b.segment)<=(32::bigint*32<<32) AND game.region(a.pos)=s.gate)))))
 ) blocked
 FROM game.door_state s JOIN game.gates d USING(gate)
 JOIN game.run r ON r.id=s.sid WHERE s.sid=player_id AND r.mode='play' AND (s.direction<>0 OR s.wait_ticks>0)
 ), next_step AS (
 SELECT *,CASE WHEN blocked THEN gap ELSE greatest(0,least(height,gap+direction*speed)) END opening FROM moving
 ), closed AS (
 DELETE FROM game.door_state s USING next_step n WHERE s.sid=n.sid AND s.gate=n.gate AND n.opening=0
 )
 UPDATE game.door_state s SET gap=n.opening,
 direction=CASE WHEN n.blocked THEN 1 WHEN n.direction=1 AND n.opening=n.height THEN 0
 WHEN n.direction=0 AND n.wait_ticks<=1 THEN -1 ELSE n.direction END,
 wait_ticks=CASE WHEN n.direction=1 AND n.opening=n.height AND NOT n.stay THEN 150 ELSE greatest(0,n.wait_ticks-1) END
 FROM next_step n WHERE s.sid=n.sid AND s.gate=n.gate AND n.opening>0
$$;

CREATE OR REPLACE FUNCTION game.blocking_door(player_id text,a point,b point,required int)
RETURNS boolean LANGUAGE SQL STABLE AS $$
 SELECT EXISTS(SELECT FROM game.boundaries w
 LEFT JOIN game.door_state s ON s.sid=player_id AND s.gate=w.door
 WHERE w.door IS NOT NULL AND coalesce(s.gap,0)<required AND w.segment ?# lseg(a,b))
$$;
CREATE OR REPLACE FUNCTION game.move(origin point,destination point,player_id text)
RETURNS point LANGUAGE SQL STABLE SET jit=off AS $$
 WITH candidate AS MATERIALIZED (SELECT game.move(origin,destination) p)
 SELECT CASE WHEN game.blocking_door(player_id,origin,p,56) OR game.floor_blocks(player_id,origin,p,56) THEN origin ELSE p END FROM candidate
$$;
