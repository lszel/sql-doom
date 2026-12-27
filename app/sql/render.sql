-- SPDX-License-Identifier: GPL-2.0-only
-- SQL DOOM port, 2026-12-27. See NOTICE.md for changes and original credits.
-- Compatibility entry points for static camera tests and previews.
CREATE OR REPLACE FUNCTION game.render_scene(eye point,heading int,phase int)
RETURNS text LANGUAGE SQL STABLE AS $$
 SELECT game.room_view(eye,heading,phase,NULL,coalesce(game.bsp_region(eye),29),2,false,false,false)
$$;
CREATE OR REPLACE FUNCTION game.render(eye point,heading int) RETURNS text
LANGUAGE SQL STABLE AS $$ SELECT game.render_scene(eye,heading,0) $$;
