-- SPDX-License-Identifier: GPL-2.0-only
-- SQL DOOM port, 2026-12-27. See NOTICE.md for changes and original credits.
-- Cache both branches in a single indexed record. A leaf has no children.
\if :compile
CREATE TEMP VIEW level_source AS
WITH boxes AS (
 SELECT child,xlo-2 xl,xhi+2 xr,ymin-2 yb,ymax+2 yt,lines FROM game.bsp_tree
 UNION ALL SELECT max(id),min(xlo)-2,max(xhi)+2,min(ymin)-2,max(ymax)+2,NULL FROM game.bsp_tree
)
SELECT b.*,p.x,p.y,p.dx,p.dy,r.child right_id,l.child left_id
FROM boxes b LEFT JOIN game.bsp_partition p ON p.id=b.child
LEFT JOIN game.bsp_tree r ON r.id=b.child AND r.side=0
LEFT JOIN game.bsp_tree l ON l.id=b.child AND l.side=1;
\set cache bsp_nodes
\ir cache.sql
\endif
CREATE UNIQUE INDEX IF NOT EXISTS bsp_node_index ON world.bsp_nodes(level_id,child);

-- Clip using actual SEGS, never the entire linedef across a BSP split.
-- Rounded vertices off their source line cannot prove full occlusion.
\if :compile
CREATE TEMP VIEW level_source AS
WITH segs AS MATERIALIZED (SELECT * FROM game.seg WHERE level=(SELECT code FROM game.stage)),
vertices AS MATERIALIZED (SELECT * FROM game.vertex WHERE level=(SELECT code FROM game.stage))
SELECT 32768+l.id leaf,b.door,a.x ax,a.y ay,z.x bx,z.y by_
FROM game.subsector l JOIN segs s ON s.id BETWEEN l.first_seg AND l.first_seg+l.n-1
JOIN vertices a ON a.id=s.v1 JOIN vertices z ON z.id=s.v2
JOIN game.boundaries b ON b.id=s.line_id
WHERE l.level=(SELECT code FROM game.stage) AND (b.back_sector IS NULL OR b.door IS NOT NULL)
AND point(a.x,a.y) <@ b.segment AND point(z.x,z.y) <@ b.segment;
\set cache bsp_occluders
\ir cache.sql
\endif
CREATE INDEX IF NOT EXISTS bsp_occluder_leaf ON world.bsp_occluders(level_id,leaf);

-- R_RenderBSPNode: stack[1] is the next pending child. A far child's
-- box is tested only after all nearer leaves have updated solidsegs.
CREATE OR REPLACE FUNCTION game.bsp_spans(eye point,c float8,s float8,hw int,focal float8,closed int[])
RETURNS TABLE(leaf int,lines int[],hidden int4multirange) LANGUAGE SQL STABLE ROWS 32 SET jit=off AS $$
WITH RECURSIVE basis AS MATERIALIZED (
 SELECT game.fx(c) ca,game.fx(s) sa,game.fx(eye[0]) ex,game.fx(eye[1]) ey,focal::bigint fl
), walk(stack,covered,visited,prior_mask,leaf_lines) AS (
 SELECT ARRAY[max(id)],'{}'::int4multirange,NULL::int,NULL::int4multirange,NULL::int[] FROM game.bsp_partition
 UNION ALL
 SELECT CASE WHEN visible AND n.right_id IS NOT NULL THEN
 (CASE WHEN on_left THEN ARRAY[n.left_id,n.right_id] ELSE ARRAY[n.right_id,n.left_id] END)
 || w.stack[2:] ELSE w.stack[2:] END,
 w.covered+coalesce(blocked,'{}'::int4multirange),
 CASE WHEN visible AND n.right_id IS NULL THEN n.child END,w.covered,
 CASE WHEN n.right_id IS NULL THEN n.lines END
 -- The stack has exactly one current node. Keep this a single indexed
 -- lookup rather than scanning the entire tree at each recursive step.
 FROM walk w CROSS JOIN LATERAL (
 SELECT * FROM game.bsp_nodes WHERE child=w.stack[1] LIMIT 1
 ) n CROSS JOIN basis
 CROSS JOIN LATERAL (SELECT CASE WHEN n.dx=0 THEN (eye[0]<=n.x)=(n.dy>0)
 WHEN n.dy=0 THEN (eye[1]<=n.y)=(n.dx<0)
 ELSE (((ey-n.y*65536)*n.dx)>>16)>=(((ex-n.x*65536)*n.dy)>>16) END on_left) side
 -- R_CheckBBox: extrema of a projected rectangle are at its corners
 -- when entirely ahead. Keep boxes crossing the camera plane conservative.
 CROSS JOIN LATERAL (
 SELECT max(d)>0 AND max(a+hw*d)>=0 AND min(a-hw*d)<=0 AND
 NOT (w.covered @> CASE WHEN min(d)<=4294967 THEN int4range(-hw,hw+1)
 ELSE int4range(greatest(-hw,least(hw,min(a/nullif(d,0))-1))::int,
                greatest(-hw,least(hw,max(a/nullif(d,0))+1))::int+1) END) visible
 FROM (VALUES(n.xl,n.yb),(n.xl,n.yt),(n.xr,n.yb),(n.xr,n.yt)) v(x,y)
 CROSS JOIN LATERAL (SELECT (v.x*65536-ex)*ca+(v.y*65536-ey)*sa d,
 fl*((v.x*65536-ex)*sa-(v.y*65536-ey)*ca) a) q
 ) box
 LEFT JOIN LATERAL (
 SELECT range_agg(int4range(lo,hi)) FILTER(WHERE lo<hi) blocked
 FROM game.bsp_occluders o
 CROSS JOIN LATERAL (SELECT (ax*65536-ex)*ca+(ay*65536-ey)*sa d1,
 (bx*65536-ex)*ca+(by_*65536-ey)*sa d2,
 fl*((ax*65536-ex)*sa-(ay*65536-ey)*ca) a1,
 fl*((bx*65536-ex)*sa-(by_*65536-ey)*ca) a2) q
 -- Exclude shared endpoint columns, which can have two equal-depth hits.
 CROSS JOIN LATERAL (SELECT greatest(-hw,least(hw+1,1-game.ceil_ratio(-a1,nullif(d1,0))))::int lo,
 greatest(-hw,least(hw+1,game.ceil_ratio(a2,nullif(d2,0))))::int hi) bounds
 WHERE visible AND n.child>=32768 AND o.leaf=n.child AND (door IS NULL OR door=ANY(closed))
 AND d1>4294967 AND d2>4294967
 ) clip ON true
 WHERE NOT w.covered @> int4range(-hw,hw+1)
)
SELECT visited,leaf_lines,prior_mask FROM walk WHERE visited IS NOT NULL
$$;

CREATE OR REPLACE FUNCTION game.bsp_visible(eye point,c float8,s float8,hw int,focal float8,closed int[])
RETURNS TABLE(leaf int,lines int[]) LANGUAGE SQL STABLE AS $$
 SELECT leaf,lines FROM game.bsp_spans(eye,c,s,hw,focal,closed)
$$;
