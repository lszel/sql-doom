-- SPDX-License-Identifier: GPL-2.0-only
-- SQL DOOM port, 2026-12-27. See NOTICE.md for changes and original credits.
CREATE OR REPLACE FUNCTION game.input_action(player_id text,key text,running boolean) RETURNS void LANGUAGE SQL AS $$
 -- Acquire the session first: both combat and simulation use this lock order.
 SELECT id FROM game.run WHERE id=player_id FOR UPDATE;
 SELECT game.save_run(player_id) WHERE key='k';
 SELECT game.load_run(player_id) WHERE key='o' AND EXISTS(
 SELECT FROM game.run WHERE id=player_id AND mode<>'quit');
 INSERT INTO game.visual(sid,ascii_mode,dither)
 SELECT id,false,true FROM game.run WHERE id=player_id AND key='g' AND mode='play'
 ON CONFLICT(sid) DO UPDATE SET dither=NOT game.visual.dither;
 INSERT INTO game.visual(sid,ascii_mode)
 SELECT id,true FROM game.run WHERE id=player_id AND key='v' AND mode='play'
 ON CONFLICT(sid) DO UPDATE SET
 dither=game.visual.ascii_mode AND NOT game.visual.dither,
 ascii_mode=NOT (game.visual.ascii_mode OR game.visual.dither);
 UPDATE game.run SET weapon=key::int WHERE id=player_id AND mode='play'
 AND (key IN ('1','2') OR (key='3' AND shotgun));
 SELECT game.launch(player_id,CASE key WHEN '1' THEN 1 WHEN '2' THEN 2 WHEN '3' THEN 4 ELSE d.skill END,owner_pid)
 FROM game.run r JOIN game.difficulty d ON d.sid=r.id
 WHERE r.id=player_id AND ((key='r' AND mode IN ('won','dead','paused'))
 OR (mode='paused' AND key IN ('1','2','3')));
 DELETE FROM game.held WHERE sid=player_id AND key IN ('p','q','r');
 UPDATE game.run SET mode=CASE WHEN key='q' THEN 'quit'
 WHEN mode='play' THEN 'paused' ELSE 'play' END
 WHERE id=player_id AND (key='q' OR (key='p' AND mode IN ('play','paused')));
 INSERT INTO game.motion(sid,origin,angle,moved)
 SELECT id,pos,heading,clock_timestamp() FROM game.run WHERE id=player_id AND mode='play'
 AND key IN ('w','a','s','d','z','x','j','l')
 ON CONFLICT(sid) DO UPDATE SET origin=excluded.origin,angle=excluded.angle,moved=excluded.moved;
 WITH motion AS MATERIALIZED (
 SELECT id,pos,fx_x,fx_y,heading,sector,noclip,
 (heading+360+CASE key WHEN 'z' THEN 90 WHEN 'x' THEN -90 ELSE 0 END)%360 dir,
 CASE key WHEN 's' THEN -1 WHEN 'w' THEN 1 WHEN 'z' THEN 1 WHEN 'x' THEN 1 ELSE 0 END * CASE WHEN running THEN 24 ELSE 16 END step
 FROM game.run WHERE id=player_id AND mode='play' AND key IN ('w','a','s','d','z','x','j','l')
 ), moved AS MATERIALIZED (
 SELECT *,CASE WHEN step=0 THEN pos WHEN noclip THEN game.fx_point(fx_x+step*cx,fx_y+step*sy) ELSE game.move(pos,game.fx_point(fx_x+step*cx,fx_y+step*sy),player_id) END dest
 FROM motion JOIN game.directions ON angle_id=dir
 ), located AS (
 SELECT *,CASE WHEN step=0 THEN sector ELSE coalesce(game.region(dest),sector) END zone FROM moved
 )
 UPDATE game.run r SET pos=dest,heading=(m.heading+360+CASE key WHEN 'a' THEN 10 WHEN 'd' THEN -10 WHEN 'j' THEN 3 WHEN 'l' THEN -3 ELSE 0 END)%360,
 sector=zone,last_step=CASE WHEN step<>0 THEN clock_timestamp() ELSE last_step END,
 secrets=CASE WHEN secret THEN array_append(secrets,zone) ELSE secrets END,
 message=CASE WHEN secret THEN 'SECRET FOUND' WHEN zone IN (SELECT front_sector FROM game.exits) THEN 'E  /  USE EXIT SWITCH'
 WHEN at_door THEN 'E  /  OPEN DOOR'
 WHEN at_button THEN 'E  /  COURTYARD SWITCH' ELSE message END,
 message_until=CASE WHEN secret OR zone IN (SELECT front_sector FROM game.exits) OR at_door OR at_button THEN clock_timestamp()+interval '2 seconds' ELSE message_until END
 FROM located m CROSS JOIN LATERAL (SELECT zone IN (SELECT id FROM game.regions WHERE special=9) AND NOT zone=ANY(
 (SELECT secrets FROM game.run WHERE id=player_id)::int[]) secret,
 step<>0 AND EXISTS (SELECT FROM game.boundaries b JOIN game.manual_doors d ON d.gate=b.door
 WHERE b.door IS NOT NULL AND box((b.segment)[0],(b.segment)[1]) && box(dest-point(48,48),dest+point(48,48))
 AND game.map_gap2(dest,b.segment)<=(48::bigint*48<<32) AND NOT EXISTS (
 SELECT FROM game.door_state s WHERE s.sid=player_id AND s.gate=d.gate AND s.direction>=0)) at_door,
 step<>0 AND EXISTS(SELECT FROM game.triggers t WHERE t.special=63 AND game.map_gap2(dest,t.segment)<=(64::bigint*64<<32)
 AND NOT EXISTS(SELECT FROM game.door_state s WHERE s.sid=player_id AND s.gate=t.zone)) at_button) flag
 WHERE r.id=m.id;
 SELECT game.cross_lines(player_id,m.origin,r.pos) FROM game.run r JOIN game.motion m ON m.sid=r.id
 WHERE r.id=player_id AND r.mode='play' AND key IN ('w','s','z','x') AND NOT (m.origin~=r.pos);
 SELECT game.scavenge(player_id) WHERE key IN ('w','s','z','x');
 SELECT game.collect(player_id) WHERE key IN ('w','s','z','x');
 SELECT game.fire(player_id) WHERE key='f';
 UPDATE game.run SET map_open=NOT map_open WHERE id=player_id AND mode='play' AND key='m';
 UPDATE game.run SET mode=CASE WHEN near_exit THEN 'won' ELSE mode END,
 message='MOVE CLOSER TO A DOOR OR SWITCH',message_until=clock_timestamp()+interval '1 second'
 FROM (SELECT p.id pid,EXISTS (SELECT FROM game.exits b WHERE b.front_sector=p.sector
 AND game.map_gap2(p.pos,b.segment)<=(72::bigint*72<<32)) AS near_exit
 FROM game.run p WHERE p.id=player_id) sw
 WHERE id=pid AND key='e' AND mode='play';
 SELECT game.use_door(player_id) WHERE key='e';
 SELECT game.press_switch(player_id) WHERE key='e';
$$;

-- A completed map carries inventory. A map selected from pause starts fresh.
CREATE OR REPLACE FUNCTION game.change_level(hero game.run,skill_mask int,style game.visual,destination smallint)
RETURNS void LANGUAGE SQL AS $$
 UPDATE game.campaign SET level_id=destination;
 SELECT game.launch(hero.id,skill_mask,hero.owner_pid);
 UPDATE game.run SET hp=hero.hp,armor=hero.armor,blue_armor=hero.blue_armor,
 bullets=hero.bullets,shells=hero.shells,weapon=hero.weapon,shotgun=hero.shotgun,
 god=hero.god,noclip=hero.noclip,prndindex=hero.prndindex WHERE id=hero.id AND hero.mode='won';
 INSERT INTO game.visual(sid,ascii_mode,dither)
 SELECT hero.id,style.ascii_mode,style.dither WHERE style.sid IS NOT NULL;
$$;

-- The card and the use key must offer the same destination.
CREATE OR REPLACE FUNCTION game.destination(state text)
RETURNS SETOF world.supported LANGUAGE SQL STABLE AS $$
 SELECT * FROM world.supported WHERE compiled AND level_id<>game.level_id()
 AND (state='paused' OR (state='won' AND level_id=game.level_id()+1))
 ORDER BY level_id LIMIT 1
$$;

-- Timeout and input serialize on the same row. Only a completed game can
-- leave the map, even if a key arrives at the end of the countdown.
CREATE OR REPLACE FUNCTION game.wi_advance(player_id text,automatic boolean) RETURNS void LANGUAGE SQL AS $$
 SELECT id FROM game.run WHERE id=player_id FOR UPDATE;
 SELECT game.change_level(r,d.skill,v,target.level_id)
 FROM game.run r JOIN game.intermission i ON i.sid=r.id
 JOIN game.difficulty d ON d.sid=r.id LEFT JOIN game.visual v ON v.sid=r.id
 CROSS JOIN LATERAL game.destination(r.mode) target
 WHERE r.id=player_id AND r.mode='won' AND i.entering IS NOT NULL
 AND (NOT automatic OR game.wi_tics(i.entering)>=140);
 UPDATE game.intermission i SET fast=true,
 entering=CASE WHEN (SELECT done FROM game.wi_counts(i,game.wi_tics(i.started)))
 AND EXISTS(SELECT FROM game.destination('won')) THEN clock_timestamp() END
 WHERE sid=player_id AND NOT automatic AND entering IS NULL;
$$;
CREATE OR REPLACE FUNCTION game.use_action(player_id text) RETURNS void LANGUAGE SQL AS $$
 SELECT CASE WHEN r.mode='won' THEN game.wi_advance(player_id,false)
 WHEN target.level_id IS NOT NULL THEN game.change_level(r,d.skill,v,target.level_id)
 ELSE game.input_action(player_id,'e',false) END
 FROM game.run r JOIN game.difficulty d ON d.sid=r.id LEFT JOIN game.visual v ON v.sid=r.id
 LEFT JOIN LATERAL game.destination(r.mode) target ON true
 WHERE r.id=player_id FOR UPDATE OF r;
 SELECT game.wi_start(player_id) WHERE EXISTS(SELECT FROM game.run WHERE id=player_id AND mode='won')
 AND NOT EXISTS(SELECT FROM game.intermission WHERE sid=player_id);
$$;

-- Bash receives shifted letters. The Windows input connection keeps a
-- separate Shift state so a direction can stay held across speed changes.
CREATE OR REPLACE FUNCTION game.action(player_id text,key text) RETURNS void LANGUAGE SQL AS $$
 SELECT CASE WHEN lower(key)='f' AND EXISTS(SELECT FROM game.run WHERE id=player_id AND mode='won')
 THEN game.wi_advance(player_id,false)
 WHEN lower(key)='e' THEN game.use_action(player_id)
 ELSE game.input_action(player_id,lower(key),key IN ('W','S','Z','X') OR
 (key IN ('w','s','z','x') AND EXISTS(SELECT FROM game.held WHERE sid=player_id AND button='shift'))) END
$$;

-- The autonomous clock is local to the worker connection. Avoid drifting
-- when the scheduler wakes late, and cap catch-up after machine sleep.
CREATE OR REPLACE FUNCTION game.pulse(player_id text) RETURNS void LANGUAGE SQL AS $$
 WITH now_tick AS MATERIALIZED (
 SELECT floor(extract(epoch FROM clock_timestamp())*35)::bigint n
 ), delta AS MATERIALIZED (
 SELECT n,least(5,greatest(0,n-coalesce(nullif(current_setting('game.last_tick',true),'')::bigint,n-1))) steps
 FROM now_tick
 ), saved AS MATERIALIZED (
 SELECT set_config('game.last_tick',n::text,false),steps FROM delta
 )
 SELECT game.tick(player_id) FROM saved CROSS JOIN LATERAL generate_series(1,steps)
 WHERE NOT EXISTS (SELECT FROM game.intermission WHERE sid=player_id);
 SELECT game.wi_advance(player_id,true) WHERE EXISTS(
 SELECT FROM game.intermission WHERE sid=player_id AND entering IS NOT NULL AND game.wi_tics(entering)>=140)
$$;
