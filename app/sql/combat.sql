-- SPDX-License-Identifier: GPL-2.0-only
-- SQL DOOM port, 2026-12-27. See NOTICE.md for changes and original credits.
CREATE OR REPLACE FUNCTION game.record_hit(player_id text,dead int,blast boolean) RETURNS void LANGUAGE SQL AS $$
 UPDATE game.run SET hits=hits+1,kills=kills+dead,
 message=CASE WHEN blast THEN 'BARREL EXPLODED' WHEN dead>0 THEN 'KILL' ELSE 'HIT' END,
 message_until=clock_timestamp()+interval '450 ms'
 WHERE id=player_id;
$$;
CREATE OR REPLACE FUNCTION game.hurt(sid text,amount int) RETURNS void LANGUAGE SQL AS $$
 WITH hit AS (
 SELECT id,least(armor,amount/CASE WHEN blue_armor THEN 2 ELSE 3 END) saved
 FROM game.run WHERE id=sid AND amount>0 AND mode='play' AND NOT god AND elapsed>=invuln_end FOR UPDATE
 )
 UPDATE game.run r SET hp=greatest(0,hp-amount+saved),armor=armor-saved,
 blue_armor=blue_armor AND armor>saved,damage_until=clock_timestamp()+interval '230 ms',
 mode=CASE WHEN hp<=amount-saved THEN 'dead' ELSE mode END
 FROM hit WHERE r.id=hit.id
$$;

CREATE OR REPLACE FUNCTION game.fire(player_id text) RETURNS void LANGUAGE SQL AS $$
 UPDATE game.run SET weapon=1,message='OUT OF AMMO  /  FISTS',message_until=clock_timestamp()+interval '1 second'
 WHERE id=player_id AND mode='play' AND ((weapon=2 AND bullets=0) OR (weapon=3 AND shells=0));
 SELECT game.noise_alert(player_id);
 WITH shot AS (
 UPDATE game.run SET bullets=bullets-(weapon=2)::int,shells=shells-(weapon=3)::int,
  shots=shots+1,flash_until=clock_timestamp()+interval '160 ms',
  -- Tics from the start of each attack through the next A_ReFire.
  -- Pausing and restoring a run must not consume this cooldown.
  attack_weapon=weapon,ready_tick=elapsed+CASE weapon WHEN 2 THEN 14 WHEN 3 THEN 37 ELSE 17 END
 WHERE id=player_id AND mode='play' AND ready_tick<=elapsed
 RETURNING pos,fx_x,fx_y,heading,weapon,sector
 ), candidates AS MATERIALIZED (
 SELECT a.obj,a.pos,s.weapon,t.type,game.fx_distance(a.pos,s.pos) dist,
  a.fx_x-s.fx_x dx,a.fx_y-s.fx_y dy,s.heading
 FROM shot s JOIN game.actor a ON a.sid=player_id AND a.hp>0 JOIN game.catalog t ON t.id=a.obj
 WHERE (s.weapon<>1 OR game.fx_dist2(a.pos,s.pos)<(72::bigint*72<<32)) AND game.sight(s.pos,s.sector,a.pos,player_id)
 ), pellets AS MATERIALIZED (
 SELECT DISTINCT ON (i) i,obj,pos,type,weapon,dist
 FROM candidates CROSS JOIN LATERAL generate_series(0,CASE WHEN weapon=3 THEN 6 ELSE 0 END) i
 JOIN game.directions ON true
 WHERE angle_id=(heading+360+CASE WHEN weapon=3 THEN (i-3)*2 ELSE 0 END)%360
 AND dx*cx+dy*sy>0
 AND abs(dx*sy-dy*cx)<(18::bigint<<32)+dist*CASE WHEN weapon=3 THEN 983 ELSE 4260 END
 ORDER BY i,dist,obj
 ), direct AS MATERIALIZED (
 SELECT obj,sum(CASE weapon WHEN 3 THEN 12 WHEN 1 THEN CASE WHEN (SELECT berserk FROM game.run WHERE id=player_id) THEN 180 ELSE 18 END ELSE 13 END) amount
 FROM pellets GROUP BY obj
 ), blasts AS MATERIALIZED (
 SELECT DISTINCT ON (c.obj) c.obj,c.pos
 FROM candidates c JOIN direct d USING(obj) WHERE c.type=2035
 ), damage AS (
 UPDATE game.actor a SET hp=greatest(0,hp-impacts.amount),
 alert=true,hurt_until=clock_timestamp()+interval '180 ms'
 FROM (
 SELECT obj,sum(amount)::int amount FROM (
   SELECT obj,amount FROM direct
   UNION ALL
   SELECT victim.obj,greatest(0,128-(game.fx_distance(victim.pos,b.pos)>>16)::int)
   FROM blasts b JOIN game.actor victim ON victim.sid=player_id AND victim.hp>0
   WHERE game.fx_dist2(victim.pos,b.pos)<(128::bigint*128<<32) AND (b.obj=victim.obj OR game.can_see(b.pos,victim.pos,player_id))
 ) all_hits GROUP BY obj
 ) impacts WHERE a.sid=player_id AND a.obj=impacts.obj
 RETURNING a.obj,a.hp,a.pos
 ), dropped AS (
 INSERT INTO game.drops(sid,source,pos,gun)
 SELECT player_id,d.obj,d.pos,t.type=9 FROM damage d JOIN game.catalog t ON t.id=d.obj
 WHERE d.hp=0 AND t.type IN (9,3004) ON CONFLICT DO NOTHING
 ), result AS MATERIALIZED (
 SELECT count(*) FILTER(WHERE hp=0 AND directional)::int dead,
 array_agg(obj ORDER BY obj) FILTER(WHERE hp>0 AND directional) victims,
 bool_or(hp=0 AND type=2035) blast,
 max(CASE WHEN hp=0 AND type=2035 THEN greatest(0,42-(game.fx_distance(d.pos,shot.pos)/(3*65536))::int) ELSE 0 END) splash
 FROM damage d JOIN game.catalog ON id=obj CROSS JOIN shot HAVING count(*)>0
 )
 SELECT game.record_hit(player_id,dead,blast), game.hurt(player_id,splash),game.pain(player_id,victims) FROM result;
$$;

CREATE OR REPLACE FUNCTION game.finish_chase(player_id text,idx int,damage int)
RETURNS void LANGUAGE SQL AS $$
 UPDATE game.run SET prndindex=idx WHERE id=player_id AND idx IS NOT NULL;
 SELECT game.hurt(player_id,damage)
$$;

-- 35 autonomous updates per game second. The state changes in a short
-- transaction independently of the COPY stream and of keyboard input.
CREATE OR REPLACE FUNCTION game.tick(player_id text) RETURNS void LANGUAGE SQL AS $$
 UPDATE game.run SET elapsed=elapsed+1 WHERE id=player_id AND mode='play';
 SELECT game.tick_doors(player_id) WHERE EXISTS(SELECT FROM game.door_state WHERE sid=player_id);
 SELECT game.tick_floors(player_id) WHERE EXISTS(SELECT FROM game.floor_state WHERE sid=player_id AND (direction<>0 OR wait_ticks>0));
 WITH flight AS MATERIALIZED (
 SELECT b.source,b.pos,game.fx_point(b.fx_x+b.fx_vx,b.fx_y+b.fx_vy) dest,r.pos target,b.ttl
 FROM game.bolt b JOIN game.run r ON r.id=b.sid WHERE r.id=player_id AND r.mode='play'
 ), impacts AS MATERIALIZED (
 SELECT *,game.bolt_contact(target,pos,dest) AND game.can_see(target,pos,player_id) hit,
 ttl<=1 OR NOT game.can_see(pos,dest,player_id) stopped FROM flight
 ), expired AS (
 DELETE FROM game.bolt b USING impacts p WHERE b.sid=player_id AND b.source=p.source AND (p.hit OR p.stopped)
 RETURNING p.hit
 ), flying AS (
 UPDATE game.bolt b SET pos=p.dest,ttl=b.ttl-1 FROM impacts p WHERE b.sid=player_id AND b.source=p.source
 AND NOT p.hit AND NOT p.stopped
 )
 SELECT game.finish_chase(player_id,(r.prndindex+count(*)::int)&255,
 sum(3*(1+game.random_byte(r.prndindex+e.n::int)%8))::int)
 FROM (SELECT row_number() OVER () n FROM expired WHERE hit) e
 JOIN game.run r ON r.id=player_id GROUP BY r.prndindex;
 WITH RECURSIVE hero AS MATERIALIZED (SELECT * FROM game.run WHERE id=player_id AND mode='play'),
 sensing AS MATERIALIZED (
 SELECT a.obj,a.pos,a.movedir,a.movecount,a.next_move,a.attack_start,a.pain_end,a.alert,a.next_attack,a.last_seen,h.pos eye,h.elapsed,h.shadow_end,s.type,
 game.fx_dist2(a.pos,h.pos) dist2,game.sight(h.pos,h.sector,a.pos,player_id) seen
 FROM hero h JOIN game.actor a ON a.sid=h.id JOIN game.catalog s ON s.id=a.obj
 WHERE a.hp>0 AND s.directional AND (a.alert OR (game.fx_dist2(a.pos,h.pos)<(640::bigint*640<<32) AND game.in_view(a.pos,a.angle,h.pos)))
 ), decide AS MATERIALIZED (
 SELECT *,eye goal,
 seen AND alert AND elapsed>=next_attack AND dist2<(480::bigint*480<<32) AND coalesce(pain_end,0)<=elapsed AS starting,
 seen AND elapsed-attack_start=CASE WHEN type=3001 THEN 16 ELSE 10 END AS strike,
 game.attack_frame(type,elapsed-attack_start) IS NOT NULL OR elapsed<coalesce(pain_end,0) busy
 FROM sensing WHERE alert OR seen
 ), intent AS MATERIALIZED (
 SELECT *,starting OR busy attack,game.fine_angle(game.fx(goal[0]-pos[0]),game.fx(goal[1]-pos[1])) + CASE WHEN elapsed<shadow_end THEN (game.random_byte((elapsed+obj)&255)-128)*4 ELSE 0 END & 8191 theta FROM decide
 ), walkers AS MATERIALIZED (
 SELECT i.*,row_number() OVER (ORDER BY obj) seq FROM intent i
 WHERE NOT i.attack AND i.elapsed>=i.next_move
 ), steps(seq,obj,dest,dir,ticks,gate,cursor_idx) AS (
 SELECT 0::bigint,NULL::int,NULL::point,NULL::int,NULL::int,NULL::int,prndindex FROM hero
 UNION ALL
 -- A_Chase also draws once for the active sound check, even with audio disabled.
 SELECT i.seq,i.obj,p.dest,p.dir,p.ticks,p.gate,(s.cursor_idx+coalesce(p.draws,2)+1)&255
 FROM steps s JOIN walkers i ON i.seq=s.seq+1
 LEFT JOIN LATERAL game.chase_try(player_id,i.pos,i.goal,i.movedir,i.movecount,s.cursor_idx) p ON true
 ), opening AS (
 INSERT INTO game.door_state(sid,gate,gap,direction)
 SELECT DISTINCT player_id,gate,0,1 FROM steps WHERE gate IS NOT NULL
 ON CONFLICT(sid,gate) DO UPDATE SET direction=1,wait_ticks=0 WHERE game.door_state.direction=-1
 ), changed AS (
 UPDATE game.actor a SET pos=coalesce(p.dest,i.pos),
 movedir=CASE WHEN NOT i.attack AND i.elapsed>=i.next_move THEN p.dir ELSE i.movedir END,
 movecount=CASE WHEN NOT i.attack AND i.elapsed>=i.next_move THEN coalesce(p.ticks,0) ELSE i.movecount END,
 next_move=CASE WHEN i.elapsed>=i.next_move THEN i.elapsed+CASE i.type WHEN 3004 THEN 4 ELSE 3 END ELSE i.next_move END,
 angle=CASE WHEN i.attack THEN ((i.theta*360+4096)/8192)%360 ELSE coalesce(p.dir*45,a.angle) END,
 alert=true,last_seen=CASE WHEN i.seen THEN i.eye ELSE i.last_seen END,
 attack_start=CASE WHEN i.starting THEN i.elapsed WHEN i.busy THEN i.attack_start END,
 next_attack=CASE WHEN NOT i.alert THEN i.elapsed+42 WHEN i.starting THEN i.elapsed+60 ELSE i.next_attack END
 FROM intent i LEFT JOIN steps p ON p.obj=i.obj WHERE a.sid=player_id AND a.obj=i.obj
 RETURNING a.obj,a.pos,i.theta,i.strike,i.type,i.dist2,i.eye
 ), missiles AS (
 INSERT INTO game.bolt(sid,source,pos,velocity,ttl)
 SELECT player_id,obj,pos,game.fx_point(10*cx,10*sy),84 FROM changed JOIN game.fine ON angle_id=theta
 WHERE strike AND type=3001 AND dist2>=(60::bigint*60<<32)
 ON CONFLICT (sid,source) DO NOTHING
 ), shots AS (
 SELECT *,CASE type WHEN 9 THEN 9 WHEN 3001 THEN 1 ELSE 3 END draws
 FROM changed WHERE strike
 AND (type=3001 OR (SELECT elapsed>=shadow_end OR abs(game.random_byte((elapsed+obj)&255)-128)<32 FROM hero))
 AND (type<>3001 OR dist2<(60::bigint*60<<32))
 ), rolls AS (
 SELECT *,sum(draws) OVER (ORDER BY obj)::int consumed FROM shots
 ), cursor_state AS (SELECT cursor_idx FROM steps ORDER BY seq DESC LIMIT 1)
 SELECT game.finish_chase(player_id,
 CASE WHEN max(consumed) IS NOT NULL OR EXISTS(SELECT FROM walkers)
 THEN (cursor_idx+coalesce(max(consumed),0))&255 END,
 coalesce(sum(game.enemy_damage_fx(type,game.fx_distance(pos,eye),cursor_idx+consumed-draws)),0)::int)
 FROM cursor_state LEFT JOIN rolls ON true GROUP BY cursor_idx;
 SELECT game.hurt(player_id,5) FROM game.run r JOIN game.regions g ON g.id=r.sector
 WHERE r.id=player_id AND r.mode='play' AND elapsed%32=0 AND special=7 AND r.elapsed>=r.suit_end;
$$;

-- The replay harness issues one command every tenth of a second.
CREATE OR REPLACE FUNCTION game.advance(player_id text) RETURNS void LANGUAGE SQL AS $$
 SELECT game.tick(player_id) FROM generate_series(1,CASE WHEN
 (SELECT elapsed%7 FROM game.run WHERE id=player_id)=0 THEN 3 ELSE 4 END)
$$;
