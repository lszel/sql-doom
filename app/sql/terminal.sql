-- SPDX-License-Identifier: GPL-2.0-only
-- SQL DOOM port, 2026-12-27. See NOTICE.md for changes and original credits.
\if :{?wide}
 \if :wide
  SET game.layout = 'wide';
 \endif
\endif
\if :{?large}
 SET game.layout='large';
 SET application_name='SQL DOOM 159x50';
\endif
\if :{?ultra}
 SET game.layout='ultra';
 SET application_name='SQL DOOM 239x74';
\endif
\if :{?short}
 SET game.short='1';
\endif
\if :{?helper}
 SET game.pipeline='helper';
 \if :{?large}
 \else
  SET game.layout='ultra';
 \endif
 SET application_name='SQL DOOM render helper';
\else
\if :{?pipeline}
 SET game.pipeline='owner';
\endif
SELECT game.begin_run(:'sid') AS ready \gset
 INSERT INTO game.terminal_size VALUES(:'sid',:term_w,:term_h);
\endif
-- Each poll releases its MVCC snapshot. A single space signals idle
-- to both clients. Zero rows ends the watch and releases the session.
 SELECT coalesce(game.ansi_frame(:'sid',game.stream_frame(:'sid')),' ') WHERE game.playing(:'sid')
 \watch i=0.001 min_rows=1
\if :{?helper}
\else
 SELECT game.close_terminal(:'sid') AS closed \gset
\endif
