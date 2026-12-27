-- SPDX-License-Identifier: GPL-2.0-only
-- SQL DOOM port, 2026-12-27. See NOTICE.md for changes and original credits.
-- Only the connection streaming the picture owns the session. A second
-- connection accepts input and a third advances AI in short transactions.
CREATE UNLOGGED TABLE IF NOT EXISTS game.run (
 id text PRIMARY KEY, owner_pid int NOT NULL DEFAULT pg_backend_pid(),
 pos point NOT NULL, heading int NOT NULL, sector int NOT NULL,
 mode text NOT NULL DEFAULT 'play' CHECK(mode IN ('play','dead','won','quit','paused')),
 hp int NOT NULL DEFAULT 100, armor int NOT NULL DEFAULT 0,
 bullets int NOT NULL DEFAULT 50, shells int NOT NULL DEFAULT 0,
 weapon int NOT NULL DEFAULT 2, shotgun boolean NOT NULL DEFAULT false,
 taken int[] NOT NULL DEFAULT '{}', secrets int[] NOT NULL DEFAULT '{}',
 kills int NOT NULL DEFAULT 0, shots int NOT NULL DEFAULT 0, hits int NOT NULL DEFAULT 0,
 elapsed int NOT NULL DEFAULT 0, flash_until timestamptz, ready_at timestamptz,
 damage_until timestamptz, message text, message_until timestamptz,
 map_open boolean NOT NULL DEFAULT false, last_step timestamptz
);
ALTER TABLE game.run ADD COLUMN IF NOT EXISTS blue_armor boolean NOT NULL DEFAULT false;
ALTER TABLE game.run ADD COLUMN IF NOT EXISTS ready_tick int NOT NULL DEFAULT 0;
ALTER TABLE game.run ADD COLUMN IF NOT EXISTS attack_weapon int;
ALTER TABLE game.run
 ADD COLUMN IF NOT EXISTS cheat_text text NOT NULL DEFAULT '',
 ADD COLUMN IF NOT EXISTS cheat_until timestamptz,
 ADD COLUMN IF NOT EXISTS god boolean NOT NULL DEFAULT false,
 ADD COLUMN IF NOT EXISTS noclip boolean NOT NULL DEFAULT false,
 ADD COLUMN IF NOT EXISTS all_keys boolean NOT NULL DEFAULT false,
 ADD COLUMN IF NOT EXISTS berserk boolean NOT NULL DEFAULT false,
 ADD COLUMN IF NOT EXISTS map_power boolean NOT NULL DEFAULT false,
 ADD COLUMN IF NOT EXISTS reveal int NOT NULL DEFAULT 0,
 ADD COLUMN IF NOT EXISTS invuln_end int NOT NULL DEFAULT 0,
 ADD COLUMN IF NOT EXISTS suit_end int NOT NULL DEFAULT 0,
 ADD COLUMN IF NOT EXISTS shadow_end int NOT NULL DEFAULT 0,
 ADD COLUMN IF NOT EXISTS light_end int NOT NULL DEFAULT 0;
CREATE UNLOGGED TABLE IF NOT EXISTS game.visual (
 sid text PRIMARY KEY REFERENCES game.run ON DELETE CASCADE,
 ascii_mode boolean NOT NULL
);
ALTER TABLE game.visual ADD COLUMN IF NOT EXISTS dither boolean NOT NULL DEFAULT false;
CREATE UNLOGGED TABLE IF NOT EXISTS game.actor (
 sid text REFERENCES game.run ON DELETE CASCADE,
 obj int, pos point NOT NULL, angle int NOT NULL, hp int NOT NULL,
 alert boolean NOT NULL DEFAULT false, next_attack int DEFAULT 0,
 last_seen point, hurt_until timestamptz, PRIMARY KEY(sid,obj)
);

ALTER TABLE game.actor ADD COLUMN IF NOT EXISTS movedir int,
 ADD COLUMN IF NOT EXISTS movecount int DEFAULT 0,
 ADD COLUMN IF NOT EXISTS next_move int DEFAULT 0,
 ADD COLUMN IF NOT EXISTS attack_start int,
 ADD COLUMN IF NOT EXISTS pain_end int;

CREATE UNLOGGED TABLE IF NOT EXISTS game.difficulty (
 sid text PRIMARY KEY REFERENCES game.run ON DELETE CASCADE,
 skill int NOT NULL CHECK(skill IN (1,2,4))
);
CREATE UNLOGGED TABLE IF NOT EXISTS game.motion (
 sid text PRIMARY KEY REFERENCES game.run ON DELETE CASCADE,
 origin point NOT NULL, angle int NOT NULL, moved timestamptz NOT NULL
);
CREATE UNLOGGED TABLE IF NOT EXISTS game.drops (
 sid text REFERENCES game.run ON DELETE CASCADE,
 source int,pos point NOT NULL,gun boolean NOT NULL,PRIMARY KEY(sid,source)
);
CREATE UNLOGGED TABLE IF NOT EXISTS game.bolt (
 sid text REFERENCES game.run ON DELETE CASCADE,
 source int, pos point NOT NULL, velocity point NOT NULL, ttl int NOT NULL,
 PRIMARY KEY(sid,source)
);
-- Keep native geometry for spatial predicates. Quantize once on write.
\if :compile
CREATE TEMP VIEW level_source AS
 SELECT c.*,x::bigint<<16 fx_x,y::bigint<<16 fx_y FROM game.catalog c;
\set cache fx_catalog
\ir cache.sql
\endif
ALTER TABLE game.run
 ADD COLUMN IF NOT EXISTS fx_x bigint GENERATED ALWAYS AS (game.fx(pos[0])) STORED,
 ADD COLUMN IF NOT EXISTS fx_y bigint GENERATED ALWAYS AS (game.fx(pos[1])) STORED;
ALTER TABLE game.actor
 ADD COLUMN IF NOT EXISTS fx_x bigint GENERATED ALWAYS AS (game.fx(pos[0])) STORED,
 ADD COLUMN IF NOT EXISTS fx_y bigint GENERATED ALWAYS AS (game.fx(pos[1])) STORED;
ALTER TABLE game.motion
 ADD COLUMN IF NOT EXISTS fx_x bigint GENERATED ALWAYS AS (game.fx(origin[0])) STORED,
 ADD COLUMN IF NOT EXISTS fx_y bigint GENERATED ALWAYS AS (game.fx(origin[1])) STORED;
ALTER TABLE game.drops
 ADD COLUMN IF NOT EXISTS fx_x bigint GENERATED ALWAYS AS (game.fx(pos[0])) STORED,
 ADD COLUMN IF NOT EXISTS fx_y bigint GENERATED ALWAYS AS (game.fx(pos[1])) STORED;
ALTER TABLE game.bolt
 ADD COLUMN IF NOT EXISTS fx_x bigint GENERATED ALWAYS AS (game.fx(pos[0])) STORED,
 ADD COLUMN IF NOT EXISTS fx_y bigint GENERATED ALWAYS AS (game.fx(pos[1])) STORED,
 ADD COLUMN IF NOT EXISTS fx_vx bigint GENERATED ALWAYS AS (game.fx(velocity[0])) STORED,
 ADD COLUMN IF NOT EXISTS fx_vy bigint GENERATED ALWAYS AS (game.fx(velocity[1])) STORED;
\if :compile
CREATE TEMP VIEW level_source AS
SELECT id,special,light,floor_tex,ceiling_tex,floor_z,ceiling_z
FROM game.sector WHERE level=(SELECT code FROM game.stage);
\set cache regions
\ir cache.sql
\endif
\if :compile
CREATE TEMP VIEW level_source AS
 SELECT b.id,b.segment,b.front_sector FROM game.boundaries b JOIN game.edge e ON e.id=b.id
 WHERE e.level=(SELECT code FROM game.stage) AND e.special IN (11,51);
\set cache exits
\ir cache.sql
\endif
-- Cast east. Move the sample slightly off integer vertices. The front
-- sector is on the right hand side of a directed WAD line.
CREATE OR REPLACE FUNCTION game.region(p point) RETURNS int LANGUAGE SQL STABLE AS $$
 SELECT CASE WHEN by_ > ay THEN back_sector ELSE front_sector END
 FROM game.boundaries
 CROSS JOIN LATERAL (SELECT ((segment)[0])[0] ax,((segment)[0])[1] ay,
   ((segment)[1])[0] bx,((segment)[1])[1] by_) v
 CROSS JOIN LATERAL (SELECT game.fx(ax)+(game.fx(p[1]-ay)+66)*(bx-ax)::bigint/nullif((by_-ay)::bigint,0) crossing) t
 WHERE (game.fx(ay-p[1])>66)<>(game.fx(by_-p[1])>66) AND crossing>game.fx(p[0])+66
 ORDER BY crossing LIMIT 1
$$;

CREATE OR REPLACE FUNCTION game.launch(player_id text,skill_mask int,stream_pid int) RETURNS void LANGUAGE SQL AS $$
 DELETE FROM game.run WHERE id=player_id;
 INSERT INTO game.run(id,owner_pid,pos,heading,sector,message,message_until)
 SELECT player_id,stream_pid,pos,angle,game.region(pos),(SELECT code||'  /  '||title FROM game.stage)||'     F FIRE    E USE    M MAP   V VIEW   G DITHER   P PAUSE   Q QUIT',
 clock_timestamp()+interval '5 seconds' FROM game.start_pos;
 INSERT INTO game.difficulty(sid,skill) VALUES(player_id,skill_mask);
 INSERT INTO game.actor(sid,obj,pos,angle,hp)
 SELECT player_id,id,point(x,y),angle,CASE type WHEN 3001 THEN 55 WHEN 9 THEN 32 ELSE 24 END
 FROM game.catalog WHERE (directional OR type=2035) AND flags&skill_mask<>0;
$$;

CREATE OR REPLACE FUNCTION game.can_see(a point,b point) RETURNS boolean LANGUAGE SQL STABLE AS $$
 SELECT NOT EXISTS (SELECT FROM game.visible_walls(a) w WHERE w.segment ?# lseg(a,b))
$$;

\ir movers.sql
\ir doors.sql
CREATE OR REPLACE FUNCTION game.can_see(a point,b point,player_id text) RETURNS boolean LANGUAGE SQL STABLE SET jit=off AS $$
 SELECT NOT game.blocking_door(player_id,a,b,32) AND NOT EXISTS (
 SELECT FROM game.boundaries w WHERE w.barrier AND w.segment ?# lseg(a,b))
$$;

CREATE OR REPLACE FUNCTION game.begin_run(sid text) RETURNS void LANGUAGE SQL AS $$
 SELECT game.launch(sid,2,pg_backend_pid());
 INSERT INTO game.visual(sid,ascii_mode,dither)
 SELECT $1,mode='ascii',mode='dither' FROM game.initial_style() mode WHERE mode IN ('ascii','dither')
$$;

-- Items are removed per session. A full inventory leaves the item in place.
CREATE OR REPLACE FUNCTION game.collect(sid text) RETURNS void LANGUAGE SQL AS $$
 WITH nearby AS MATERIALIZED (
 SELECT s.id,s.type FROM game.run r JOIN game.difficulty d ON d.sid=r.id JOIN game.catalog s ON s.flags&d.skill<>0 AND
   game.fx_dist2(point(s.x,s.y),r.pos)<=(28::bigint*28<<32) AND NOT s.id=ANY(r.taken)
 WHERE r.id=sid AND r.mode='play' AND CASE
   WHEN type IN (2007,2048) THEN bullets<200
   WHEN type IN (2008,2049) THEN shells<50
   WHEN type=2001 THEN NOT shotgun OR shells<50
   WHEN type IN (2011,2012) THEN hp<100
   WHEN type IN (2014,2015) THEN true
   WHEN type=2019 THEN armor<200
   WHEN type=2018 THEN armor<100 ELSE false END
 AND game.can_see(r.pos,point(s.x,s.y),r.id)
 ), items AS (
 SELECT array_agg(id) ids,bool_or(type=2001) gun,
 sum(CASE type WHEN 2007 THEN 10 WHEN 2048 THEN 50 ELSE 0 END) ammo,
 sum(CASE type WHEN 2008 THEN 4 WHEN 2049 THEN 20 WHEN 2001 THEN 8 ELSE 0 END) rounds,
 sum(CASE type WHEN 2011 THEN 10 WHEN 2012 THEN 25 ELSE 0 END) heal,
 count(*) FILTER(WHERE type=2014) bonus,
 count(*) FILTER(WHERE type=2015) protection,
 max(CASE type WHEN 2018 THEN 100 WHEN 2019 THEN 200 ELSE 0 END) suit
 FROM nearby HAVING count(*)>0
 )
 UPDATE game.run SET taken=taken||ids, shotgun=shotgun OR gun,
 weapon=CASE WHEN gun AND NOT shotgun THEN 3 ELSE weapon END,
 bullets=least(200,bullets+ammo), shells=least(50,shells+rounds),
 hp=least(200,greatest(hp,least(100,hp+heal))+bonus),
 armor=least(200,greatest(armor,suit)+protection),
 blue_armor=CASE WHEN suit>0 THEN suit=200 ELSE blue_armor END,
 message=CASE WHEN gun THEN 'SHOTGUN' WHEN suit>0 OR protection>0 THEN 'ARMOR +'
 WHEN ammo>0 THEN 'BULLETS +'||ammo WHEN rounds>0 THEN 'SHELLS +'||rounds
 ELSE 'HEALTH +'||(heal+bonus) END,
 message_until=clock_timestamp()+interval '1 second'
 FROM items WHERE id=sid
$$;

CREATE OR REPLACE FUNCTION game.scavenge(player_id text) RETURNS void LANGUAGE SQL AS $$
 WITH grabbed AS (
 DELETE FROM game.drops d USING game.run p
 WHERE p.id=player_id AND d.sid=p.id AND p.mode='play'
 AND game.fx_dist2(p.pos,d.pos)<(28::bigint*28<<32) AND game.can_see(p.pos,d.pos,p.id)
 AND CASE WHEN d.gun THEN (NOT p.shotgun OR p.shells<50) ELSE p.bullets<200 END
 RETURNING d.gun
 ), loot AS (
 SELECT count(*) FILTER(WHERE gun) guns,count(*) FILTER(WHERE NOT gun) clips
 FROM grabbed HAVING count(*)>0
 )
 UPDATE game.run SET weapon=CASE WHEN NOT shotgun AND guns>0 THEN 3 ELSE weapon END,
 shotgun=shotgun OR guns>0,shells=least(50,shells+4*guns),bullets=least(200,bullets+5*clips),
 message=CASE WHEN guns>0 THEN 'SHOTGUN' ELSE 'BULLETS +'||(5*clips) END,
 message_until=clock_timestamp()+interval '1 second'
 FROM loot WHERE id=player_id
$$;
-- Only transitions use the input pipe. Releases are independent of the
-- game.run lock and cannot queue behind a backlog of repeated commands. Aliases are merged by the client.
CREATE UNLOGGED TABLE IF NOT EXISTS game.held (
 sid text REFERENCES game.run ON DELETE CASCADE,
 button text NOT NULL CONSTRAINT held_action_check CHECK(button IN ('w','a','s','d','z','x','j','l','f','shift')),
 pressed_at timestamptz NOT NULL, input_pid int NOT NULL,
 PRIMARY KEY(sid,button)
);
-- Upgrade only the original movement-key constraint.
SELECT EXISTS(SELECT FROM pg_constraint WHERE conrelid='game.held'::regclass
 AND conname='held_button_check') AS upgrade_keys \gset
\if :upgrade_keys
 ALTER TABLE game.held DROP CONSTRAINT held_button_check,
 ADD CONSTRAINT held_action_check CHECK(button IN ('w','a','s','d','z','x','j','l','f','shift'));
\endif
