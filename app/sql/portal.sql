-- SPDX-License-Identifier: GPL-2.0-only
-- SQL DOOM port, 2026-12-27. See NOTICE.md for changes and original credits.
-- Use both directed sides of the boundary. An already-open door has
-- enough headroom to pass, even though its WAD height starts at zero.
\if :compile
CREATE TEMP VIEW level_source AS
WITH sides AS MATERIALIZED (SELECT * FROM game.side WHERE level=(SELECT code FROM game.stage))
SELECT b.id,b.segment,b.door,b.back_sector IS NULL OR b.front_sector=b.back_sector AS opaque,
 b.front_sector f,b.back_sector g,
 f.floor_z flo,g.floor_z glo,
 CASE WHEN f.floor_z=f.ceiling_z THEN f.floor_z+72 ELSE f.ceiling_z END fhi,
 CASE WHEN g.floor_z=g.ceiling_z THEN g.floor_z+72 ELSE g.ceiling_z END ghi,
 coalesce(nullif(a.mid_tex,'-'),nullif(a.upper_tex,'-'),b.tex) ftop,
 coalesce(nullif(a.mid_tex,'-'),nullif(a.lower_tex,'-'),b.tex) fbase,
 coalesce(nullif(d.mid_tex,'-'),nullif(d.upper_tex,'-'),b.tex) gtop,
 coalesce(nullif(d.mid_tex,'-'),nullif(d.lower_tex,'-'),b.tex) gbase,
 a.dx fx,a.dy fy,d.dx gx,d.dy gy,
 ((b.segment)[0])[0] ax,((b.segment)[0])[1] ay,
 ((b.segment)[1])[0]-((b.segment)[0])[0] dx,((b.segment)[1])[1]-((b.segment)[0])[1] dy
FROM game.boundaries b JOIN game.edge e ON e.level=(SELECT code FROM game.stage) AND e.id=b.id
JOIN sides a ON a.id=e.front LEFT JOIN sides d ON d.id=e.back
JOIN game.regions f ON f.id=b.front_sector LEFT JOIN game.regions g ON g.id=b.back_sector;
\set cache portals
\ir cache.sql
\endif

\if :compile
CREATE TEMP VIEW level_source AS
SELECT id,game.region(point(x,y)) region FROM game.catalog;
\set cache object_floor
\ir cache.sql
\endif

-- Kept on the screen connection, never shared between terminals.
CREATE OR REPLACE FUNCTION game.viewport() RETURNS TABLE(hw int,hh int,focal float8)
LANGUAGE SQL STABLE AS $$
 SELECT CASE layout WHEN 'ultra' THEN 119 WHEN 'large' THEN 79 WHEN 'wide' THEN 51 ELSE 38 END,
 CASE layout WHEN 'ultra' THEN 34 WHEN 'large' THEN 22 WHEN 'wide' THEN 12 ELSE 10 END,
 CASE layout WHEN 'ultra' THEN 118 WHEN 'large' THEN 78 WHEN 'wide' THEN 50 ELSE 42 END::float8
 FROM (SELECT current_setting('game.layout',true) AS layout) config
$$;

-- Scan near to far, retaining just the still-visible vertical interval.
-- A column ends once the highest sill intersects the lowest lintel.
CREATE OR REPLACE FUNCTION game.door_gap(eye point)
RETURNS TABLE(gate int,gap int) LANGUAGE SQL STABLE AS $$
 SELECT door,greatest(0,least(72,((3*(192*65536-min(game.fx_distance(eye,game.map_nearest(eye,segment))))+131072)>>18)::int))
 FROM game.boundaries WHERE door IS NOT NULL GROUP BY door
$$;

CREATE OR REPLACE FUNCTION game.door_gap(eye point,player_id text)
RETURNS TABLE(gate int,gap int) LANGUAGE SQL STABLE SET jit=off AS $$
 SELECT d.gate,coalesce(s.gap,0) FROM game.gates d
 LEFT JOIN game.door_state s ON s.sid=player_id AND s.gate=d.gate WHERE player_id IS NOT NULL
 UNION ALL SELECT * FROM game.door_gap(eye) WHERE player_id IS NULL
$$;

-- Endpoints and segment deltas are integral map units. Length is
-- converted once, outside the per-column loop.
\if :compile
CREATE TEMP VIEW level_source AS
 SELECT id,game.fx(ax) x0,game.fx(ay) y0,dx::bigint ux,dy::bigint uy,
 game.fx(length(segment)) len FROM game.portals;
\set cache fx_edges
\ir cache.sql
\endif
CREATE UNIQUE INDEX IF NOT EXISTS fx_edges_id ON world.fx_edges(level_id,id);

CREATE OR REPLACE FUNCTION game.strips(eye point,heading int,zone int,player_id text)
RETURNS TABLE(col int,z float8,py_lo int,py_hi int,region int,wall text,
 tx int,ty int,near_top int,near_bottom int,ceiling int,ground int)
LANGUAGE SQL STABLE SET jit=off AS $$
WITH camera AS MATERIALIZED (
 SELECT cx/65536::float8 c,sy/65536::float8 s,cx ca,sy sa,game.fx(eye[0]) ex,game.fx(eye[1]) ey,coalesce(z.altitude,r.floor_z)+41 vz,hw,hh,focal::bigint focal
 FROM game.regions r LEFT JOIN game.floor_state z ON z.sid=player_id AND z.zone=r.id
 CROSS JOIN game.viewport() JOIN game.directions ON angle_id=(heading%360+360)%360 WHERE r.id=$3
), openings AS MATERIALIZED (
 SELECT * FROM game.door_gap(eye,player_id)
), candidates AS MATERIALIZED (
 -- A split linedef may occur in multiple leaves. Only columns already
 -- hidden before its first appearance can be discarded for the whole line.
 SELECT line_id,range_intersect_agg(hidden) hidden FROM (
 SELECT unnest(lines) line_id,hidden FROM camera CROSS JOIN LATERAL
 game.bsp_spans(eye,c,s,hw,focal,ARRAY(SELECT gate FROM openings WHERE gap=0)) v
 ) parts GROUP BY line_id
), projected AS MATERIALIZED (
 SELECT p.*,hidden,hw,focal,kx,ky,ux,uy,len,kx*uy-ky*ux det,
 kx*ca+ky*sa d1,(kx+ux*65536)*ca+(ky+uy*65536)*sa d2,
 focal*(kx*sa-ky*ca) a1,focal*((kx+ux*65536)*sa-(ky+uy*65536)*ca) a2
 FROM game.portals p JOIN game.fx_edges USING(id) JOIN candidates ON line_id=p.id CROSS JOIN camera
 CROSS JOIN LATERAL (SELECT x0-ex kx,y0-ey ky) rel
), ranges AS MATERIALIZED (
 -- Q32.32 dot products. The sign of det determines which end projects
 -- left. Keep endpoint ties, even for walls crossing the camera plane.
 SELECT *,greatest(-hw,least(hw+1,CASE WHEN det<0 THEN
 CASE WHEN d1>0 THEN game.ceil_ratio(a1,nullif(d1,0)) ELSE -hw END
 ELSE CASE WHEN d2>0 THEN game.ceil_ratio(a2,nullif(d2,0)) ELSE -hw END END))::int min_x,
 least(hw,greatest(-hw-1,CASE WHEN det<0 THEN
 CASE WHEN d2>0 THEN -game.ceil_ratio(-a2,nullif(d2,0)) ELSE hw END
 ELSE CASE WHEN d1>0 THEN -game.ceil_ratio(-a1,nullif(d1,0)) ELSE hw END END))::int max_x
 FROM projected WHERE greatest(d1,d2)>0 AND greatest(a1+hw*d1,a2+hw*d2)>=0
 AND least(a1-hw*d1,a2-hw*d2)<=0 AND det<>0
), rays AS MATERIALIZED (
 SELECT array_agg(ca*focal+sa*i ORDER BY i) rx,array_agg(sa*focal-ca*i ORDER BY i) ry
 FROM camera CROSS JOIN LATERAL generate_series(-hw,hw) i
), faces AS MATERIALIZED (
 SELECT p.*,det<0 OR g IS NULL front,
 opaque OR gap=0 solid,gap,
 CASE WHEN p.id IN (SELECT id FROM game.scrollers) THEN coalesce((SELECT elapsed FROM game.run WHERE id=player_id),0) ELSE 0 END scroll_x,
 coalesce(u.altitude,p.flo) floor_f,coalesce(v.altitude,p.glo) floor_g,
 CASE WHEN p.id IN (SELECT line FROM game.button b JOIN game.run r ON r.id=b.sid
 WHERE b.sid=player_id AND r.elapsed<b.until_tick) THEN 'SW2COMP' ELSE p.fbase END face_base
 FROM ranges p LEFT JOIN openings ON gate=p.door
 LEFT JOIN game.floor_state u ON u.sid=player_id AND u.zone=p.f
 LEFT JOIN game.floor_state v ON v.sid=player_id AND v.zone=p.g
), hits AS MATERIALIZED (
 -- Solve eye + t*ray = start + u*segment with integer cross products.
 SELECT i,p.id,solid,(det*focal<<16)/nullif(den,0) depth_fx,
 (kx*vy-ky*vx)/nullif(den,0) fraction_fx
 FROM faces p CROSS JOIN rays CROSS JOIN LATERAL generate_series(min_x,max_x) i
 CROSS JOIN LATERAL (SELECT rx[i+hw+1] vx,ry[i+hw+1] vy) dir
 CROSS JOIN LATERAL (SELECT vx*uy-vy*ux den) cross_prod
 WHERE NOT hidden @> i
), depths AS (
 -- Keep ties for shared endpoints. Only a solid wall or a fully
 -- closed door can hide the entire remaining column.
 SELECT *,min(dist) FILTER(WHERE solid) OVER (PARTITION BY i) stop_z
 FROM (SELECT i,id,fraction_fx,greatest(655,depth_fx) dist,solid
 FROM hits WHERE depth_fx>65 AND fraction_fx BETWEEN 0 AND 65536) z
), ordered AS MATERIALIZED (
 SELECT i,id,front,faces.solid,CASE WHEN front THEN f ELSE g END reg,dist,
 camera.vz,camera.hh,camera.focal,CASE WHEN front THEN CASE WHEN door=f THEN greatest(fhi,flo+gap) ELSE fhi END ELSE CASE WHEN door=g THEN greatest(ghi,glo+gap) ELSE ghi END END hi,CASE WHEN front THEN floor_f ELSE floor_g END lo,
 CASE WHEN door=f THEN least(ghi,floor_f+gap) WHEN door=g THEN least(fhi,floor_g+gap) ELSE least(fhi,ghi) END lintel,greatest(floor_f,floor_g) sill,
 CASE WHEN front THEN ftop ELSE gtop END top_tex,CASE WHEN front THEN face_base ELSE gbase END bottom_tex,
 CASE WHEN front THEN fx+scroll_x ELSE gx END+((len*CASE WHEN front THEN fraction_fx ELSE 65536-fraction_fx END)>>32)::int along,
 CASE WHEN front THEN fy ELSE gy END+coalesce(gap,0) voff
 FROM depths JOIN faces USING(id) CROSS JOIN camera WHERE stop_z IS NULL OR dist<=stop_z
), clipped AS MATERIALIZED (
 SELECT *,CASE WHEN solid THEN 2*hh+2 ELSE game.ceil_ratio((focal*(vz-lintel)<<17)+dist,2*dist)::int END t,
 CASE WHEN solid THEN 2*hh+2 ELSE game.ceil_ratio((focal*(vz-sill)<<17)+dist,2*dist)::int END b,
 game.ceil_ratio((focal*(vz-hi)<<17)+dist,2*dist)::int nt,game.ceil_ratio((focal*(vz-lo)<<17)+dist,2*dist)::int nb
 FROM ordered
), spans AS (
 SELECT *,greatest(-2*hh,max(t) OVER w) first_y,least(2*hh+2,min(b) OVER w) end_y
 FROM clipped WINDOW w AS (PARTITION BY i ORDER BY dist,id ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING)
)
SELECT i,dist/65536::float8,y1,y2,reg,tex,along,voff+hi-vz,nt,nb,hi-vz,vz-lo
FROM spans CROSS JOIN LATERAL (VALUES
 (first_y,least(end_y,t)-1,top_tex),
 (greatest(first_y,b,t),end_y-1,bottom_tex)
) bands(y1,y2,tex)
WHERE y1<=y2
$$;

CREATE OR REPLACE FUNCTION game.strips(eye point,heading int,zone int)
RETURNS TABLE(col int,z float8,py_lo int,py_hi int,region int,wall text,
 tx int,ty int,near_top int,near_bottom int,ceiling int,ground int)
LANGUAGE SQL STABLE AS $$ SELECT * FROM game.strips(eye,heading,zone,NULL) $$;
