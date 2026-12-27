-- SPDX-License-Identifier: GPL-2.0-only
-- SQL DOOM port, 2026-12-27. See NOTICE.md for changes and original credits.
-- Doom stores child 0 on the right, child 1 on the left. Bit 15
-- distinguishes a subsector from another node; root = last node.
CREATE OR REPLACE VIEW wad.bsp_child AS
SELECT level,id,side,wad.s(b,0) x,wad.s(b,2) y,wad.s(b,4) dx,wad.s(b,6) dy,
 wad.s(b,8+8*side) ymax,wad.s(b,10+8*side) ymin,
 wad.s(b,12+8*side) xmin,wad.s(b,14+8*side) xmax,wad.u(b,24+2*side) child
FROM wad.records CROSS JOIN generate_series(0,1) side WHERE name='NODES';
CREATE OR REPLACE VIEW wad.subsector AS
SELECT level,id,wad.u(b,0) n,wad.u(b,2) first_seg FROM wad.records WHERE name='SSECTORS';
CREATE OR REPLACE VIEW wad.seg AS
SELECT level,id,wad.u(b,0) v1,wad.u(b,2) v2,wad.u(b,4) angle,wad.u(b,6) line_id,
 wad.u(b,8) side,wad.u(b,10) line_offset FROM wad.records WHERE name='SEGS';

-- Compile each subtree to a set of original linedefs. This preserves
-- texture offsets across split segs and avoids rounding gaps at BSP cuts.
\if :compile
 CREATE TEMP VIEW level_source AS SELECT * FROM wad.seg WHERE level=:'level';
 \set cache seg
 \ir cache.sql
 CREATE TEMP VIEW level_source AS SELECT * FROM wad.subsector WHERE level=:'level';
 \set cache subsector
 \ir cache.sql
 CREATE TEMP VIEW level_source AS SELECT level,id,side,x,y,dx,dy,ymax,ymin,xmin xlo,xmax xhi,child FROM wad.bsp_child WHERE level=:'level';
 \set cache bsp_child
 \ir cache.sql
CREATE TEMP VIEW level_source AS
WITH RECURSIVE nodes AS MATERIALIZED (SELECT * FROM game.bsp_child WHERE level=(SELECT code FROM game.stage)),
segs AS MATERIALIZED (SELECT * FROM game.seg WHERE level=(SELECT code FROM game.stage)),
leaves AS MATERIALIZED (SELECT * FROM game.subsector WHERE level=(SELECT code FROM game.stage)),
upward(child,line_id) AS (
 SELECT 32768+l.id,s.line_id FROM leaves l JOIN segs s ON s.id BETWEEN l.first_seg AND l.first_seg+l.n-1
 UNION
 SELECT n.id,u.line_id FROM upward u JOIN nodes n ON n.child=u.child
), groups AS (
 SELECT child,array_agg(line_id) lines FROM upward GROUP BY child
)
SELECT n.id,n.side,n.child,n.xlo,n.xhi,n.ymin,n.ymax,g.lines
FROM nodes n JOIN groups g USING(child);
\set cache bsp_tree
\ir cache.sql
\endif
CREATE UNIQUE INDEX IF NOT EXISTS bsp_parent_side ON world.bsp_tree(level_id,id,side);

-- The two horizontal frustum planes are linear in map coordinates.
-- Their extrema over a child box occur at corners. Keep a two-unit
-- margin for integer split vertices, and stop at fully visible subtrees.
CREATE OR REPLACE FUNCTION game.bsp_lines(eye point,c float8,s float8,hw int,focal float8)
RETURNS TABLE(line_id int) LANGUAGE SQL STABLE SET jit=off AS $$
WITH RECURSIVE planes AS (
 SELECT hw*c+focal*s ax,hw*s-focal*c ay,hw*c-focal*s bx,hw*s+focal*c by_
), walk(child,lines,done) AS (
 SELECT max(id),NULL::int[],false FROM game.bsp_tree
 UNION ALL
 SELECT t.child,t.lines,t.child>=32768 OR cardinality(t.lines)<=8 OR
 (da-ra>=0 AND db-rb>=0)
 FROM walk w JOIN game.bsp_tree t ON t.id=w.child CROSS JOIN planes
 CROSS JOIN LATERAL (SELECT (t.xlo+t.xhi)*0.5::float8-eye[0] x,
 (t.ymin+t.ymax)*0.5::float8-eye[1] y,(t.xhi-t.xlo)*0.5::float8+2 rx,
 (t.ymax-t.ymin)*0.5::float8+2 ry) box
 CROSS JOIN LATERAL (SELECT ax*box.x+ay*box.y da,bx*box.x+by_*box.y db,
 abs(ax)*rx+abs(ay)*ry ra,abs(bx)*rx+abs(by_)*ry rb) dist
 WHERE NOT w.done AND da+ra>=0 AND db+rb>=0
)
SELECT DISTINCT unnest(lines) FROM walk WHERE done
$$;

-- R_PointInSubsector. Encode each leaf as -(sector+1), using the
-- first directed seg of the subsector, as in P_GroupLines.
\if :compile
CREATE TEMP VIEW level_source AS
WITH leaves AS MATERIALIZED (
 SELECT l.id+32768 child,CASE WHEN s.side=0 THEN b.front_sector ELSE b.back_sector END sector
 FROM game.subsector l JOIN game.seg s ON s.level=l.level AND s.id=l.first_seg
 JOIN game.boundaries b ON b.id=s.line_id WHERE l.level=(SELECT code FROM game.stage)
)
SELECT n.id,n.x,n.y,n.dx,n.dy,
 array_agg(coalesce(-1-l.sector,n.child) ORDER BY n.side) children
FROM game.bsp_child n LEFT JOIN leaves l USING(child)
WHERE n.level=(SELECT code FROM game.stage) GROUP BY n.id,n.x,n.y,n.dx,n.dy;
\set cache bsp_partition
\ir cache.sql
\endif
CREATE UNIQUE INDEX IF NOT EXISTS bsp_partition_id ON world.bsp_partition(level_id,id);

CREATE OR REPLACE FUNCTION game.bsp_region(p point)
RETURNS int LANGUAGE SQL STABLE STRICT SET jit=off AS $$
 WITH RECURSIVE path(node) AS (
 SELECT max(id) FROM game.bsp_partition
 UNION ALL
 SELECT n.children[1+(CASE
 WHEN n.dx=0 THEN CASE WHEN p[0]<=n.x THEN n.dy>0 ELSE n.dy<0 END
 WHEN n.dy=0 THEN CASE WHEN p[1]<=n.y THEN n.dx<0 ELSE n.dx>0 END
 ELSE ((game.fx(p[1]-n.y)*n.dx)>>16)>=((game.fx(p[0]-n.x)*n.dy)>>16) END)::int]
 FROM path JOIN game.bsp_partition n ON n.id=path.node
 )
 SELECT -1-node FROM path WHERE node<0
$$;
