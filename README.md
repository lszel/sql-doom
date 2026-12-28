# ![SQL DOOM](docs/sql-doom.png)

![PostgreSQL 17 4169E1](https://img.shields.io/badge/PostgreSQL-17-4169E1?logo=postgresql&logoColor=white)
![100% SQL orange](https://img.shields.io/badge/100%25-SQL-orange)
![Output Terminal 8A2BE2](https://img.shields.io/badge/Output-Terminal-8A2BE2)

**Pure SQL. Stock PostgreSQL. From raw WAD bytes to the last character on your terminal.**

[English version](docs/README.en.md) · [Gyorsindítás](#gyorsindítás) · [Hogyan működik?](#hogyan-működik)

## A te adatbázisodon is fut a DOOM?

**Az enyém igen. Sajnos még a megjelenítést is rá bíztam.**

Az adatbázis-fejlesztés egyik örök vitája, hogy mennyi alkalmazáslogikát érdemes az adatbázisba költöztetni.

Gondoltam, empirikus úton megkeresem a felső határt.

A [PostgreSQL-ben megvalósított x86-os assembler](https://github.com/lszel/SQL_Assembler) után kézenfekvőnek tűnt a következő lépés. Portoljuk át a DOOM-ot SQL-re.

Persze a DOOM-ot már szinte mindenen futtatták, még adatbázisokban is.

**Akkor miben más az SQL DOOM? Leginkább abban, ami más DOOM-portokban megtalálható, de itt nincs.**

- ❌ Semmi C vagy C++.
- ❌ Semmi Python.
- ❌ Semmi JavaScript.
- ❌ Semmi böngésző.
- ❌ Semmi HTML vagy CSS.
- ❌ Semmi HTML Canvas.
- ❌ Semmi WebGL.
- ❌ Semmi WebAssembly.
- ❌ Semmi webszerver.
- ❌ Semmi REST API.
- ❌ Semmi alkalmazásszerver.
- ❌ Semmi SDL vagy OpenGL.
- ❌ Semmi GPU-gyorsítás a játék rendereléséhez.
- ❌ Semmi külső grafikus motor.
- ❌ Semmi háttérben futó, lefordított DOOM.
- ❌ Semmi emulátor.
- ❌ Semmi egyedi PostgreSQL-extension.
- ❌ Semmi külső adatkonvertáló program.
- ❌ Semmi kliensoldali játéklogika.
- ❌ Semmi kliensoldali képfeldolgozás.

**Egy teljesen hétköznapi PostgreSQL 17 és SQL.**

Az eredeti bináris WAD-fájl feldolgozásától kezdve a pályageometrián, a BSP-fa bejárásán, a perspektivikus megjelenítésen, a textúrázáson, az ütközésvizsgálaton és a játéklogikán keresztül egészen az utolsó színes terminálkarakter előállításáig mindent az adatbázis végez.

A kliens egy egyszerű shell script. Továbbítja a billentyűleütéseket, és megjeleníti az SQL-lekérdezések eredményét.

A lekérdezések eredménye történetesen egy 3D FPS.

**Azt hiszem, most egy darabig nem fogom tudni komoly arccal azt mondani egy ügyfélnek, hogy valamit SQL-ben nem lehet megoldani.** 😉

<table>
<tr><th width="33%">BLOCK</th><th width="33%">DITHER · Teljes kép</th><th width="34%">DITHER · Nagyított részlet</th></tr>
<tr>
<td><a href="#teljes-végigjátszások"><img width="100%" src="docs/media/block.gif" alt="BLOCK"></a></td>
<td colspan="2"><a href="#teljes-végigjátszások"><img width="100%" src="docs/media/dither-pair.gif" alt="DITHER · Teljes kép + Nagyított részlet"></a></td>
</tr>
</table>

**Mi játszható?** Az E1M1 (Hangar) normál nehézségen végigjátszható mind a 6 ellenféllel, 3 titkos hellyel és 37 bónusszal. Az E1M2 (Nuclear Plant) előzetes. A többi pálya, az eredeti játéklogika egy része, a hang és a zene még hiányzik.

## Teljes végigjátszások

A shareware E1M1 automatikus bejárása két nézetben, a rögzített játékállapotokból számított kamerafordulásokkal. A jobb szélső animáció a DITHER-kép közepét nagyítja ki. A Hangar után az eredmények (1:32), az epizódtérkép (1:44), majd a Nuclear Plant első lépései (1:48) következnek.

<table>
<tr><th>BLOCK</th><th>DITHER</th></tr>
<tr>
<td width="50%">
<video controls preload="none" width="100%" poster="docs/media/block.jpg" src="docs/media/block.mp4">
<a href="docs/media/block.mp4"><img src="docs/media/block.jpg" alt="BLOCK · E1M1 → E1M2"></a>
</video>
</td>
<td width="50%">
<video controls preload="none" width="100%" poster="docs/media/dither.jpg" src="docs/media/dither.mp4">
<a href="docs/media/dither.mp4"><img src="docs/media/dither.jpg" alt="DITHER · E1M1 → E1M2"></a>
</video>
</td>
</tr>
<tr>
<td align="center"><a href="docs/media/block.mp4">▶ BLOCK · 1:54 · MP4</a></td>
<td align="center"><a href="docs/media/dither.mp4">▶ DITHER · 1:54 · MP4</a></td>
</tr>
</table>

## Licenc és játékadatok

Ez egy független rajongói projekt. A forráskódra a [GPL-2.0-only licenc](LICENSE) vonatkozik. A változatlan [shareware játékadatokra](wad/DOOM1-LICENSE.txt) és a felvételekre külön feltételek érvényesek. Továbbadás előtt olvasd el a [forrás- és licencjegyzéket](NOTICE.md).

## Gyorsindítás

A parancsokat a kicsomagolt vagy klónozott projekt gyökeréből futtasd, ahol a `compose.yaml` található. A gépre külön PostgreSQL-t vagy `psql`-t nem kell telepíteni.

1. Indítsd el a Dockert. A `docker compose version` paranccsal ellenőrizd a Compose telepítését. Az indító az `up --wait` támogatását igényli.
2. A demóhoz nem kell külön játékfájl. A mellékelt `wad/DOOM1.WAD` az id Software eredeti [DOOM shareware 1.9](https://packages.debian.org/trixie/doom-wad-shareware) adatfájlja. Indítás előtt olvasd el a [licencét](wad/DOOM1-LICENSE.txt). Ha saját Ultimate DOOM-ot használnál, az első indítás előtt másold a `wad/DOOM.WAD` helyre. Üres adatbázisnál ez kap elsőbbséget. A meglévő adatbázis megőrzi az importált kiadást és a mentéseket.
3. Nyiss UTF-8 és 24 bites ANSI-színek megjelenítésére alkalmas terminált a projekt gyökerében. A teljes alapképhez legalább 77 × 26 karakter kell.
4. Indítsd el a játékot az alábbi parancsok egyikével.

**Windows PowerShell vagy CMD**

```powershell
.\sqldoom.cmd
```

**Windows ULTRA nézet** (239 × 74 karakter, külön ablak)

```powershell
.\sqldoom.cmd ultra
```

Az ULTRA indító szükség esetén automatikusan csökkenti a játékablak betűméretét, hogy elférjen a 240 × 75 karakteres konzol. Ha a konzol ezt nem engedi, a legnagyobb elérhető nézetben indul a játék.

**Linux vagy WSL** (Bash, awk és stty szükséges)

```bash
bash sqldoom.sh
```

Az indító létrehozza az `app/.env` fájlt, elindítja a PostgreSQL-konténert és megvárja az adatbázist. Az első indításkor a WAD importja több időt igényelhet. A következő indítások a meglévő adatokat használják. A Compose a helyi gép 5432-es portját használja.

## Vezérlés

| Billentyű | Művelet |
|---|---|
| W / S | Előre / hátra |
| A / D | Fordulás |
| Z / X | Oldalazás |
| Shift + mozgás | Futás |
| J / L | Finom célzás |
| F vagy szóköz | Tüzelés vagy ütés |
| 1 / 2 / 3 | Ököl, pisztoly, sörétes puska |
| E | Ajtó vagy kapcsoló használata |
| M | Térkép |
| V | BLOCK, ASCII és DITHER nézet váltása |
| K / O | Gyorsmentés / visszatöltés |
| P / Q | Szünet / kilépés |

## Csaláskódok

A tegnap beállított jelszavamra már nem emlékszem. Az `IDDQD`-t harminc év után is be tudom gépelni csukott szemmel.

Mondjuk a tegnapit nem kellett úgy begépelnem, hogy közben lőttek rám. 😉

Játék közben egyszerűen gépeld be a kódot. Enter nem kell. Két betű között legfeljebb öt másodperc telhet el. Az `IDDQD` közepén a **Q** a kód része, önmagában kilépés.

| Kód | Hatás |
|---|---|
| `IDDQD` | Sebezhetetlenség be vagy ki. Bekapcsoláskor 100% életerőt kapsz. |
| `IDFA` | A demó összes fegyvere, 200 golyó, 50 sörétes töltény és 200% kék páncél. |
| `IDKFA` | Az IDFA felszerelése és az összes kulcs. Az E1M2 piros ajtajánál nyomj **E**-t. |
| `IDSPISPOPD` | Átjárás a falakon. Visszakapcsolás előtt állj járható területre. |
| `IDDT` | Nyisd meg a térképet az **M**-mel. Ismételve a titkos helyeket, majd az ellenfeleket is mutatja, végül visszatér az alapnézethez. |
| `IDBEHOLD` | Megmutatja a választékot. Gépelj hozzá még egy betűt az alábbiak közül. |
| `IDCLEV11` / `IDCLEV12` | Új játék az E1M1 vagy E1M2 pályán, alapfelszereléssel. A folyamatban lévő játékot előbb mentsd **K**-val. |

Az **IDBEHOLD** után **V** ad 30 másodperc sebezhetetlenséget, **S** tízszeres ütőerőt, **I** 60 másodperc részleges láthatatlanságot, **R** 60 másodperc sugárvédelmet, **A** megjelöli a titkokat a térképen, **L** pedig 120 másodpercre kivilágítja a pályát. Ugyanazt a teljes kódot újra beírva kikapcsolhatod a hatást. Az idő a játékórával telik.

A [kódokat a PostgreSQL ismeri fel](app/sql/cheats.sql). A demóban a térkép alapból kirajzolja a falakat, ezért az IDDT a plusz jelöléseket váltja.

## Adatok és leállítás

A Q bezárja a játékot. A konténer külön leállítható a projekt gyökeréből.

```sh
docker compose stop
```

Az importált adatok és a közös gyorsmentés a Docker `pgdata` kötetében maradnak. A kötet törlése a mentést is törli. Őrizd meg a hozzá tartozó helyi `app/.env` fájlt.


## Hogyan működik?

Az [eredeti C-forrás](https://github.com/id-Software/DOOM/tree/a77dfb96cb91780ca334d0d4cfd86957558007e0) adta a játékszabályok és az adatstruktúrák mintáját. A portban a C-s tömbök szerepét táblák, a játékhurok egyes lépéseit SQL-függvények vették át. A PostgreSQL egyszerre több kapcsolatot szolgál ki ugyanahhoz az egy játékoshoz.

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

### 1. Hogyan lesz a WAD-ból pálya?

A [betöltő](app/sql/bootstrap.sql) a WAD könyvtárából kiolvassa az egyes adatblokkok nevét, helyét és hosszát. A `wad.lump.data` mezőben a blokk bájtjai vannak. A [BSP-feldolgozó](app/sql/bsp.sql) ezekből olvassa ki a térfelosztó fa csomópontjait (`NODES`), a leveleket (`SSECTORS`) és a falszakaszokat (`SEGS`). Ha a fa kettévág egy falat, a két rész ugyanarra az eredeti falra hivatkozik. Így a textúra a vágásnál is folytatódik.

### 2. Mi történik két billentyűleütés között?

A bemenet külön adatbázis-kapcsolaton érkezik. A [játékóra](app/sql/clock.sql) másodpercenként körülbelül 35-ször hívja a `game.pulse` függvényt. A szörnyek akkor is mozoghatnak, amikor a játékos áll. A `game.run` tárolja a pozíciót, az irányt és a felszerelést, a `game.actor` az egyes ellenfelek állapotát. A [fixpontos számításoknál](app/sql/fixed.sql) 65 536 egység jelenti az 1-et. A játékóra üteme és a megjelenített képkockák száma eltérhet.

### 3. Hogyan lesz a falból karakter?

A [megjelenítő](app/sql/view.sql) a kamera felől vizsgálja a falakat. Oszloponként követi, mi látszik még a közelebbi falak mögött. Egy ajtónyíláson át a távolabbi falból csak a nyílásba eső rész marad látható. A motor a padló, a mennyezet, a szereplők és a fegyver képét is összeállítja.

| Nézet | Egy terminálcella tartalma |
|---|---|
| BLOCK | A `▀` felső és alsó fele két külön színmintát mutat. |
| ASCII | A fényesség és a szomszédos minták közti különbség választ karaktert az élekhez. |
| DITHER | A fényesség és egy 4 × 4-es Bayer-minta választ a `.,:;irsh239X5ASHG#&BM@` sorból. |

A címkép az induló módot használja, az átvezető az aktuálisat. A [terminálkapcsolat](app/sql/terminal.sql) a kész ANSI-képet olvassa. A kliens feladata a billentyűzet kezelése és a kép kiírása.

### Nézz bele a futó játékba

A játék közben nyiss egy második terminált a projekt gyökerében. Az első parancs beléptet a konténerben futó SQL-kliensbe. Utána másold be a lekérdezéseket.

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

Az első lekérdezés a két támogatott pályát mutatja. A második után lőj kettőt a pisztollyal, majd futtasd újra. A harmadik az eredeti pályaadatok méretét mutatja bájtban. A `\q` paranccsal léphetsz ki a kliensből.

A felvétel 500. lépésénél ez volt a játékos állapota. A `heading` a nézés iránya fokban, a `bullets` a pisztolylőszer, a `shells` a sörétes lőszer darabszáma.

| code | mode | hp | armor | heading | bullets | shells |
|---|---|---:|---:|---:|---:|---:|
| E1M1 | play | 98 | 100 | 317 | 48 | 0 |

## Projektfelépítés

| Útvonal | Tartalom |
|---|---|
| [app/sql](app/sql/) | Import, játékóra, pálya, harc, képgenerálás és ANSI-kimenet |
| [app](app/) | PowerShell-kliens, adatbázis-kapcsolatok és Linux-kimenet |
| [docs](docs/) | Angol útmutató és shareware felvételek |
