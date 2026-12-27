-- SPDX-License-Identifier: GPL-2.0-only
-- SQL DOOM port, 2026-12-27. See NOTICE.md for changes and original credits.
-- One persistent quicksave per map in this local single-player database.
-- Never restore connection IDs, held keys, camera interpolation or wall time.
CREATE TABLE IF NOT EXISTS game.quicksave (
 level text PRIMARY KEY, saved timestamptz NOT NULL, hero jsonb NOT NULL,
 skill int NOT NULL, actors jsonb, drops jsonb, bolts jsonb
);
ALTER TABLE game.quicksave ADD COLUMN IF NOT EXISTS doors jsonb;
ALTER TABLE game.quicksave ADD COLUMN IF NOT EXISTS floors jsonb;
ALTER TABLE game.quicksave ADD COLUMN IF NOT EXISTS buttons jsonb;
CREATE OR REPLACE FUNCTION game.save_run(player_id text) RETURNS void LANGUAGE SQL AS $$
 INSERT INTO game.quicksave
 SELECT (SELECT code FROM game.stage),statement_timestamp(),to_jsonb(r)-'cheat_text'-'cheat_until'-'owner_pid'-'id'-'fx_x'-'fx_y',d.skill,
 (SELECT jsonb_agg(to_jsonb(a)-'sid'-'fx_x'-'fx_y') FROM game.actor a WHERE sid=r.id),
 (SELECT jsonb_agg(to_jsonb(a)-'sid'-'fx_x'-'fx_y') FROM game.drops a WHERE sid=r.id),
 (SELECT jsonb_agg(to_jsonb(a)-'sid'-'fx_x'-'fx_y'-'fx_vx'-'fx_vy') FROM game.bolt a WHERE sid=r.id),
 (SELECT jsonb_agg(to_jsonb(a)-'sid') FROM game.door_state a WHERE sid=r.id),
 (SELECT jsonb_agg(to_jsonb(a)-'sid') FROM game.floor_state a WHERE sid=r.id),
 (SELECT jsonb_agg(to_jsonb(a)-'sid') FROM game.button a WHERE sid=r.id)
 FROM game.run r JOIN game.difficulty d ON d.sid=r.id
 WHERE r.id=player_id AND mode IN ('play','paused')
 ON CONFLICT(level) DO UPDATE SET (saved,hero,skill,actors,drops,bolts,doors,floors,buttons)=
 (excluded.saved,excluded.hero,excluded.skill,excluded.actors,excluded.drops,excluded.bolts,excluded.doors,excluded.floors,excluded.buttons);
 UPDATE game.run SET message='GAME SAVED',message_until=clock_timestamp()+interval '2 seconds'
 WHERE id=player_id AND mode IN ('play','paused')
$$;

CREATE OR REPLACE FUNCTION game.load_run(player_id text) RETURNS void LANGUAGE SQL AS $$
 -- Keep the same snapshot of the slot across all restoration statements.
 SELECT level FROM game.quicksave WHERE level=(SELECT code FROM game.stage) FOR SHARE;
 UPDATE game.run SET message='NO SAVED GAME',message_until=clock_timestamp()+interval '2 seconds'
 WHERE id=player_id AND NOT EXISTS(SELECT FROM game.quicksave WHERE level=(SELECT code FROM game.stage));
 WITH restored AS (
 UPDATE game.run r SET (pos,heading,sector,hp,armor,bullets,shells,weapon,shotgun,taken,secrets,
 kills,shots,hits,elapsed,map_open)=(h.pos,h.heading,h.sector,h.hp,h.armor,h.bullets,h.shells,h.weapon,
 h.shotgun,h.taken,h.secrets,h.kills,h.shots,h.hits,h.elapsed,h.map_open),
 cheat_text='',cheat_until=NULL,
 god=coalesce(h.god,false),
 noclip=coalesce(h.noclip,false),
 all_keys=coalesce(h.all_keys,false),
 berserk=coalesce(h.berserk,false),
 map_power=coalesce(h.map_power,false),
 reveal=coalesce(h.reveal,0),
 invuln_end=coalesce(h.invuln_end,0),
 suit_end=coalesce(h.suit_end,0),
 shadow_end=coalesce(h.shadow_end,0),
 light_end=coalesce(h.light_end,0),
 prndindex=coalesce(h.prndindex,0),
 blue_armor=coalesce(h.blue_armor,false),
 mode='play',message='GAME LOADED',message_until=clock_timestamp()+interval '2 seconds',
 flash_until=NULL,damage_until=NULL,last_step=NULL,ready_at=NULL,
 attack_weapon=h.attack_weapon,
 ready_tick=coalesce(h.ready_tick,h.elapsed+greatest(0,ceil(35*extract(epoch FROM h.ready_at-s.saved))::int))
 FROM game.quicksave s CROSS JOIN LATERAL jsonb_populate_record(NULL::game.run,s.hero) h
 WHERE s.level=(SELECT code FROM game.stage) AND r.id=player_id RETURNING r.id,s.skill
 ), intermission AS (DELETE FROM game.intermission WHERE sid IN (SELECT id FROM restored)),
 actors AS (DELETE FROM game.actor WHERE sid IN (SELECT id FROM restored)),
 drops AS (DELETE FROM game.drops WHERE sid IN (SELECT id FROM restored)),
 bolts AS (DELETE FROM game.bolt WHERE sid IN (SELECT id FROM restored)),
 doors AS (DELETE FROM game.door_state WHERE sid IN (SELECT id FROM restored)),
 floors AS (DELETE FROM game.floor_state WHERE sid IN (SELECT id FROM restored)),
 buttons AS (DELETE FROM game.button WHERE sid IN (SELECT id FROM restored)),
 held AS (DELETE FROM game.held WHERE sid IN (SELECT id FROM restored)),
 motion AS (DELETE FROM game.motion WHERE sid IN (SELECT id FROM restored))
 UPDATE game.difficulty d SET skill=r.skill FROM restored r WHERE d.sid=r.id;
 INSERT INTO game.floor_state(sid,zone,altitude,direction,wait_ticks)
 SELECT player_id,zone,altitude,direction,wait_ticks FROM game.quicksave s
 CROSS JOIN LATERAL jsonb_populate_recordset(NULL::game.floor_state,s.floors) WHERE level=(SELECT code FROM game.stage);
 INSERT INTO game.button(sid,line,until_tick)
 SELECT player_id,line,until_tick FROM game.quicksave s
 CROSS JOIN LATERAL jsonb_populate_recordset(NULL::game.button,s.buttons) WHERE level=(SELECT code FROM game.stage);
 INSERT INTO game.door_state(sid,gate,gap,direction,wait_ticks)
 SELECT player_id,gate,gap,direction,wait_ticks FROM game.quicksave s
 CROSS JOIN LATERAL jsonb_populate_recordset(NULL::game.door_state,s.doors) WHERE level=(SELECT code FROM game.stage);
 INSERT INTO game.actor(sid,obj,pos,angle,hp,alert,next_attack,last_seen,hurt_until,movedir,movecount,next_move,attack_start,pain_end)
 SELECT player_id,obj,pos,angle,hp,alert,next_attack,last_seen,statement_timestamp()+(hurt_until-s.saved),movedir,coalesce(movecount,0),coalesce(next_move,0),attack_start,pain_end
 FROM game.quicksave s CROSS JOIN LATERAL jsonb_populate_recordset(NULL::game.actor,s.actors)
 WHERE level=(SELECT code FROM game.stage);
 INSERT INTO game.drops(sid,source,pos,gun)
 SELECT player_id,source,pos,gun FROM game.quicksave s
 CROSS JOIN LATERAL jsonb_populate_recordset(NULL::game.drops,s.drops) WHERE level=(SELECT code FROM game.stage);
 INSERT INTO game.bolt(sid,source,pos,velocity,ttl)
 SELECT player_id,source,pos,velocity,ttl FROM game.quicksave s
 CROSS JOIN LATERAL jsonb_populate_recordset(NULL::game.bolt,s.bolts) WHERE level=(SELECT code FROM game.stage)
$$;
