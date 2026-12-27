# SQL DOOM · Source edition

Independent, unofficial single-player terminal port by László Szél. No affiliation with or endorsement by id Software, Bethesda or ZeniMax.

## Source code

- Original DOOM engine © 1993–1996 id Software, Inc. Copyright © ZeniMax Media Inc. [Upstream source and copyright notice](https://github.com/id-Software/DOOM/blob/a77dfb96cb91780ca334d0d4cfd86957558007e0/README.TXT).
- SQL DOOM port © 2026 László Szél. As of 2026-12-27 the engine logic, WAD reader, fixed-point geometry, BSP traversal, gameplay and rendering have been adapted to PostgreSQL. The terminal clients use PowerShell and Bash. The original source includes the lookup table used by [random.sql](app/sql/random.sql) in [m_random.c](https://github.com/id-Software/DOOM/blob/a77dfb96cb91780ca334d0d4cfd86957558007e0/linuxdoom-1.10/m_random.c).
- The code in `app/`, both launchers and the Compose configuration are free software. You can redistribute and modify them under the GNU General Public License, version 2 only (SPDX `GPL-2.0-only`). See [LICENSE](LICENSE). The code is provided without warranty, including without implied warranties of merchantability or fitness for a particular purpose. This distribution includes the corresponding source.
