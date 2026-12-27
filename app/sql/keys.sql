-- SPDX-License-Identifier: GPL-2.0-only
-- SQL DOOM port, 2026-12-27. See NOTICE.md for changes and original credits.
CREATE OR REPLACE FUNCTION game.key_event(player_id text,k text,pressed boolean)
RETURNS void LANGUAGE SQL AS $$
 DELETE FROM game.held WHERE NOT pressed AND sid=player_id AND (button=k OR k='*');
 WITH started AS (
  INSERT INTO game.held(sid,button,pressed_at,input_pid)
  SELECT id,k,clock_timestamp(),pg_backend_pid() FROM game.run
  WHERE pressed AND id=player_id AND mode='play' FOR UPDATE
  ON CONFLICT DO NOTHING RETURNING button
 )
 SELECT game.command(player_id,button) FROM started WHERE button<>'shift';
$$;

-- Evaluate once per wake-up. Never replay missed repetitions after a stall.
CREATE OR REPLACE FUNCTION game.repeat_keys(player_id text) RETURNS void LANGUAGE SQL AS $$
 -- Use the same lock order as pause/restart. A release can cancel a
 -- waiting step. Once acknowledged, no in-flight step can commit later.
 SELECT id FROM game.run WHERE id=player_id AND mode='play' FOR UPDATE;
 WITH timing AS MATERIALIZED (
 SELECT statement_timestamp() t,nullif(current_setting('game.key_poll',true),'')::timestamptz prev
 ), active AS MATERIALIZED (
 SELECT button,pressed_at FROM game.held h JOIN timing ON true
 WHERE sid=player_id AND button<>'shift' AND t>=pressed_at+interval '110 milliseconds'
 AND (prev IS NULL OR floor(extract(epoch FROM t-pressed_at)*22)>
                       floor(extract(epoch FROM prev-pressed_at)*22))
 AND EXISTS (SELECT FROM pg_stat_activity WHERE pid=h.input_pid)
 FOR SHARE OF h
 )
 SELECT game.action(player_id,button) FROM (SELECT * FROM active ORDER BY pressed_at,button) keys;
 SELECT set_config('game.key_poll',statement_timestamp()::text,false);
$$;

-- Windows sends console key transitions. Only continuous actions repeat.
CREATE OR REPLACE FUNCTION game.windows_key(player_id text,code int,pressed boolean)
RETURNS void LANGUAGE SQL AS $$
 WITH decoded AS (
 SELECT CASE code WHEN 16 THEN 'shift' WHEN 32 THEN 'f'
 WHEN 37 THEN 'a' WHEN 38 THEN 'w' WHEN 39 THEN 'd' WHEN 40 THEN 's'
 ELSE CASE WHEN code BETWEEN 65 AND 90 OR code BETWEEN 48 AND 57 THEN lower(chr(code)) END END k
 )
 SELECT CASE WHEN pressed AND k<>'shift' AND (k='i' OR EXISTS(
 SELECT FROM game.run WHERE id=player_id AND cheat_text<>'' AND cheat_until>statement_timestamp()))
 THEN game.command(player_id,k)
 WHEN pressed AND k='f' AND EXISTS(SELECT FROM game.run WHERE id=player_id AND mode='won')
 THEN game.command(player_id,'f')
 WHEN k='shift' OR strpos('wasdzxjlf',k)>0 THEN game.key_event(player_id,k,pressed)
 WHEN pressed AND strpos('q123eprmvgko',k)>0 THEN game.command(player_id,k) END FROM decoded
$$;
