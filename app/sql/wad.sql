-- SPDX-License-Identifier: GPL-2.0-only
-- SQL DOOM port, 2026-12-27. See NOTICE.md for changes and original credits.
CREATE OR REPLACE FUNCTION u(b bytea,p int) RETURNS int LANGUAGE sql IMMUTABLE STRICT AS
$$ SELECT get_byte(b,p)+256*get_byte(b,p+1) $$;
CREATE OR REPLACE FUNCTION s(b bytea,p int) RETURNS int LANGUAGE sql IMMUTABLE STRICT AS
$$ SELECT (wad.u(b,p)+32768)%65536-32768 $$;
CREATE OR REPLACE FUNCTION label(b bytea,p int) RETURNS text LANGUAGE sql IMMUTABLE STRICT AS
$$ SELECT convert_from(rtrim(substring(b FROM p+1 FOR 8),decode('00','hex')),'SQL_ASCII') $$;
CREATE OR REPLACE FUNCTION le32(b bytea,p int) RETURNS int LANGUAGE sql IMMUTABLE STRICT AS
$$ SELECT wad.u(b,p)+65536*wad.u(b,p+2) $$;
\ir read.sql
CREATE TEMP TABLE checks(ok boolean NOT NULL CHECK(ok));
-- Each map must have all ten distinct records, including E1M1 through E1M9.
INSERT INTO checks
 SELECT count(*) IN (9,36) AND count(*) FILTER (WHERE level ~ '^E1M[1-9]$')=9
 AND bool_and(parts=10 AND names=10)
 FROM (SELECT level,count(*) parts,count(DISTINCT name) names
       FROM stage WHERE kind='map' GROUP BY level) maps;
TRUNCATE lump;
INSERT INTO lump SELECT idx,kind,nullif(level,'-'),name,data FROM stage;
CREATE OR REPLACE VIEW records AS
SELECT level,name,p/stride AS id,substring(data FROM p+1 FOR stride) AS b
FROM wad.lump JOIN (VALUES ('VERTEXES',4),('LINEDEFS',14),('SIDEDEFS',30),('SECTORS',26),
 ('THINGS',10),('NODES',28),('SEGS',12),('SSECTORS',4)) t(name,stride) USING(name)
CROSS JOIN LATERAL generate_series(0,length(data)-1,stride) p WHERE kind='map';
CREATE OR REPLACE VIEW vertex AS SELECT level,id,s(b,0) x,s(b,2) y FROM records WHERE name='VERTEXES';
CREATE OR REPLACE VIEW thing AS SELECT level,id,s(b,0) x,s(b,2) y,u(b,4) angle,u(b,6) type,u(b,8) flags FROM records WHERE name='THINGS';
CREATE OR REPLACE VIEW edge AS SELECT level,id,u(b,0) v1,u(b,2) v2,u(b,4) flags,u(b,6) special,u(b,8) tag,s(b,10) front,s(b,12) back FROM records WHERE name='LINEDEFS';
CREATE OR REPLACE VIEW side AS SELECT level,id,s(b,0) dx,s(b,2) dy,label(b,4) upper_tex,label(b,12) lower_tex,label(b,20) mid_tex,u(b,28) sector FROM records WHERE name='SIDEDEFS';
CREATE OR REPLACE VIEW sector AS SELECT level,id,s(b,0) floor_z,s(b,2) ceiling_z,label(b,4) floor_tex,label(b,12) ceiling_tex,s(b,20) light,u(b,22) special,u(b,24) tag FROM records WHERE name='SECTORS';
CREATE OR REPLACE VIEW texture AS
SELECT name AS source,i AS id,label(data,p) AS texture_name,u(data,p+12) AS width,u(data,p+14) AS height,u(data,p+20) AS layers
FROM lump CROSS JOIN LATERAL generate_series(0,le32(data,0)-1) i
CROSS JOIN LATERAL (SELECT le32(data,4+i*4) p) offsets WHERE name IN ('TEXTURE1','TEXTURE2');
INSERT INTO checks SELECT bool_and(width>0 AND height>0 AND layers>0) FROM texture;
INSERT INTO checks SELECT count(DISTINCT level)=(SELECT count(DISTINCT level) FROM lump) FROM thing WHERE type=1;
