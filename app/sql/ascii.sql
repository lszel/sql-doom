-- SPDX-License-Identifier: GPL-2.0-only
-- SQL DOOM port, 2026-12-27. See NOTICE.md for changes and original credits.
-- Build terminal ink from the same palette as the half-block renderer.
-- The first character encodes density, the rest is true-colour foreground.
CREATE OR REPLACE FUNCTION game.ascii_ink(rgb text) RETURNS text
LANGUAGE SQL IMMUTABLE STRICT AS $$
 WITH c AS (SELECT string_to_array(rgb,';')::int[] a),
 tone AS (SELECT a,(a[1]*3+a[2]*6+a[3])/10 lum FROM c)
 SELECT substr('   ..,:-~=+*ox%#@',1+least(16,greatest(0,lum-20)/9),1)||
 '38;2;'||least(255,18+a[1]*4/3)||';'||least(255,21+a[2]*4/3)||';'||
 least(255,36+a[3]*4/3)||';48;2;5;8;19' FROM tone
$$;

CREATE MATERIALIZED VIEW IF NOT EXISTS game.character_palette AS
 SELECT idx,rgb,game.ascii_ink(rgb) paint,
 (a[1]*3+a[2]*6+a[3])/10 lum FROM game.tones
 CROSS JOIN LATERAL (SELECT string_to_array(rgb,';')::int[] a) channels;
