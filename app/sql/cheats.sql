-- SPDX-License-Identifier: GPL-2.0-only
-- SQL DOOM port, 2026-12-27. See NOTICE.md for changes and original credits.
-- st_stuff.c and am_map.c. Timed powers use simulation tics, not wall time.
CREATE OR REPLACE FUNCTION game.apply_cheat(player_id text,code text) RETURNS void LANGUAGE SQL AS $$
 SELECT game.change_level(r,d.skill,v,l.level_id)
 FROM game.run r JOIN game.difficulty d ON d.sid=r.id LEFT JOIN game.visual v ON v.sid=r.id
 JOIN world.supported l ON l.compiled AND $2='idclev1'||l.level_id
 WHERE r.id=player_id AND r.mode='play';
 UPDATE game.run SET
 god=CASE WHEN code='iddqd' THEN NOT god ELSE god END,
 hp=CASE WHEN code='iddqd' AND NOT god THEN 100
         WHEN code='idbeholds' AND NOT berserk THEN greatest(100,hp) ELSE hp END,
 noclip=CASE WHEN code='idspispopd' THEN NOT noclip ELSE noclip END,
 all_keys=all_keys OR code='idkfa',
 shotgun=shotgun OR code IN ('idfa','idkfa'),
 armor=CASE WHEN code IN ('idfa','idkfa') THEN 200 ELSE armor END,
 blue_armor=blue_armor OR code IN ('idfa','idkfa'),
 bullets=CASE WHEN code IN ('idfa','idkfa') THEN 200 ELSE bullets END,
 shells=CASE WHEN code IN ('idfa','idkfa') THEN 50 ELSE shells END,
 reveal=CASE WHEN code='iddt' AND map_open THEN (reveal+1)%3 ELSE reveal END,
 berserk=CASE WHEN code='idbeholds' THEN NOT berserk ELSE berserk END,
 weapon=CASE WHEN code='idbeholds' AND NOT berserk THEN 1 ELSE weapon END,
 map_power=CASE WHEN code='idbeholda' THEN NOT map_power ELSE map_power END,
 invuln_end=CASE WHEN code='idbeholdv' THEN CASE WHEN invuln_end>elapsed THEN 0 ELSE elapsed+35*30 END ELSE invuln_end END,
 shadow_end=CASE WHEN code='idbeholdi' THEN CASE WHEN shadow_end>elapsed THEN 0 ELSE elapsed+35*60 END ELSE shadow_end END,
 suit_end=CASE WHEN code='idbeholdr' THEN CASE WHEN suit_end>elapsed THEN 0 ELSE elapsed+35*60 END ELSE suit_end END,
 light_end=CASE WHEN code='idbeholdl' THEN CASE WHEN light_end>elapsed THEN 0 ELSE elapsed+35*120 END ELSE light_end END,
 message=CASE code
 WHEN 'iddqd' THEN CASE WHEN god THEN 'GOD MODE OFF' ELSE 'GOD MODE ON' END
 WHEN 'idfa' THEN 'AMMO AND ARMOR'
 WHEN 'idkfa' THEN 'VERY HAPPY AMMO ADDED / ALL KEYS'
 WHEN 'idspispopd' THEN CASE WHEN noclip THEN 'NO CLIPPING OFF' ELSE 'NO CLIPPING ON' END
 WHEN 'iddt' THEN 'OPEN MAP WITH M FIRST'
 WHEN 'idbehold' THEN 'V INVULN  S BERSERK  I INVIS  R SUIT  A MAP  L LIGHT'
 WHEN 'idbeholdv' THEN 'INVULNERABILITY '||CASE WHEN invuln_end>elapsed THEN 'OFF' ELSE 'ON' END
 WHEN 'idbeholds' THEN 'BERSERK '||CASE WHEN berserk THEN 'OFF' ELSE 'ON' END
 WHEN 'idbeholdi' THEN 'PARTIAL INVISIBILITY '||CASE WHEN shadow_end>elapsed THEN 'OFF' ELSE 'ON' END
 WHEN 'idbeholdr' THEN 'RADIATION SUIT '||CASE WHEN suit_end>elapsed THEN 'OFF' ELSE 'ON' END
 WHEN 'idbeholda' THEN 'COMPUTER MAP '||CASE WHEN map_power THEN 'OFF' ELSE 'ON' END
 WHEN 'idbeholdl' THEN 'LIGHT AMPLIFICATION '||CASE WHEN light_end>elapsed THEN 'OFF' ELSE 'ON' END
 ELSE CASE WHEN code='idclev1'||game.level_id() THEN 'ENTERING E1M'||game.level_id() ELSE 'AVAILABLE MAPS: IDCLEV11 / IDCLEV12' END END,
 message_until=clock_timestamp()+CASE WHEN code='idbehold' THEN interval '5 seconds' ELSE interval '2 seconds' END
 WHERE id=player_id AND mode='play';
$$;

-- Consume prefixes before dispatching actions: Q inside IDDQD must not quit.
CREATE OR REPLACE FUNCTION game.cheat_key(player_id text,k text) RETURNS void LANGUAGE SQL AS $$
 WITH typed AS (
 SELECT CASE WHEN cheat_until>statement_timestamp() THEN cheat_text ELSE '' END||lower(k) word
 FROM game.run WHERE id=player_id AND mode='play'
 ), parsed AS (
 SELECT word,word IN ('iddqd','idfa','idkfa','idspispopd','iddt','idbehold')
 OR word ~ '^(idclev[0-9]{2}|idbehold[vsiral])$' complete,
 starts_with('iddqd',word) OR starts_with('idkfa',word) OR starts_with('idfa',word)
 OR starts_with('idspispopd',word) OR starts_with('iddt',word)
 OR starts_with('idbehold',word) OR starts_with('idclev',word) OR word ~ '^idclev[0-9]$' pending
 FROM typed
 ), changed AS (
 UPDATE game.run SET cheat_text=CASE WHEN complete AND word<>'idbehold' THEN ''
 WHEN pending THEN word WHEN lower(k)='i' THEN 'i' ELSE '' END,
 cheat_until=statement_timestamp()+interval '5 seconds'
 FROM parsed WHERE id=player_id RETURNING word,complete,pending
 )
 SELECT CASE WHEN complete THEN game.apply_cheat(player_id,word)
 WHEN NOT pending AND lower(k)<>'i' THEN game.action(player_id,k) END FROM changed
$$;

CREATE OR REPLACE FUNCTION game.command(player_id text,key text) RETURNS void LANGUAGE SQL AS $$
 SELECT CASE WHEN mode='play' AND (lower(key)='i' OR (cheat_text<>'' AND cheat_until>statement_timestamp()))
 THEN game.cheat_key(player_id,key) ELSE game.action(player_id,key) END
 FROM game.run WHERE id=player_id FOR UPDATE
$$;
