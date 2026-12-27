-- SPDX-License-Identifier: GPL-2.0-only
-- SQL DOOM port, 2026-12-27. See NOTICE.md for changes and original credits.
-- Read just the directory and selected entries, never the sound or music payloads.
CREATE TEMP TABLE header AS SELECT pg_read_binary_file(:'iwad',0,12) b;
CREATE TEMP TABLE valid_header(ok boolean NOT NULL CHECK(ok));
INSERT INTO valid_header SELECT substring(b,1,4)='IWAD'::bytea AND le32(b,4) BETWEEN 360 AND 65536 FROM header;
CREATE TEMP TABLE directory AS
WITH raw AS MATERIALIZED (
 SELECT le32(b,4) n,pg_read_binary_file(:'iwad',le32(b,8),16*le32(b,4)) bytes FROM header
)
SELECT i idx,label(bytes,16*i+8) name,le32(bytes,16*i) pos,le32(bytes,16*i+4) size
FROM raw CROSS JOIN LATERAL generate_series(0,n-1) i;
