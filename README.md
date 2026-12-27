# SQL DOOM · Source edition

[GPL-2.0-only](LICENSE) · [Credits and changes](NOTICE.md)

## Magyar

Ez a forráscsomag nem tartalmaz játékadatokat, logót, képeket vagy felvételeket. A játékhoz helyezd el a jogszerűen beszerzett DOOM shareware 1.9 adatfájlt a `wad/DOOM1.WAD` helyen, vagy a saját Ultimate DOOM fájlodat a `wad/DOOM.WAD` helyen. A két fájl közül az utóbbi kap elsőbbséget az első importnál. Az adatfájlokra a saját licencük vonatkozik.

Indítsd el a Dockert a Compose bővítménnyel. A projekt gyökeréből futtasd Windows alatt a `.\sqldoom.cmd`, Linux alatt a `bash sqldoom.sh` parancsot. A helyi 5432-es port legyen szabad. A mozgáshoz használd a W/S, a forduláshoz az A/D billentyűket. F lövés, E használat, V nézetváltás, Q kilépés. Leállítás a `docker compose stop` paranccsal.

## English

This source distribution contains no game data, logo, images or footage. Supply a lawfully obtained DOOM shareware 1.9 IWAD at `wad/DOOM1.WAD` or your own Ultimate DOOM IWAD at `wad/DOOM.WAD`. The latter takes precedence on first import. Game data remains subject to its own terms.

Start Docker with Compose and make sure local port 5432 is free. From this directory run `.\sqldoom.cmd` on Windows or `bash sqldoom.sh` on Linux. Use W/S to move and A/D to turn. F fires, E uses a switch or door, V cycles views, Q quits. Run `docker compose stop` to stop the service.
