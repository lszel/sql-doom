-- SPDX-License-Identifier: GPL-2.0-only
-- SQL DOOM port, 2026-12-27. See NOTICE.md for changes and original credits.
-- Map cells have twice the world height of a column. Pre-sample walls
-- every 20 map units so short diagonal sections remain connected.
\if :compile
CREATE TEMP VIEW level_source AS
 SELECT min(x) west,max(y) north,greatest(1.0,(max(x)-min(x))/72.0,(max(y)-min(y))/45.0)::float8 unit
 FROM game.vertex WHERE level=(SELECT code FROM game.stage);
\set cache map_bounds
\ir cache.sql
\endif
\if :compile
CREATE TEMP VIEW level_source AS
WITH dots AS (
 SELECT round((p[0]-west)/unit)::int x,round((north-p[1])/(unit*2.25))::int y,
 CASE WHEN id IN (SELECT id FROM game.exits) THEN 3 WHEN door IS NOT NULL THEN 2 WHEN barrier THEN 1 ELSE 0 END kind
 FROM game.boundaries CROSS JOIN game.map_bounds CROSS JOIN LATERAL (SELECT greatest(1,ceil(length(segment)/20)::int) n) steps
 CROSS JOIN LATERAL generate_series(0,n) j
 CROSS JOIN LATERAL (SELECT (segment)[0]+((segment)[1]-(segment)[0])*point(j::float8/n,0) p) interp
)
SELECT x,y,max(kind) kind FROM dots GROUP BY 1,2;
\set cache stage_grid
\ir cache.sql
\endif
CREATE OR REPLACE FUNCTION game.level_map(eye point,heading int,player_id text) RETURNS text LANGUAGE SQL STABLE AS $$
 WITH layout AS MATERIALIZED (
 SELECT CASE WHEN current_setting('game.short',true)='1' THEN 5 ELSE 0 END pad,west,north,unit,
 coalesce((SELECT greatest(reveal,map_power::int) FROM game.run WHERE id=player_id),0) detail
 FROM game.map_bounds
 ), grid AS (
 SELECT x,pad+round(y*(20-pad)/20.0)::int y,max(kind) kind
 FROM game.stage_grid CROSS JOIN layout GROUP BY 1,2
 ), marks AS MATERIALIZED (
 SELECT round((x-west)/unit)::int mx,pad+round(round((north-y)/(unit*2.25))*(20-pad)/20.0)::int my,
 min(CASE WHEN type=2001 THEN '1' WHEN type IN (2018,2019) THEN '2'
 WHEN type IN (2011,2012) THEN '3' ELSE '4' END) icon
 FROM game.catalog s JOIN game.run r ON r.id=player_id JOIN game.difficulty d ON d.sid=r.id CROSS JOIN layout
 WHERE s.flags&d.skill<>0 AND NOT s.id=ANY(r.taken) AND type IN (2001,2018,2019,2011,2012,2048,2049)
 GROUP BY 1,2
 ), landmarks AS MATERIALIZED (
 -- Derive the button and lift positions from the triggering line and
 -- platform boundaries. Reveal the lift once the player has called it.
 SELECT round((p[0]-west)/unit)::int lx,pad+round(round((north-p[1])/(unit*2.25))*(20-pad)/20.0)::int ly,special
 FROM (
 SELECT t.special,(t.segment)[0]+((t.segment)[1]-(t.segment)[0])*point(0.5,0) p
 FROM game.triggers t WHERE special=63
 UNION ALL
 SELECT t.special,point(avg(((b.segment)[0])[0]),avg(((b.segment)[0])[1]))
 FROM game.triggers t JOIN game.boundaries b ON t.zone IN (b.front_sector,b.back_sector)
 JOIN game.run r ON r.id=player_id WHERE t.special=88 AND
 (t.zone=ANY(r.secrets) OR EXISTS(SELECT FROM game.floor_state z WHERE z.sid=r.id AND z.zone=t.zone))
 GROUP BY t.special,t.zone
 ) locations CROSS JOIN layout
 ), extra AS (
 SELECT round((p[0]-west)/unit)::int ex,pad+round(round((north-p[1])/(unit*2.25))*(20-pad)/20.0)::int ey,
 min(mark) mark FROM layout CROSS JOIN LATERAL (
 SELECT a.pos p,'!' mark FROM game.actor a JOIN game.catalog c ON c.id=a.obj
 WHERE detail=2 AND a.sid=player_id AND a.hp>0 AND c.directional
 UNION ALL
 SELECT point(avg(((b.segment)[0])[0]),avg(((b.segment)[0])[1])),'?'
 FROM game.regions g JOIN game.boundaries b ON g.id IN (b.front_sector,b.back_sector)
 WHERE detail>=1 AND g.special=9 GROUP BY g.id
 ) pins GROUP BY 1,2
 ), lines AS (
 SELECT y,string_agg(CASE
 WHEN x=round((eye[0]-west)/unit) AND y=pad+round(round((north-eye[1])/(unit*2.25))*(20-pad)/20.0)
 THEN chr(27)||'[97;42m'||substr('>^<v',1+((heading+45)/90)%4,1)||chr(27)||'[0m'
 WHEN mark='!' THEN chr(27)||'[91mX'
 WHEN mark='?' THEN chr(27)||'[93m?'
 WHEN kind=3 THEN chr(27)||'[92mE'
 WHEN special=63 THEN chr(27)||'[93m!'
 WHEN special=88 THEN chr(27)||'[96mL'
 WHEN icon='1' THEN chr(27)||'[96mS'
 WHEN icon='2' THEN chr(27)||'[94mA'
 WHEN icon='3' THEN chr(27)||'[97mH'
 WHEN icon='4' THEN chr(27)||'[95m*'
 WHEN kind=2 THEN chr(27)||'[93m+'
 WHEN kind=1 THEN chr(27)||'[91m#'
 WHEN kind=0 THEN chr(27)||'[90m.'
 ELSE ' ' END,'' ORDER BY x) line
 FROM generate_series(-2,74) x CROSS JOIN generate_series(0,20) y
 LEFT JOIN extra ON ex=x AND ey=y LEFT JOIN grid USING(x,y) LEFT JOIN marks ON mx=x AND my=y
 LEFT JOIN landmarks ON lx=x AND ly=y CROSS JOIN layout GROUP BY y
 ), legend AS (
 SELECT 12 y,'93' tint,'?  SECRET' caption FROM layout WHERE detail>=1
 UNION ALL SELECT 13,'91','X  ENEMY' FROM layout WHERE detail=2
 UNION ALL SELECT * FROM (VALUES
 (14,'92','E  EXIT SWITCH'),(15,'93','!  SWITCH'),(16,'96','L  LIFT    +  DOOR'),
 (17,'96','S  SHOTGUN'),(18,'94','A  ARMOR   *  AMMO'),(19,'97','H  HEALTH'),(20,'90','M  RETURN')
 ) v(y,tint,caption)
 )
 SELECT string_agg(CASE WHEN caption IS NULL THEN line ELSE
 chr(27)||'['||tint||'m'||rpad('    '||caption,24)||chr(27)||'[0m'||substr(line,25) END
 ||chr(27)||'[0m','|' ORDER BY y) FROM lines LEFT JOIN legend USING(y)
$$;

CREATE OR REPLACE FUNCTION game.automap(eye point,heading int) RETURNS text LANGUAGE SQL STABLE AS $$
 SELECT game.level_map(eye,heading,NULL)
$$;
CREATE OR REPLACE FUNCTION game.card(r game.run) RETURNS text LANGUAGE SQL STABLE AS $$
 WITH lines AS (
 SELECT i, CASE i
 WHEN 4 THEN (SELECT code||'   /   '||title FROM game.stage)
 WHEN 6 THEN CASE r.mode WHEN 'won' THEN 'LEVEL COMPLETE' WHEN 'dead' THEN 'YOU DIED' ELSE 'PAUSED' END
 WHEN 9 THEN 'KILLS    '||r.kills||' / '||(SELECT count(*) FROM game.catalog,game.difficulty WHERE sid=r.id AND directional AND flags&skill<>0)||'     SECRETS    '||cardinality(r.secrets)||' / '||(SELECT count(*) FROM game.regions WHERE special=9)
 WHEN 10 THEN 'PICKUPS  '||cardinality(r.taken)||' / '||(SELECT count(*) FROM game.catalog,game.difficulty WHERE sid=r.id AND flags&skill<>0 AND (type BETWEEN 2001 AND 2019 OR type IN (2048,2049)))
 WHEN 12 THEN 'BONUSES  '||(SELECT count(*) FILTER(WHERE c.id=ANY(r.taken))||' / '||count(*)
  FROM game.catalog c JOIN game.difficulty d ON d.sid=r.id
  WHERE c.flags&d.skill<>0 AND c.type IN (2014,2015))
 WHEN 11 THEN 'TIME     '||r.elapsed/2100||':'||lpad((r.elapsed/35%60)::text,2,'0')||'      HITS    '||r.hits||' / '||r.shots
 WHEN 13 THEN coalesce((SELECT 'E  '||CASE WHEN r.mode='won' THEN 'CONTINUE TO ' ELSE 'NEW GAME ON ' END||code||' / '||title
 FROM game.destination(r.mode)),'')
 WHEN 14 THEN CASE WHEN r.mode='paused' THEN 'W S MOVE   SHIFT RUN   A D TURN   Z X STRAFE' ELSE 'R  RESTART    /    Q  QUIT' END
 WHEN 15 THEN CASE WHEN r.mode='paused' THEN 'F / SPACE FIRE    1 2 3 WEAPONS    M MAP    V VIEW    G DITHER' ELSE '' END
 WHEN 16 THEN CASE WHEN r.mode='paused' THEN 'NEW GAME    1 EASY    2 NORMAL    3 HARD' ELSE '' END
 WHEN 17 THEN CASE WHEN r.mode='paused' THEN 'P  RESUME    /    R  RESTART    /    Q  QUIT' ELSE '' END
 WHEN 18 THEN CASE WHEN r.mode='paused' THEN 'K  QUICK SAVE    /    O  LOAD LAST SAVE' ELSE 'O  LOAD LAST SAVE' END
 WHEN 19 THEN CASE WHEN r.message IN ('GAME SAVED','NO SAVED GAME') AND r.message_until>statement_timestamp() THEN r.message ELSE '' END
 ELSE '' END caption FROM generate_series(0,20) i
 )
 SELECT string_agg(chr(27)||CASE WHEN i=6 THEN '[1;93;41m' ELSE '[38;2;223;206;170;48;2;24;19;18m' END||
 rpad(repeat(' ',(77-length(caption))/2)||caption,77)||chr(27)||'[0m','|' ORDER BY i) FROM lines
$$;

CREATE OR REPLACE FUNCTION game.wide_panel(panel text,r game.run)
RETURNS text LANGUAGE SQL STABLE AS $$
 WITH summary AS (
 SELECT count(*) n FROM game.catalog c JOIN game.difficulty d ON d.sid=r.id
 WHERE c.flags&d.skill<>0 AND c.directional
 ), activity AS MATERIALIZED (
 SELECT coalesce(
 (SELECT CASE z.direction WHEN -1 THEN 'LIFT DOWN' WHEN 1 THEN 'LIFT UP'
 ELSE 'LIFT '||round(z.wait_ticks/35.0,1)||'s' END
 FROM game.floor_state z JOIN game.triggers t USING(zone) WHERE z.sid=r.id AND t.special=88 ORDER BY z.zone LIMIT 1),
 (SELECT CASE d.direction WHEN 1 THEN 'GATE OPENING' WHEN -1 THEN 'GATE CLOSING'
 ELSE 'GATE '||round(d.wait_ticks/35.0,1)||'s' END
 FROM game.door_state d JOIN game.triggers t ON t.zone=d.gate WHERE d.sid=r.id AND t.special=63 ORDER BY d.gate LIMIT 1),
 (SELECT title FROM game.stage)) title
 ), labels AS (
 SELECT i,part,CASE i WHEN 1 THEN (SELECT code FROM game.stage) WHEN 2 THEN 'KILLS' WHEN 3 THEN r.kills||' / '||n
 WHEN 4 THEN 'SECRETS' ELSE cardinality(r.secrets)||' / '||(SELECT count(*) FROM game.regions WHERE special=9) END l,
 CASE i WHEN 1 THEN title WHEN 2 THEN 'TIME'
 WHEN 3 THEN r.elapsed/2100||':'||lpad((r.elapsed/35%60)::text,2,'0')
 WHEN 4 THEN 'WEAPON' ELSE CASE r.weapon WHEN 1 THEN 'FISTS' WHEN 2 THEN 'PISTOL' ELSE 'SHOTGUN' END END rr,
 chr(27)||CASE WHEN i IN (3,5) THEN '[38;2;255;197;72;48;2;42;38;36m' ELSE '[38;2;209;199;173;48;2;69;61;57m' END ink
 FROM summary CROSS JOIN activity CROSS JOIN unnest(string_to_array(panel,'|')) WITH ORDINALITY AS rows(part,i)
 )
 SELECT string_agg(ink||rpad(repeat(' ',(hw-38-length(l))/2)||l,hw-38)||chr(27)||'[0m'||part||
 ink||rpad(repeat(' ',(hw-38-length(rr))/2)||rr,hw-38)||chr(27)||'[0m','|' ORDER BY i) FROM labels CROSS JOIN game.viewport()
$$;

CREATE OR REPLACE FUNCTION game.screen(player_id text) RETURNS text LANGUAGE SQL VOLATILE AS $$
 WITH state AS MATERIALIZED (
 SELECT r,clock_timestamp() t, (elapsed/17)%2 phase FROM game.run r WHERE id=player_id AND mode<>'quit'
 ), animation AS MATERIALIZED (
 SELECT r,t,phase,fx_x,fx_y,angle,CASE WHEN current_setting('game.pipeline',true) IN ('owner','helper') THEN
 least(65536,16384+(extract(epoch FROM t-moved)*1000000)::bigint*65536/45000)
 WHEN current_setting('game.layout',true)='ultra' THEN 65536 ELSE least(65536,13107+(extract(epoch FROM t-moved)*1000000)::bigint*65536/65000) END progress
 FROM state LEFT JOIN game.motion ON sid=player_id
 ), lens AS MATERIALIZED (
 SELECT r,t,phase,CASE WHEN progress>=65536 THEN (r).pos
 ELSE game.fx_point(fx_x+((((r).fx_x-fx_x)*progress)>>16),
 fx_y+((((r).fx_y-fx_y)*progress)>>16)) END eye,
 CASE WHEN progress>=65536 THEN (r).heading ELSE
 (360+angle+(((((r).heading-angle+540)%360-180)*progress+32768)>>16)::int)%360 END bearing,
 progress FROM animation
 ), picture AS MATERIALIZED (
 SELECT r,t,CASE WHEN (r).mode='won' THEN NULL WHEN (r).mode<>'play' THEN game.card(r)
 WHEN (r).map_open THEN game.level_map((r).pos,(r).heading,player_id)
 ELSE game.room_view(eye,bearing,phase,player_id,
  coalesce(game.bsp_region(eye),(r).sector),(r).weapon,
  coalesce((r).attack_weapon=(r).weapon AND (r).ready_tick-(r).elapsed>CASE (r).weapon WHEN 2 THEN 7 WHEN 3 THEN 30 ELSE 17 END,false),coalesce((r).last_step>t-interval '140 ms',false),
  coalesce((r).damage_until>t,false)) END scene FROM lens
 )
 , framed AS MATERIALIZED (
 SELECT r,t,hw,hh,scene,game.live_hud(
 CASE WHEN (r).damage_until>t THEN 3 WHEN (r).flash_until>t THEN 4
 WHEN (r).message='SHOTGUN' AND (r).message_until>t THEN 5
 ELSE (ARRAY[0,0,1,0,2,0,0,2])[1+((r).elapsed/24%8)] END,
 CASE (r).weapon WHEN 1 THEN 0 WHEN 3 THEN (r).shells ELSE (r).bullets END,
 (r).hp,(r).armor,(r).bullets,(r).shells,(r).shotgun,
 coalesce((SELECT CASE WHEN dither THEN 'DITHER' WHEN ascii_mode THEN 'ASCII' ELSE 'BLOCK' END
 FROM game.visual WHERE sid=player_id),'BLOCK')||CASE WHEN hw=119 THEN '-ULTRA' ELSE '' END)
 AS panel FROM picture CROSS JOIN game.viewport()
 )
 SELECT CASE WHEN (r).mode='won' THEN game.wi_screen(player_id) ELSE CASE
 WHEN hw>=51 AND ((r).mode<>'play' OR (r).map_open) THEN
 repeat(repeat(' ',hw*2+1)||'|',hh-10)||repeat(' ',hw-38)||
 replace(scene,'|',repeat(' ',hw-38)||'|'||repeat(' ',hw-38))||repeat(' ',hw-38)||
 repeat('|'||repeat(' ',hw*2+1),hh-10)
 WHEN (r).mode='play' AND (r).message_until>t AND NOT (r).map_open
 THEN chr(27)||'[38;2;255;213;112;48;2;38;27;20m'||rpad('  '||(r).message,2*hw+1)||chr(27)||'[0m'||substr(scene,strpos(scene,'|'))
 ELSE scene END ||'|'||CASE WHEN hw>=51 THEN game.wide_panel(panel,r) ELSE panel END END
 FROM framed
$$;

-- The psql watch stops as soon as the session ends.
CREATE OR REPLACE FUNCTION game.playing(player_id text) RETURNS boolean LANGUAGE SQL VOLATILE AS $$
 SELECT EXISTS(SELECT FROM game.run WHERE id=player_id AND mode<>'quit')
$$;
CREATE OR REPLACE FUNCTION game.stream_frame(player_id text) RETURNS text LANGUAGE SQL VOLATILE AS $$
 -- A stationary camera needs no duplicate frames. In combat, changes to
 -- actor positions or effects invalidate the image independently of input.
 -- Allow the next input transaction to arrive while the frame is in transit.
 -- Poll more often while idle, when there is no image in transit.
 SELECT pg_sleep(CASE WHEN current_setting('game.busy',true)='yes' THEN 0.004 ELSE 0.008 END);
 WITH stamp AS MATERIALIZED (
  SELECT t,moved,mode,map_open,flash_until,damage_until,concat_ws('/',id,pos,heading,mode,hp,armor,bullets,shells,weapon,shots,map_open,reveal,map_power,elapsed<light_end,elapsed<invuln_end,
    (SELECT CASE WHEN dither THEN 2 WHEN ascii_mode THEN 1 ELSE 0 END FROM game.visual WHERE sid=r.id),elapsed/17,elapsed/24,elapsed/8,
    CASE WHEN EXISTS(SELECT FROM game.actor a WHERE a.sid=r.id AND alert AND (a.hp>0 OR a.hurt_until>t))
      OR EXISTS(SELECT FROM game.bolt b WHERE b.sid=r.id) THEN elapsed END,
    flash_until>t,damage_until>t,last_step>t-interval '140 ms',
    CASE WHEN r.ready_tick>elapsed THEN r.ready_tick-elapsed END,
    (SELECT string_agg(gate||':'||gap||':'||wait_ticks/4,',' ORDER BY gate) FROM game.door_state WHERE sid=r.id),
    (SELECT string_agg(zone||':'||altitude||':'||wait_ticks/4,',' ORDER BY zone) FROM game.floor_state WHERE sid=r.id),
    EXISTS(SELECT FROM game.button WHERE sid=r.id AND until_tick>r.elapsed),
    CASE WHEN EXISTS(SELECT FROM game.scrollers WHERE game.map_gap2(r.pos,segment)<(480::bigint*480<<32)) THEN elapsed END,
    CASE WHEN mode='won' THEN (SELECT concat_ws(':',fast,entering,game.wi_tics(started)/3)
 FROM game.intermission WHERE sid=r.id) END,
    message,message_until>t,floor(extract(epoch FROM t)),
    CASE WHEN current_setting('game.pipeline',true) IN ('owner','helper') AND moved>t-interval '35 ms'
         THEN floor(extract(epoch FROM t-moved)*60)
         WHEN current_setting('game.layout',true) IS DISTINCT FROM 'ultra' AND moved>t-interval '65 ms' THEN floor(extract(epoch FROM t-moved)*60) END,
    coalesce(moved::text,'')
  ) signature FROM game.run r LEFT JOIN game.motion ON sid=r.id CROSS JOIN (SELECT clock_timestamp() t) timer
  WHERE r.id=player_id AND mode<>'quit'
 ), changed AS MATERIALIZED (
  SELECT set_config('game.last_image',signature,false) FROM stamp
  WHERE current_setting('game.last_image',true) IS DISTINCT FROM signature
  -- Helpers handle motion and combat only. No queue or shared pixel table.
  AND (current_setting('game.pipeline',true) IS DISTINCT FROM 'helper'
       OR (mode='play' AND NOT map_open AND (moved>t-interval '160 ms'
           OR flash_until>t OR damage_until>t
           OR EXISTS(SELECT FROM game.run WHERE id=player_id AND ready_tick>elapsed)
           OR EXISTS(SELECT FROM game.door_state WHERE sid=player_id AND direction<>0)
           OR EXISTS(SELECT FROM game.floor_state WHERE sid=player_id AND direction<>0)
           OR EXISTS(SELECT FROM game.actor a WHERE a.sid=player_id AND alert AND hp>0))))
  AND CASE WHEN current_setting('game.pipeline',true) IN ('owner','helper') THEN
    pg_try_advisory_xact_lock(hashtext(player_id), (floor(extract(epoch FROM t)*35)::bigint%2147483647)::int)
    AND pg_try_advisory_xact_lock(hashtextextended(signature,0))
    ELSE true END
 )
 SELECT CASE WHEN set_config('game.busy',CASE WHEN EXISTS (SELECT FROM changed)
 THEN 'yes' ELSE 'no' END,false)='yes' THEN
 CASE WHEN current_setting('game.pipeline',true) IN ('owner','helper')
 THEN '~'||(extract(epoch FROM clock_timestamp())*1000000)::bigint||'~' ELSE '' END ||
 game.screen(player_id) END
$$;
