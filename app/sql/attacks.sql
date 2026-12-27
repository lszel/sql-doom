-- SPDX-License-Identifier: GPL-2.0-only
-- SQL DOOM port, 2026-12-27. See NOTICE.md for changes and original credits.
-- State durations from info.c, at 35 tics per second.
CREATE OR REPLACE FUNCTION game.attack_frame(kind int,age int)
RETURNS text LANGUAGE SQL IMMUTABLE STRICT AS $$
 SELECT CASE WHEN age<0 THEN NULL
 WHEN kind=3001 THEN CASE WHEN age<8 THEN 'E' WHEN age<16 THEN 'F' WHEN age<22 THEN 'G' END
 WHEN age<10 THEN 'E' WHEN age<CASE WHEN kind=9 THEN 20 ELSE 18 END THEN 'F'
 WHEN age<CASE WHEN kind=9 THEN 30 ELSE 26 END THEN 'E' END
$$;

-- A_PosAttack and A_SPosAttack. A 20-bit shift is two fine angles.
CREATE OR REPLACE FUNCTION game.enemy_damage_fx(kind int,dist bigint,idx int)
RETURNS int LANGUAGE SQL STABLE STRICT AS $$
 SELECT CASE WHEN kind=3001 THEN 3*(1+game.random_byte(idx+1)%8)
 ELSE sum(CASE WHEN abs(dist*sy)<=(16::bigint<<32)
 THEN (1+game.random_byte(idx+i+3)%5)*3 ELSE 0 END)::int END
 FROM generate_series(0,CASE WHEN kind=9 THEN 6 ELSE 0 END,3) i
 JOIN game.fine ON angle_id=((game.random_byte(idx+i+1)-game.random_byte(idx+i+2))*2&8191)
$$;

CREATE OR REPLACE FUNCTION game.pain(player_id text,victims int[]) RETURNS void LANGUAGE SQL STRICT AS $$
 WITH rolls AS (
 SELECT obj,r.elapsed,c.type,game.random_byte(r.prndindex+n::int) roll
 FROM unnest(victims) WITH ORDINALITY t(obj,n) JOIN game.catalog c ON c.id=t.obj
 JOIN game.run r ON r.id=player_id
 ), interrupted AS (
 UPDATE game.actor a SET attack_start=NULL,pain_end=v.elapsed+CASE WHEN v.type=3001 THEN 4 ELSE 6 END,
 next_move=v.elapsed+CASE WHEN v.type=3001 THEN 4 ELSE 6 END
 FROM rolls v WHERE a.sid=player_id AND a.obj=v.obj AND v.roll<CASE WHEN v.type=9 THEN 170 ELSE 200 END
 )
 UPDATE game.run SET prndindex=(prndindex+cardinality(victims))&255 WHERE id=player_id
$$;

-- Compatibility for callers supplying distance in whole map units.
CREATE OR REPLACE FUNCTION game.enemy_damage(kind int,dist float8,idx int)
RETURNS int LANGUAGE SQL STABLE STRICT AS $$
 SELECT game.enemy_damage_fx(kind,game.fx(dist),idx)
$$;
