-- SPDX-License-Identifier: GPL-2.0-only
-- SQL DOOM port, 2026-12-27. See NOTICE.md for changes and original credits.
-- Terminal geometry belongs to the session, including across a level restart.
CREATE UNLOGGED TABLE IF NOT EXISTS game.terminal_size(
 sid text PRIMARY KEY REFERENCES game.run(id) ON DELETE NO ACTION DEFERRABLE INITIALLY DEFERRED,
 cols int NOT NULL CHECK(cols>0), rows_ int NOT NULL CHECK(rows_>0)
);
CREATE OR REPLACE FUNCTION game.ansi_picture(scene text,cols int,height int,image_width int)
RETURNS text LANGUAGE SQL IMMUTABLE STRICT AS $$
 WITH picture AS MATERIALIZED (SELECT string_to_array(scene,'|') lines),
 layout AS (SELECT lines,greatest(0,cardinality(lines)-height) skip,
 1+greatest(0,(height-cardinality(lines))/2) top_y,1+(cols-image_width)/2 left_x FROM picture)
 SELECT CASE WHEN cols<image_width OR height<22 THEN chr(27)||'[HResize to '||image_width||' x 22 or larger. Q quits.'
 ELSE (SELECT string_agg(chr(27)||'['||(top_y+CASE WHEN n=1 THEN 0 ELSE n-1-skip END)||';'||left_x||'H'||line,'' ORDER BY n)
 FROM unnest(lines) WITH ORDINALITY a(line,n) WHERE n=1 OR n>skip+1) END FROM layout
$$;

-- Preserve the render timestamp. Each payload can replace any earlier picture.
CREATE OR REPLACE FUNCTION game.ansi_frame(player_id text,raw text)
RETURNS text LANGUAGE SQL STABLE STRICT AS $$
 SELECT CASE WHEN left(raw,1)='~' THEN '~'||split_part(raw,'~',2)||'~' ELSE '' END ||
 cols||'/'||rows_||'|'||game.ansi_picture(
 CASE WHEN left(raw,1)='~' THEN substr(raw,3+length(split_part(raw,'~',2))) ELSE raw END,
 cols,rows_,2*hw+1)
 FROM game.terminal_size CROSS JOIN game.viewport() WHERE sid=player_id
$$;

-- Restart reuses the id. Only final disconnect releases the geometry.
CREATE OR REPLACE FUNCTION game.close_terminal(player_id text) RETURNS void LANGUAGE SQL AS $$
 DELETE FROM game.terminal_size WHERE sid=player_id;
 DELETE FROM game.run WHERE id=player_id
$$;
