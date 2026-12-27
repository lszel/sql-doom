-- SPDX-License-Identifier: GPL-2.0-only
-- SQL DOOM port, 2026-12-27. See NOTICE.md for changes and original credits.
-- Build the pressed variant of the E1M1 computer switch. Its backing
-- layers are identical to SW1COMP. Overlay the final patch, preserving
-- the backing pixels in every transparent run.
CREATE MATERIALIZED VIEW IF NOT EXISTS game.switch_columns AS
WITH RECURSIVE definition AS (
 SELECT l.data,wad.le32(l.data,4+4*t.id)+22+10*(t.layers-1) p
 FROM wad.texture t JOIN wad.lump l ON l.name=t.source WHERE t.texture_name='SW2COMP'
), patch AS MATERIALIZED (
 SELECT wad.s(d.data,d.p) ox,wad.s(d.data,d.p+2) oy,l.data
 FROM definition d JOIN wad.lump n ON n.name='PNAMES'
 JOIN wad.lump l ON l.kind='patch' AND l.name=wad.label(n.data,4+8*wad.u(d.data,d.p+4))
 ORDER BY l.idx DESC LIMIT 1
), runs(x,p) AS (
 SELECT x,wad.le32(data,8+4*x) FROM patch CROSS JOIN LATERAL generate_series(0,wad.u(data,0)-1) x
 UNION ALL
 SELECT x,p+4+get_byte(data,p+1) FROM runs CROSS JOIN patch WHERE get_byte(data,p)<>255
), overlay AS (
 SELECT ox+x tx,oy+get_byte(data,p)+j+1 ty,get_byte(data,p+3+j) color
 FROM runs CROSS JOIN patch CROSS JOIN LATERAL generate_series(0,
 CASE WHEN get_byte(data,p)=255 THEN -1 ELSE get_byte(data,p+1)-1 END) j
)
SELECT 'SW2COMP'::text texture_name,c.tx,array_agg(coalesce(o.color,c.colors[y]) ORDER BY y) colors
FROM game.color_pixels c CROSS JOIN LATERAL generate_subscripts(c.colors,1) y
LEFT JOIN overlay o ON o.tx=c.tx AND o.ty=y WHERE c.texture_name='SW1COMP' GROUP BY c.tx;
CREATE OR REPLACE VIEW game.texture_columns AS
 SELECT * FROM game.color_pixels UNION ALL SELECT * FROM game.extra_columns
 UNION ALL SELECT * FROM game.switch_columns;
CREATE OR REPLACE VIEW game.sizes AS
 SELECT DISTINCT texture_name,width FROM game.layers UNION SELECT DISTINCT texture_name,width FROM game.detail_layers
 UNION SELECT 'SW2COMP',count(*)::int FROM game.switch_columns;
