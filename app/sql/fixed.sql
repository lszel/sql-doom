-- SPDX-License-Identifier: GPL-2.0-only
-- SQL DOOM port, 2026-12-27. See NOTICE.md for changes and original credits.
-- Signed Q16.16. Use bigint for products, shift for floor, and
-- convert to PostgreSQL geometry only at the point/lseg boundary.
CREATE OR REPLACE FUNCTION game.fx(v float8) RETURNS bigint LANGUAGE SQL IMMUTABLE STRICT PARALLEL SAFE AS $$
 SELECT round(v*65536)::bigint
$$;
CREATE OR REPLACE FUNCTION game.fx_point(x bigint,y bigint) RETURNS point LANGUAGE SQL IMMUTABLE STRICT PARALLEL SAFE AS $$
 SELECT point(x/65536::float8,y/65536::float8)
$$;
-- Positive denominator. PostgreSQL integer division truncates toward zero.
CREATE OR REPLACE FUNCTION game.ceil_ratio(n bigint,d bigint) RETURNS bigint LANGUAGE SQL IMMUTABLE STRICT PARALLEL SAFE AS $$
 -- Add d-1 only for nonnegative n. The strict expression is inlined
 -- by PostgreSQL even in the hot per-column projection loop.
 SELECT (n+((d-1) & ~(n>>63)))/d
$$;

-- Preserve the client's exact degree controls. Fine angles are used by
-- projectiles and the 20-bit weapon spread (two fine steps per unit).
CREATE MATERIALIZED VIEW IF NOT EXISTS game.directions AS
 SELECT i angle_id,game.fx(cos(radians(i))) cx,game.fx(sin(radians(i))) sy FROM generate_series(0,359)i;
CREATE UNIQUE INDEX IF NOT EXISTS directions_key ON game.directions(angle_id);
CREATE MATERIALIZED VIEW IF NOT EXISTS game.fine AS
 SELECT i angle_id,game.fx(cos(i*pi()/4096)) cx,game.fx(sin(i*pi()/4096)) sy FROM generate_series(0,8191)i;
CREATE UNIQUE INDEX IF NOT EXISTS fine_key ON game.fine(angle_id);
CREATE MATERIALIZED VIEW IF NOT EXISTS game.slopes AS
 SELECT i slope,round(atan(i/2048::float8)*4096/pi())::int turn FROM generate_series(0,2048)i;
CREATE UNIQUE INDEX IF NOT EXISTS slopes_key ON game.slopes(slope);
CREATE OR REPLACE FUNCTION game.fine_angle(x bigint,y bigint) RETURNS int LANGUAGE SQL STABLE STRICT AS $$
 SELECT (CASE WHEN y<0 THEN -1 ELSE 1 END *
 CASE WHEN x<0 THEN 4096-a ELSE a END)&8191
 FROM (SELECT CASE WHEN abs(y)>abs(x) THEN 2048-turn ELSE turn END a
 FROM game.slopes WHERE slope=least(abs(x),abs(y))*2048/greatest(1,abs(x),abs(y))) t
$$;

-- Sky ray offsets in 16.16 sky columns for each supported lens.
CREATE MATERIALIZED VIEW IF NOT EXISTS game.sky_angle AS
 SELECT lens,i col,game.fx(degrees(atan(i/lens::float8))*256/90) offset_fx
 FROM unnest(ARRAY[42,50,78,118]) lens CROSS JOIN generate_series(-119,119) i;
CREATE UNIQUE INDEX IF NOT EXISTS sky_angle_key ON game.sky_angle(lens,col);

-- Squared map distances are Q32.32. No square root for range tests.
CREATE OR REPLACE FUNCTION game.fx_dist2(a point,b point) RETURNS bigint LANGUAGE SQL IMMUTABLE STRICT AS $$
 SELECT game.fx(a[0]-b[0])*game.fx(a[0]-b[0])+game.fx(a[1]-b[1])*game.fx(a[1]-b[1])
$$;
-- Integer Newton iteration. max + min/2 is a close initial estimate.
CREATE OR REPLACE FUNCTION game.fx_distance(a point,b point) RETURNS bigint LANGUAGE SQL IMMUTABLE STRICT AS $$
 WITH RECURSIVE delta AS (
 SELECT abs(game.fx(a[0]-b[0])) dx,abs(game.fx(a[1]-b[1])) dy
 ), roots(n,x) AS (
 SELECT dx*dx+dy*dy,greatest(dx,dy)+(least(dx,dy)>>1) FROM delta
 UNION ALL
 SELECT n,(x+n/x)>>1 FROM roots WHERE x>0 AND x>n/nullif(x,0)
 )
 SELECT min(x) FROM roots
$$;

-- WAD lines have integral endpoints. Keep their unscaled direction
-- so the projection can be multiplied before division without overflow.
CREATE OR REPLACE FUNCTION game.map_nearest(p point,edge lseg) RETURNS point LANGUAGE SQL IMMUTABLE STRICT AS $$
 WITH line AS (
 SELECT (edge)[0] anchor,(((edge)[1])[0]-((edge)[0])[0])::bigint dx,
 (((edge)[1])[1]-((edge)[0])[1])::bigint dy
 ), projection AS (
 SELECT *,dx*dx+dy*dy len2,game.fx(p[0]-anchor[0])*dx+game.fx(p[1]-anchor[1])*dy dot FROM line
 )
 SELECT CASE WHEN dot<=0 THEN anchor WHEN dot>=len2*65536 THEN (edge)[1]
 ELSE game.fx_point(game.fx(anchor[0])+dx*dot/len2,game.fx(anchor[1])+dy*dot/len2) END
 FROM projection
$$;
CREATE OR REPLACE FUNCTION game.map_gap2(p point,edge lseg) RETURNS bigint LANGUAGE SQL IMMUTABLE STRICT AS $$
 SELECT game.fx_dist2(p,q) FROM (SELECT game.map_nearest(p,edge) q OFFSET 0) nearest
$$;
-- Missiles have fractional endpoints. Compare the perpendicular distance
-- by cross product after checking both ends of the swept segment.
CREATE OR REPLACE FUNCTION game.bolt_contact(p point,a point,b point) RETURNS boolean LANGUAGE SQL IMMUTABLE STRICT AS $$
 SELECT CASE WHEN dx*vx+dy*vy<=0 THEN game.fx_dist2(p,a)<(256::bigint<<32)
 WHEN dx*vx+dy*vy>=vx*vx+vy*vy THEN game.fx_dist2(p,b)<(256::bigint<<32)
 ELSE abs(dx*vy-dy*vx)<(game.fx_distance(a,b)<<20) END
 FROM (SELECT game.fx(p[0]-a[0]) dx,game.fx(p[1]-a[1]) dy,
 game.fx(b[0]-a[0]) vx,game.fx(b[1]-a[1]) vy) v
$$;
