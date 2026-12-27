# SQL DOOM · Shareware edition

Independent, unofficial single-player terminal port by László Szél. No affiliation with or endorsement by id Software, Bethesda or ZeniMax.

## Source code

- Original DOOM engine © 1993–1996 id Software, Inc. Copyright © ZeniMax Media Inc. [Upstream source and copyright notice](https://github.com/id-Software/DOOM/blob/a77dfb96cb91780ca334d0d4cfd86957558007e0/README.TXT).
- SQL DOOM port © 2026 László Szél. As of 2026-12-27 the engine logic, WAD reader, fixed-point geometry, BSP traversal, gameplay and rendering have been adapted to PostgreSQL. The terminal clients use PowerShell and Bash. The original source includes the lookup table used by [random.sql](app/sql/random.sql) in [m_random.c](https://github.com/id-Software/DOOM/blob/a77dfb96cb91780ca334d0d4cfd86957558007e0/linuxdoom-1.10/m_random.c).
- The code in `app/`, both launchers and the Compose configuration are free software. You can redistribute and modify them under the GNU General Public License, version 2 only (SPDX `GPL-2.0-only`). See [LICENSE](LICENSE). The code is provided without warranty, including without implied warranties of merchantability or fitness for a particular purpose. This distribution includes the corresponding source.

## Game data — separate terms

[DOOM1.WAD](wad/DOOM1.WAD) © 1994 id Software. This is the unchanged first-episode shareware IWAD. Read the [id Software agreement and redistribution clarification](wad/DOOM1-LICENSE.txt) before use. The GPL does not cover this file. Keep the notice with the file. Do not charge for it, modify it or assume these terms apply to commercial DOOM data. No registered IWAD or database dump is included.

Source: [Debian doom-wad-shareware 1.9.fixed-5](https://packages.debian.org/trixie/doom-wad-shareware), file `usr/share/games/doom/doom1.wad`. SHA-256 of the extracted IWAD:

```text
1d7d43be501e67d927e415e0b8f3e29c3bf33075e859721816f652a526cac771
```

## README banner

The AI-generated [banner](docs/sql-doom.png) is an unofficial fan illustration. It uses DOOM branding and is outside the source code licence. No rights to the original logo or trademarks are granted.

## Gameplay demonstrations

The silent recordings and animated previews show this port running the shareware episode. They are separate from the code licence. Underlying game art and trademarks belong to their respective owners. See [Bethesda’s fan video policy](https://bethesda.net/en-US/news/bethesda-video-policy). The policy describes fan videos and does not grant a general licence for repackaging game assets. The animated detail panel magnifies the adjacent frame. No recorded sound, music or separate sprite or texture pack is included.
