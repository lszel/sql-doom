-- SPDX-License-Identifier: GPL-2.0-only
-- SQL DOOM port, 2026-12-27. See NOTICE.md for changes and original credits.
-- psql stops watching when the query returns no rows. The stream
-- connection is the owner, so even an abrupt shutdown stops the clock.
SELECT CASE WHEN mode='play' AND EXISTS(SELECT FROM game.held WHERE sid=id)
 THEN game.repeat_keys(id) END,game.pulse(id) FROM game.run
WHERE id=:'sid' AND mode<>'quit'
AND EXISTS (SELECT FROM pg_stat_activity WHERE pid=owner_pid)
\watch i=0.02857 min_rows=1
SELECT game.close_terminal(id) FROM game.run WHERE id=:'sid' AND NOT EXISTS
(SELECT FROM pg_stat_activity WHERE pid=owner_pid);
