-- SPDX-License-Identifier: GPL-2.0-only
-- SQL DOOM port, 2026-12-27. See NOTICE.md for changes and original credits.
-- Build compact lookups once. Palette index zero is a visible color.
-- Lift the midtones without washing out pure black or bright lamps.
CREATE MATERIALIZED VIEW IF NOT EXISTS game.tones AS
WITH channels AS (
 SELECT i,j, get_byte(data,3*i+j) v
 FROM wad.lump CROSS JOIN generate_series(0,255) i CROSS JOIN generate_series(0,2) j
 WHERE name='PLAYPAL'
)
SELECT i idx,string_agg(round(255*power(v/255.0,0.79))::text,';' ORDER BY j) rgb
FROM channels GROUP BY i;
\ir ascii.sql
-- Precompute one complete 4x4 Bayer tile per brightness level.
CREATE MATERIALIZED VIEW IF NOT EXISTS game.dither_tiles AS
WITH ramp AS (SELECT '.,:;irsh239X5ASHG#&BM@' chars)
SELECT lum,string_agg(substr(chars,1+(lum*(length(chars)-1)*16+threshold*255)/4080,1),'' ORDER BY i) tile
FROM ramp CROSS JOIN generate_series(0,255) lum
CROSS JOIN unnest(ARRAY[0,8,2,10,12,4,14,6,3,11,1,9,15,7,13,5]) WITH ORDINALITY t(threshold,i)
GROUP BY lum;

CREATE OR REPLACE FUNCTION game.initial_style() RETURNS text LANGUAGE SQL STABLE AS $$
 SELECT coalesce(lower(current_setting('game.display_mode',true)),'block')
$$;

-- paint contains the ASCII density glyph followed by the ANSI colour pair.
CREATE OR REPLACE FUNCTION game.art_ink(paint text,tile text,x int,y int)
RETURNS text LANGUAGE SQL IMMUTABLE AS $$
 SELECT chr(27)||'['||substr(paint,2)||'m'||
 coalesce(substr(tile,1+4*(y&3)+(x&3),1),left(paint,1))
$$;
