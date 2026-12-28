# ![SQL DOOM](sql-doom.png)

![PostgreSQL 17 4169E1](https://img.shields.io/badge/PostgreSQL-17-4169E1?logo=postgresql&logoColor=white)
![100% SQL orange](https://img.shields.io/badge/100%25-SQL-orange)
![Output Terminal 8A2BE2](https://img.shields.io/badge/Output-Terminal-8A2BE2)

**Pure SQL. Stock PostgreSQL. From raw WAD bytes to the last character on your terminal.**

[Magyar változat](../README.md) · [Quick start](#quick-start) · [How it works](#how-it-works)

## Can your database run DOOM?

**Mine can. Unfortunately, I put it in charge of rendering, too.**

One of the oldest debates in database development is how much application logic belongs in the database.

I figured I’d find the upper limit experimentally.

After building an [x86 assembler in PostgreSQL](https://github.com/lszel/SQL_Assembler), the next step seemed obvious. Let’s port DOOM to SQL.

Of course, people have already run DOOM on just about everything, including databases.

**So what sets SQL DOOM apart? Mostly what other DOOM ports use and this one leaves out.**

- ❌ No C or C++.
- ❌ No Python.
- ❌ No JavaScript.
- ❌ No browser.
- ❌ No HTML or CSS.
- ❌ No HTML Canvas.
- ❌ No WebGL.
- ❌ No WebAssembly.
- ❌ No web server.
- ❌ No REST API.
- ❌ No application server.
- ❌ No SDL or OpenGL.
- ❌ No GPU acceleration for game rendering.
- ❌ No external graphics engine.
- ❌ No compiled DOOM running in the background.
- ❌ No emulator.
- ❌ No custom PostgreSQL extensions.
- ❌ No external data conversion tools.
- ❌ No client-side game logic.
- ❌ No client-side image processing.

**Just stock PostgreSQL 17 and SQL.**

The database reads the original binary WAD file, builds the level geometry and traverses the BSP tree. It handles perspective projection, texture mapping, collision detection and game logic, right down to drawing the last coloured character in your terminal.

The client is a simple shell script. It forwards keystrokes and displays the results of SQL queries.

Those results happen to be a 3D first-person shooter.

**I think it’ll be a while before I can tell a client with a straight face that something can’t be done in SQL.** 😉

<table>
<tr><th width="33%">BLOCK</th><th width="33%">DITHER · Full frame</th><th width="34%">DITHER · Enlarged detail</th></tr>
<tr>
<td><a href="#full-playthroughs"><img width="100%" src="media/block.gif" alt="BLOCK"></a></td>
<td colspan="2"><a href="#full-playthroughs"><img width="100%" src="media/dither-pair.gif" alt="DITHER · Full frame + Enlarged detail"></a></td>
</tr>
</table>

**What can I play?** You can finish E1M1 (Hangar) on normal difficulty with all 6 enemies, 3 secrets and 37 bonuses accounted for. E1M2 (Nuclear Plant) is a preview. The remaining levels, some of the original game mechanics, sound and music are still missing.

## Full playthroughs

Both modes replay the same automated shareware run with camera turns calculated from recorded game states. The rightmost animation magnifies the centre of the DITHER frame. Follow the run from Hangar through the results screen (1:32) and episode map (1:44) to the first steps in Nuclear Plant (1:48).

<table>
<tr><th>BLOCK</th><th>DITHER</th></tr>
<tr>
<td width="50%">
<video controls preload="none" width="100%" poster="media/block.jpg" src="media/block.mp4">
<a href="media/block.mp4"><img src="media/block.jpg" alt="BLOCK · E1M1 → E1M2"></a>
</video>
</td>
<td width="50%">
<video controls preload="none" width="100%" poster="media/dither.jpg" src="media/dither.mp4">
<a href="media/dither.mp4"><img src="media/dither.jpg" alt="DITHER · E1M1 → E1M2"></a>
</video>
</td>
</tr>
<tr>
<td align="center"><a href="media/block.mp4">▶ BLOCK · 1:54 · MP4</a></td>
<td align="center"><a href="media/dither.mp4">▶ DITHER · 1:54 · MP4</a></td>
</tr>
</table>

## Licence and game data

This is an unofficial fan project. The [GPL-2.0-only licence](../LICENSE) covers the source code. The unmodified [shareware game data](../wad/DOOM1-LICENSE.txt) and gameplay recordings have separate terms. See [credits and redistribution notes](../NOTICE.md) before sharing.

## Quick start

Run the commands from the project root, next to `compose.yaml`. The container includes PostgreSQL and the `psql` client.

1. Start Docker and check that `docker compose version` works. Compose needs to support `up --wait`. Make sure local TCP port 5432 is free.
2. No separate game download is required. The demo includes id Software’s original [DOOM shareware 1.9](https://packages.debian.org/trixie/doom-wad-shareware) data file, `wad/DOOM1.WAD`. Read the [licence](../wad/DOOM1-LICENSE.txt) before launching. To use your own Ultimate DOOM instead, place it at `wad/DOOM.WAD` before first launch. It takes priority in an empty database. Existing databases retain their imported edition and saves.
3. Open a UTF-8 terminal with 24-bit ANSI colour support. Allow at least 77 columns and 26 rows for the full compact view.
4. Choose one of the launchers below.

**Windows PowerShell or Command Prompt**

```powershell
.\sqldoom.cmd
```

**Windows ULTRA in a separate console**

```powershell
.\sqldoom.cmd ultra
```

The launcher tries to fit a 240 × 75 console around the 239 × 74 image by reducing the console font size. If that fails, it selects the largest view that fits.

**Linux or WSL** requires Bash, awk and stty.

```bash
bash sqldoom.sh
```

The launcher creates `app/.env` if needed, starts the PostgreSQL service, waits for it to become healthy and runs the SQL bootstrap. The first launch takes longer while the server imports the WAD and builds the level data. Subsequent launches reuse those tables.

### Controls

| Key | Action |
|---|---|
| W / S | Move forward / backward |
| A / D | Turn left / right |
| Z / X | Strafe left / right |
| Shift + movement | Run |
| J / L | Fine aim |
| F or Space | Fire or punch |
| 1 / 2 / 3 | Fist, pistol, shotgun |
| E | Use a door or switch |
| M | Toggle map |
| V | Cycle BLOCK, ASCII and DITHER |
| K / O | Quick save / load |
| P / Q | Pause / quit |

### Cheat codes

I’ve already forgotten the password I set yesterday. Thirty years later, I can still type `IDDQD` with my eyes closed.

To be fair, nobody was shooting at me when I set yesterday’s password. 😉

Type the code while playing. No Enter required. Allow at most five seconds between letters. The **Q** in `IDDQD` is part of the code. Pressing **Q** on its own still quits.

| Code | Effect |
|---|---|
| `IDDQD` | Toggle god mode. Enabling it sets health to 100%. |
| `IDFA` | All weapons in the demo, 200 bullets, 50 shells and 200% blue armour. |
| `IDKFA` | Everything from IDFA plus all keys. Press **E** at the red door in E1M2. |
| `IDSPISPOPD` | Walk through walls. Return to solid ground before turning it off. |
| `IDDT` | Open the map with **M**. Cycle through secrets, secrets plus enemies, then the normal map. |
| `IDBEHOLD` | Display the power-up menu. Add one letter from the list below. |
| `IDCLEV11` / `IDCLEV12` | Start E1M1 or E1M2 with default equipment. Save with **K** first to keep your current run. |

After **IDBEHOLD**, type **V** for 30 seconds of invulnerability, **S** for tenfold punch damage, **I** for 60 seconds of partial invisibility, **R** for 60 seconds of radiation protection, **A** to mark secrets on the map or **L** for 120 seconds of full lighting. Repeat the full code to switch the effect off. Timers use the game clock.

[PostgreSQL recognises the codes](../app/sql/cheats.sql). The demo already draws all walls on the map, so IDDT cycles extra markers.

### Stopping and saving

**Q** closes the game. Stop the container separately when you are done.

```sh
docker compose stop
```

Keep `app/.env` and the Docker volume `pgdata`. Deleting the volume removes imported data and quick saves. Saves are keyed by level code. An older separate `doom_e1m2` database is left untouched and its save is not migrated automatically.

## How it works

The [original C source](https://github.com/id-Software/DOOM/tree/a77dfb96cb91780ca334d0d4cfd86957558007e0) supplied the rules and data structures. Tables take the place of C arrays, and SQL functions implement individual steps of the game loop. Several database connections serve one player.

```mermaid
flowchart LR
  WAD["DOOM1.WAD / DOOM.WAD"] --> W["wad.lump"] --> L["world.* / level_id"]
  subgraph PostgreSQL 17
    W
    L --> R["game.room_view"]
    L --> S["game.run + game.actor"]
    K["game.command"] --> S
    T["game.pulse ~35 Hz"] --> S
    S --> R --> F["game.screen"]
    S --> I["game.wi_screen"] --> F
  end
  C["PowerShell / Bash"] --> K
  F --> A["ANSI"] --> C
```

### 1. From a WAD file to a playable level

The [bootstrap](../app/sql/bootstrap.sql) reads the WAD directory to find the name, offset and size of each data block, known as a lump. The bytes go into `wad.lump.data`. The [BSP code](../app/sql/bsp.sql) decodes binary space partition nodes (`NODES`), leaf subsectors (`SSECTORS`) and wall segments (`SEGS`). When a partition splits a wall, both segments still reference the original linedef so the texture continues across the cut.

The 9 shareware maps or all 36 Ultimate DOOM maps have entries in `world.levels`. Their IDs follow `(episode - 1) * 9 + map`. Both playable levels share the `doom` database. The first launch builds LIST partitions by `level_id` for their level-specific data. Textures and sprites are shared. One row in `game.campaign` selects the active map for all connections.

### 2. Between keystrokes

Input travels over a separate connection. The [game clock](../app/sql/clock.sql) calls `game.pulse` roughly 35 times per second, so enemies keep moving while you stand still. The player’s position, heading and inventory live in `game.run`. Individual enemies have rows in `game.actor`. In [Q16.16 fixed-point calculations](../app/sql/fixed.sql), 65,536 represents one unit. The simulation rate and the number of frames your terminal displays can differ.

### 3. From a wall to a character

The [renderer](../app/sql/view.sql) tracks which parts of each screen column are still visible behind nearer walls. Through an open door, only the part of the far wall inside the opening remains visible. The server also draws floors, ceilings, sprites and the weapon.

| Mode | How a terminal cell is drawn |
|---|---|
| BLOCK | The two halves of `▀` show two independent colour samples. |
| ASCII | Brightness and differences between neighbouring samples guide edge and character selection. |
| DITHER | Brightness and a 4 × 4 Bayer pattern pick a character from `.,:;irsh239X5ASHG#&BM@`. |

The title uses the startup mode. The intermission follows the current mode. The [terminal connection](../app/sql/terminal.sql) reads complete ANSI frames. The shell handles keyboard input and writes the frames to the terminal.

### Inspect a live game

While playing, open a second terminal at the project root. Run the first command to open the SQL client inside the container. Paste the queries at the SQL prompt.

```sh
docker compose exec postgres psql -X -U doom -d doom
```

```sql
SELECT level_id, code, title, compiled
FROM world.supported ORDER BY level_id;

SELECT s.code, r.mode, r.hp, r.armor, r.heading, r.bullets, r.shells
FROM game.stage AS s CROSS JOIN game.run AS r;

SELECT name, octet_length(data) AS bytes
FROM wad.lump
WHERE level = 'E1M1' AND name IN ('NODES', 'SSECTORS', 'SEGS')
ORDER BY name;
```

The first query lists the two supported maps. Run the second, fire the pistol twice and run it again to see the ammunition count change. The third reports the sizes of the original BSP lumps in bytes. Use `\q` to leave the SQL client.

Here is the player state at step 500 of the recorded run. The heading is in degrees. The last two columns count pistol rounds and shotgun shells.

| code | mode | hp | armor | heading | bullets | shells |
|---|---|---:|---:|---:|---:|---:|
| E1M1 | play | 98 | 100 | 317 | 48 | 0 |
