-- SPDX-License-Identifier: GPL-2.0-only
-- SQL DOOM port, 2026-12-27. See NOTICE.md for changes and original credits.
-- Compile tagged E1M1 lines once. Sector tags, not the order of the
-- sidedefs, link a trigger to a potentially distant sector.
\if :compile
CREATE TEMP VIEW level_source AS
WITH sectors AS MATERIALIZED (SELECT * FROM game.sector WHERE level=(SELECT code FROM game.stage)),
targets AS (
 SELECT e.id line,e.special,e.tag,s.id zone,s.floor_z base,
 min(n.floor_z) low,max(n.floor_z) high,min(n.ceiling_z)-s.floor_z-4 headroom
 FROM game.edge e
 JOIN sectors s ON e.tag=s.tag
 JOIN game.boundaries j ON s.id IN (j.front_sector,j.back_sector)
 JOIN sectors n ON n.id<>s.id AND n.id IN (j.front_sector,j.back_sector)
 WHERE e.level=(SELECT code FROM game.stage) AND e.special IN (36,38,63,88,109)
 GROUP BY e.id,e.special,e.tag,s.id,s.floor_z
)
SELECT line,special,tag,b.segment,zone,base,
 CASE special WHEN 36 THEN CASE WHEN high=base THEN base ELSE high+8 END
 WHEN 38 THEN least(low,base) WHEN 88 THEN least(low,base) ELSE headroom END destination,
 CASE special WHEN 36 THEN 4 WHEN 38 THEN 1 WHEN 88 THEN 4 WHEN 109 THEN 8 ELSE 2 END speed
FROM targets JOIN game.boundaries b ON b.id=targets.line;
\set cache triggers
\ir cache.sql
\endif

-- Missing row means fully closed. Never share moving sectors between runs.
CREATE UNLOGGED TABLE IF NOT EXISTS game.door_state(
 sid text REFERENCES game.run ON DELETE CASCADE,
 gate int, gap int NOT NULL CHECK(gap>=0),
 direction int NOT NULL CHECK(direction BETWEEN -1 AND 1),
 wait_ticks int NOT NULL DEFAULT 0, PRIMARY KEY(sid,gate)
);

-- Keep a completed, single-use floor in the lowered position. A lift
-- returns to its start and removes its state, permitting another trip.
CREATE UNLOGGED TABLE IF NOT EXISTS game.floor_state (
 sid text REFERENCES game.run ON DELETE CASCADE,
 zone int,altitude int NOT NULL,direction int NOT NULL CHECK(direction BETWEEN -1 AND 1),
 wait_ticks int NOT NULL DEFAULT 0,PRIMARY KEY(sid,zone)
);
CREATE UNLOGGED TABLE IF NOT EXISTS game.button (
 sid text REFERENCES game.run ON DELETE CASCADE,line int,until_tick int NOT NULL,PRIMARY KEY(sid,line)
);

-- A crossing needs a change of side. The half-open test assigns a point
-- exactly on the line to one side even across two consecutive moves.
CREATE OR REPLACE FUNCTION game.cross_lines(player_id text,a point,b point)
RETURNS void LANGUAGE SQL SET jit=off AS $$
 WITH crossed AS MATERIALIZED (
 SELECT t.* FROM game.triggers t
 CROSS JOIN LATERAL (SELECT (segment)[0] anchor,(segment)[1]-(segment)[0] v) line
 WHERE t.special<>63 AND segment ?# lseg(a,b) AND
 ((v[0]*(a[1]-anchor[1])-v[1]*(a[0]-anchor[0])>0)<>
  (v[0]*(b[1]-anchor[1])-v[1]*(b[0]-anchor[0])>0))
 ), opened AS (
 INSERT INTO game.door_state(sid,gate,gap,direction)
 SELECT player_id,zone,0,1 FROM crossed WHERE special=109 ON CONFLICT DO NOTHING
 ), lowered AS (
 INSERT INTO game.floor_state(sid,zone,altitude,direction)
 SELECT player_id,zone,base,-1 FROM crossed WHERE special IN (36,38,88)
 ON CONFLICT DO NOTHING RETURNING zone
 )
 UPDATE game.run SET message=CASE t.special WHEN 88 THEN 'LIFT ACTIVATED'
 WHEN 36 THEN 'A PASSAGE OPENS' ELSE 'FLOOR LOWERING' END,
 message_until=clock_timestamp()+interval '1400 milliseconds'
 FROM lowered l JOIN crossed t USING(zone) WHERE id=player_id
$$;

CREATE OR REPLACE FUNCTION game.tick_floors(player_id text)
RETURNS void LANGUAGE SQL SET jit=off AS $$
 WITH next_step AS MATERIALIZED (
 SELECT f.sid,f.zone,f.direction,f.wait_ticks,t.special,t.destination,t.base,
 CASE f.direction WHEN -1 THEN greatest(t.destination,f.altitude-t.speed)
 WHEN 1 THEN least(t.base,f.altitude+t.speed) ELSE f.altitude END z
 FROM game.floor_state f JOIN game.triggers t ON t.zone=f.zone
 JOIN game.run r ON r.id=f.sid WHERE f.sid=player_id AND r.mode='play'
 AND (f.direction<>0 OR f.wait_ticks>0)
 ), returned AS (
 DELETE FROM game.floor_state f USING next_step n
 WHERE f.sid=n.sid AND f.zone=n.zone AND n.direction=1 AND n.z=n.base
 )
 UPDATE game.floor_state f SET altitude=n.z,
 direction=CASE WHEN n.direction=-1 AND n.z=n.destination THEN 0
 WHEN n.direction=0 AND n.wait_ticks=1 THEN 1 ELSE n.direction END,
 wait_ticks=CASE WHEN n.special=88 AND n.direction=-1 AND n.z=n.destination THEN 105
 ELSE greatest(0,n.wait_ticks-1) END
 FROM next_step n WHERE f.sid=n.sid AND f.zone=n.zone AND NOT(n.direction=1 AND n.z=n.base)
$$;

CREATE OR REPLACE FUNCTION game.press_switch(player_id text)
RETURNS void LANGUAGE SQL SET jit=off AS $$
 WITH pressed AS (
 SELECT r.id,r.elapsed,t.line,t.zone FROM game.run r CROSS JOIN game.triggers t
 CROSS JOIN LATERAL (SELECT r.pos ## t.segment pt) near_pt
 WHERE r.id=player_id AND r.mode='play' AND t.special=63 AND game.map_gap2(r.pos,t.segment)<=(64::bigint*64<<32)
 AND NOT EXISTS(SELECT FROM game.boundaries w WHERE w.barrier AND w.segment ?# lseg(r.pos,pt))
 ), opened AS (
 INSERT INTO game.door_state(sid,gate,gap,direction)
 SELECT id,zone,0,1 FROM pressed ON CONFLICT DO NOTHING RETURNING sid,gate
 ), lit AS (
 INSERT INTO game.button(sid,line,until_tick)
 SELECT sid,line,elapsed+35 FROM opened JOIN pressed ON id=sid AND zone=gate
 ON CONFLICT(sid,line) DO UPDATE SET until_tick=excluded.until_tick RETURNING sid
 )
 UPDATE game.run SET message='COURTYARD DOOR OPENING',message_until=clock_timestamp()+interval '2 seconds'
 FROM lit WHERE id=sid
$$;

-- Cache only those boundaries where a tagged sector can change height.
\if :compile
CREATE TEMP VIEW level_source AS
SELECT b.id,b.segment,b.front_sector f,b.back_sector g,
 a.floor_z flo,z.floor_z glo,
 CASE WHEN a.floor_z=a.ceiling_z THEN a.floor_z+coalesce(da.destination,72) ELSE a.ceiling_z END fhi,
 CASE WHEN z.floor_z=z.ceiling_z THEN z.floor_z+coalesce(dz.destination,72) ELSE z.ceiling_z END ghi
FROM game.boundaries b JOIN game.regions a ON a.id=b.front_sector JOIN game.regions z ON z.id=b.back_sector
LEFT JOIN game.triggers da ON da.zone=a.id LEFT JOIN game.triggers dz ON dz.zone=z.id
WHERE NOT b.barrier AND (da.zone IS NOT NULL OR dz.zone IS NOT NULL);
\set cache moving_edges
\ir cache.sql
\endif

CREATE OR REPLACE FUNCTION game.floor_blocks(player_id text,a point,b point,body int)
RETURNS boolean LANGUAGE SQL STABLE SET jit=off AS $$
 SELECT EXISTS(
 SELECT FROM game.moving_edges e
 LEFT JOIN game.floor_state u ON u.sid=player_id AND u.zone=e.f
 LEFT JOIN game.floor_state v ON v.sid=player_id AND v.zone=e.g
 CROSS JOIN LATERAL (SELECT coalesce(u.altitude,e.flo) lo,coalesce(v.altitude,e.glo) other,
 (segment)[1]-(segment)[0] line) levels
 WHERE e.segment ?# lseg(a,b) AND
 (least(fhi,ghi)-greatest(lo,other)<body OR
 CASE WHEN line[0]*(b[1]-a[1])-line[1]*(b[0]-a[0])>0 THEN other-lo ELSE lo-other END>24)
 )
$$;

-- Scroll the front sidedef of special 48 by one texel each game tic.
\if :compile
CREATE TEMP VIEW level_source AS
 SELECT b.id,b.segment,b.front_sector FROM game.boundaries b JOIN game.edge e ON e.id=b.id
 WHERE e.level=(SELECT code FROM game.stage) AND e.special=48;
\set cache scrollers
\ir cache.sql
\endif
