-- SPDX-License-Identifier: GPL-2.0-only
-- SQL DOOM port, 2026-12-27. See NOTICE.md for changes and original credits.
-- Client supplies console geometry and available processors.
SELECT :term_w>=103 AND :term_h>=30 AS wide_mode,
       :term_w>=159 AND :term_h>=50 AS large_mode,
       :term_w>=239 AND :term_h>=74 AS ultra_mode,
       :term_h<26 AS compact_mode
\gset
\if :wide_mode
 \set wide 1
\endif
\if :large_mode
 \set large 1
\endif
\if :ultra_mode
 \set ultra 1
 \unset large
\endif
\if :compact_mode
 \set short 1
\endif
\if :{?helper}
\else
 SELECT CASE WHEN :cores<6 THEN 1 WHEN :'ultra_mode'::boolean THEN 4
             WHEN :'large_mode'::boolean THEN 3 ELSE 1 END AS lanes
 \gset
 SELECT :lanes;
 \if :large_mode
  SELECT :lanes>1 AS use_pipeline \gset
  \if :use_pipeline
   \set pipeline 1
  \endif
 \endif
\endif
\ir terminal.sql
