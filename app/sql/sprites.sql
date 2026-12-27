-- SPDX-License-Identifier: GPL-2.0-only
-- SQL DOOM port, 2026-12-27. See NOTICE.md for changes and original credits.
-- Project to twice the vertical resolution of the terminal. Transparent
-- texels stay NULL so a farther object can show through them.
CREATE OR REPLACE FUNCTION game.live_samples(eye point,heading int,phase int,player_id text,eye_zone int)
RETURNS TABLE(obj int,col int,py int,z float8,color smallint)
LANGUAGE SQL STABLE AS $$
 WITH heights AS MATERIALIZED (
 SELECT array_agg(coalesce(z.altitude,r.floor_z) ORDER BY r.id) floors FROM game.regions r
 LEFT JOIN game.floor_state z ON z.sid=player_id AND z.zone=r.id
 ), camera AS MATERIALIZED (
 SELECT game.fx(eye[0]) ex,game.fx(eye[1]) ey,cx ca,sy sa,hw,hh,focal::bigint focal,floors[1+eye_zone] eye_floor
 FROM heights CROSS JOIN game.viewport() JOIN game.directions ON angle_id=(heading%360+360)%360
 ), objects AS MATERIALIZED (
 SELECT s.id,coalesce(a.fx_x,s.fx_x) x,coalesce(a.fx_y,s.fx_y) y,coalesce(a.angle,s.angle) angle,
 CASE
 WHEN a.hp=0 AND s.type=2035 THEN 'BEXP'||chr(65+least(4,greatest(0,floor((0.18-age)*10)::int)))
 WHEN a.hp=0 THEN s.base||chr((CASE WHEN s.type=3001 THEN 73 ELSE 72 END)+least(4,greatest(0,floor((0.18-age)*8)::int)))
 WHEN a.hp>0 AND s.directional AND a.pain_end>r.elapsed THEN s.base||CASE WHEN s.type=3001 THEN 'H' ELSE 'G' END
 WHEN a.hp>0 AND game.attack_frame(s.type,r.elapsed-a.attack_start) IS NOT NULL
 THEN s.base||game.attack_frame(s.type,r.elapsed-a.attack_start)
 WHEN a.hp>0 AND s.directional AND a.alert THEN s.base||chr(65+((r.elapsed/6+s.id)%4))
 WHEN s.animate THEN s.base||CASE WHEN (s.id+phase)%2=0 THEN 'A' ELSE 'B' END
 ELSE s.base END base,
 s.directional AND coalesce(a.hp,1)>0 directional,floors[1+CASE WHEN a.alert AND s.directional THEN coalesce(game.bsp_region(a.pos),sf.region) ELSE sf.region END] altitude
 FROM game.fx_catalog s LEFT JOIN game.actor a ON a.sid=player_id AND a.obj=s.id
 LEFT JOIN game.run r ON r.id=player_id
 LEFT JOIN game.difficulty d ON d.sid=player_id
 JOIN game.object_floor sf ON sf.id=s.id
 CROSS JOIN heights
 CROSS JOIN LATERAL (SELECT extract(epoch FROM a.hurt_until-clock_timestamp()) age) timer
 WHERE s.flags&coalesce(d.skill,2)<>0 AND (a.hp IS NULL OR a.hp>0 OR s.directional OR age > -0.32)
 AND NOT s.id=ANY(coalesce(r.taken,'{}'::int[]))
 UNION ALL
 SELECT -source,fx_x,fx_y,0,'BAL1'||CASE WHEN phase=0 THEN 'A' ELSE 'B' END,false,35+floors[1+game.bsp_region(pos)]
 FROM game.bolt CROSS JOIN heights WHERE sid=player_id
 UNION ALL
 SELECT -1000-source,fx_x,fx_y,0,CASE WHEN gun THEN 'SHOTA' ELSE 'CLIPA' END,
 false,floors[1+game.bsp_region(pos)] FROM game.drops CROSS JOIN heights WHERE sid=player_id
 ), projected AS MATERIALIZED (
 SELECT id,hw,hh,focal,(dx*ca+dy*sa)>>16 depth,(dx*sa-dy*ca)>>16 lateral_pos,
 altitude-coalesce(eye_floor,0) altitude,base||
 CASE WHEN directional THEN (1+(((game.fine_angle(-dx,-dy)-(angle*8192/360)+512)>>10)&7))::text ELSE '0' END code
 FROM objects CROSS JOIN camera
 CROSS JOIN LATERAL (SELECT x-ex dx,y-ey dy) delta
 ), visible AS MATERIALIZED (
 SELECT id,depth,w,h,mirror,pixels,hw,hh,focal,
 (lateral_pos-(ox::bigint<<16))*focal sx,((41-oy-altitude)::bigint<<16)*focal sy
 FROM projected JOIN game.sprite_bank USING(code)
 WHERE depth>4*65536 AND abs(lateral_pos)<depth+100*65536
 ), sampled AS (
 SELECT id,cx,cy,depth/65536::float8,pixels[1+iy*w+CASE WHEN mirror THEN w-1-ix ELSE ix END] shade
 FROM visible
 CROSS JOIN LATERAL generate_series(greatest(-hw,game.ceil_ratio(sx,depth))::int,
 least(hw,game.ceil_ratio(sx+w*focal*65536,depth)-1)::int) cx
 CROSS JOIN LATERAL generate_series(greatest(-2*hh,game.ceil_ratio(2*sy+depth,2*depth))::int,
 least(2*hh+1,game.ceil_ratio(2*(sy+h*focal*65536)+depth,2*depth)-1)::int) cy
 CROSS JOIN LATERAL (SELECT ((cx*depth-sx)/(focal<<16))::int ix,
 (((2*cy-1)*depth-2*sy)/(focal<<17))::int iy) texel
 WHERE ix BETWEEN 0 AND w-1 AND iy BETWEEN 0 AND h-1
 )
 SELECT * FROM sampled WHERE shade IS NOT NULL
$$;

CREATE OR REPLACE FUNCTION game.live_samples(eye point,heading int,phase int,player_id text)
RETURNS TABLE(obj int,col int,py int,z float8,color smallint)
LANGUAGE SQL STABLE AS $$
 SELECT * FROM game.live_samples(eye,heading,phase,player_id,game.bsp_region(eye))
$$;

CREATE OR REPLACE FUNCTION game.sprite_samples(eye point,heading int,phase int)
RETURNS TABLE(obj int,col int,py int,z float8,color smallint)
LANGUAGE SQL STABLE AS $$ SELECT * FROM game.live_samples(eye,heading,phase,NULL) $$;
