# Nuclear Land

<img src="nuclear-land-preview.png" alt="Nuclear Land walking screen" width="600" />

A prototype post-apocalyptic party RPG for the **Commodore 64**, written from scratch in 6502
assembly, assembled with [ACME](https://sourceforge.net/projects/acme-crossass/) and tested in the
[VICE](https://vice-emu.sourceforge.io/) `x64sc` emulator (PAL). **Work in progress.**

## The game (planned)

Some decades after a nuclear war, the town of **Cinderhill** survives on a small pre-war reactor
that powers its lights, water pump and greenhouse. Lately the reactor has been sputtering, and
**Abel Voss**, the engineer who kept it alive, has vanished. The town has split in two: the
**Keepers** guard the reactor as sacred, while the **Dimmers** want it shut down before it kills
everyone. Rumour says outsiders sabotaged it — and your squad has just walked in.

You explore the ruined town as a four-person squad and talk to the people who live there by
typing keywords. The town is a place to find things out: most questions get an answer, but some
people hold something back until you have found the right thing somewhere else. The squad:

| Member | Skill |
|--------|-------|
| **Vesna** | Talker |
| **"Dials" Okonkwo** | Tinker |
| **Sister Maren** | Medic |
| **Rook** | Scout |

Combat, an overworld and saving are out of scope for the prototype — the point is the town and
its people.

A skill can be used again at its spot: a word joins the Known list only once, and an open gate or
hatch just stands open.

Step onto the open hatch and the squad climbs down into the **basement** under the dome, a sealed
cellar where the camera holds still and the squad walks around inside one screen. Voss is down
there: **T** next to him opens his conversation. The stairs in the corner lead back up to the yard,
beside the hatch.

**The ending.** Once Voss has named Corwin, leaving the conversation ends the game. With two or more
of the four proofs on the Known list (CARTS, BARRELS, TRACKS, TAPPED) the town hears the truth;
with fewer, Voss is back but the theft is never proved. The ending screen says how many proofs the
squad found, then THE END. Press RETURN there to start a new game. How to get there is
in the [Spoiler](#spoiler) section at the bottom.

## Running it

The quick way: `./run_me.sh` builds the game and its disk and starts it in VICE. It uses `$X64SC`
if set, else `x64sc` on your PATH, else `/Applications/vice-arm64-gtk3-3.10/bin/x64sc`.

By hand, from `nuclear-land/`:

```sh
mkdir -p build
acme -f cbm -o build/nland.prg main.asm
python3 tools/make_disk.py            # build/nland.d64: the game plus one file per person
x64sc -pal -autostart "$PWD/build/nland.d64"
```

A person's portrait and everything they say come from the disk the game was started from, so run
the D64, not the PRG on its own (without the disk nobody can be talked to). Pass an **absolute** path — on
macOS the `x64sc` wrapper starts VICE from inside the app bundle, so a relative path isn't found. The game is PAL-only; keep `-pal` if your VICE is
set to NTSC.

### Controls

| Key | Action |
|-----|--------|
| Cursor keys | Move up / down / left / right |
| `I` / `K` / `J` / `L` | Move up / down / left / right |
| `1` `2` `3` `4` | Choose the leader: Vesna, Dials, Maren, Rook |
| `T` | Talk to the person next to you |
| `U` | Use the leader's skill at a skill spot (Maren: also treat the squad) |
| Letters, `DEL`, `RETURN` | While talking: type a keyword (up to 12 letters) and ask; `RETURN` on an empty line leaves |
| `RETURN` | On the ending screen: start a new game |

Both sets of movement keys always work. There is no joystick support.

## Building the assets

The tile graphics and map data in `gen/` are generated and committed. To rebuild them after
editing the tile art in `tools/make_tiles.py` or a map in `maps/`:

```sh
python3 tools/make_map.py cinderhill  # also regenerates gen/tiles.bin, tilecolors.bin, tiles.inc
python3 tools/make_map.py testmap     # the engine tests' map
```

A map is 48 rows of 64 legend characters followed by meta lines (`start`, `place`, `person`,
`wander`). Ground and roads are passable: `.` ground, `=` road, `-` and `|` lane markings, `%`
cracked road, `^` hot spot, `,` and `'` cart tracks (across and down). Everything else blocks: `#`
brick wall, `C` concrete, `W` broken window, `D` door, `R`/`E` tin roof and its edge, `F`/`V`
chain-link fence, `+` fence post, `G` gate (Vesna opens it: each cell becomes the tile below it),
`!` hazard sign, `o` barrel, `g` greenhouse glass, `*` plants, `[` `]` wrecked car, `P` pump, `S`
market stall, `T` tent, `K` cart, `:` rubble, `Q` pipe, `Y` coolant valve, `H` service hatch, and
`@` for the 6×4 reactor dome. Cinderhill has 18 more rows below the town for the basement, with `f`
cellar floor and `U` stairs up (passable), `X` darkness, `L` lamp, and `a`/`b` for Voss's head and
body; its `down`, `up` and `bcam` meta lines give the two arrival cells and the pinned camera. The tool also writes each map's place table, gate
table and people table, and `tests/test_map_data.py` checks the map's
rules: no hot spot ever cuts off part of the town, everyone can be reached, and the valve and
hatch can only be reached through the open gate.

**Portraits.** Each portrait is a 128×152 PNG in the C64 palette with at most two colours in every
8×8 block, saved as `assets/<name>_c64_128x152.png`. Convert it with:

```sh
python3 tools/make_portrait.py hesper Ilse-Brandt Tamsin-Reyes Jory-Platt Odalys-Finch Pip Silas-Corwin Abel-Voss
```

The converter maps every pixel to the nearest C64 colour. In any block that has more than two, it
keeps the two most common, and it reports how many blocks it had to change.

A cell can't hold skin, black and white at once, so each portrait's eye whites and irises are a
second layer, `assets/<name>_eyes_128x152.png`. The same command turns it into `gen/eyes_<name>.bin`:
up to four white and coloured hardware sprites that the talking screen draws over the bitmap. The
talking screen saves the walking screen's sprite registers and puts them back on leaving.

Both PNGs are made from the painted sources in `assets/original/` by
`assets/original/convert_c64.py`, which has one settings block per character. It writes 4x
previews of the finished faces, eyes included, to `assets/original/c64_preview/`.

**Dialogue.** Each person's conversation is a plain text file in `dialogue/`, for example
`dialogue/hesper.txt`. It sets their name and role, and lists topics, each with a keyword, the answer
and, for a secret, the find it `needs` and what the person says until then.
The format is described at the top of `tools/make_dialogue.py`. Rebuild with:

```sh
python3 tools/make_dialogue.py
```

`tests/talksim.py` holds the same conversation rules in Python, and the talking-screen tests compare
the game against it.

## Tests

The tests run the real PRG headless in VICE, then compare screenshots pixel by pixel and read
game state through VICE's binary monitor. They need Python 3 with Pillow, ACME, and VICE's `x64sc`
and `c1541`. Each tool is found as `$X64SC` / `$C1541` if set, else in the headless build described
below, else on your PATH, else in `/Applications/vice-arm64-gtk3-3.10/bin/`. VICE 3.10 is the reference; 3.7 runs them too (the drive
options differ and `tests/vice.py` picks the right ones).

```sh
python3 tests/run_all.py                    # everything, several tests at a time (-j N)
python3 tests/run_all.py test_status        # just this one
```

`run_all.py` refuses a VICE that would open a window for every test; `--windows` allows it.

On Ubuntu or Debian, `tools/setup_linux.sh` gets a machine ready, display or not (a CI box or a
cloud container too): it installs ACME and builds VICE 3.10 from source with the headless UI, ROMs
included, into `/opt/vice-3.10`, then links `x64sc` and `c1541` into `/usr/local/bin`. It takes
5–10 minutes the first time and does nothing the second.

```sh
tools/setup_linux.sh
python3 tests/run_all.py
```

### Headless VICE on macOS

The VICE app for macOS opens a window for every test, which gets in the way while you work. A headless
build runs the same tests with no windows. It installs into its own folder in your home directory and
leaves the VICE app alone. You need Apple's command line tools (`xcode-select --install`) and
[Homebrew](https://brew.sh). The build takes a few minutes.

```sh
brew install acme libpng pkgconf xa dos2unix

mkdir -p ~/vice-build && cd ~/vice-build
curl -fL -o vice-3.10.tar.gz \
  "https://downloads.sourceforge.net/project/vice-emu/releases/vice-3.10.tar.gz?use_mirror=gigenet"
echo "8e5bac18cbcb9f192380ad3ef881f8790f5b75c41d7b3da65d831985d864d6d1  vice-3.10.tar.gz" | shasum -a 256 -c -
tar xzf vice-3.10.tar.gz && cd vice-3.10

# VICE 3.10 leaves out a header that its macOS launcher needs
perl -pi -e 'print "#include <mach-o/dyld.h>\n" if $. == 1' src/arch/shared/macOS-launcher.c

CC=/usr/bin/clang CXX=/usr/bin/clang++ ./configure --enable-headlessui --disable-openmp \
  --without-pulse --without-alsa --without-libcurl --disable-pdf-docs --disable-html-docs \
  --prefix="$HOME/.local/opt/vice-3.10-headless"
make -j8 && make install
```

`shasum` should print `vice-3.10.tar.gz: OK`; stop if it doesn't. Afterwards `~/vice-build` can be
deleted. The tests find the headless build there by themselves.

Don't put it on your PATH or in `$X64SC`: `run_me.sh` uses those to start the game, and with the
headless build there would be nothing to see.

The palette the screenshots are matched against is measured once per VICE build and cached in
`build/`, since builds render colours differently (headless 3.10 is brighter than GTK 3.7).

Each test forces a default PAL machine and never writes to your VICE settings. Special builds
(`-DAUTOWALK=n`, `-DFIXED_FY=n`, `-DSTRESS=1`, …) script the walking, pin the scroll position or
add load so every frame of a glide can be checked.

## How it works

| File | Role |
|------|------|
| `main.asm` | Start-up, memory setup, main loop |
| `irq.asm` | Raster interrupt chain: status line, map band, HUD |
| `walk.asm` | Step glide, camera, collision, edge clamp, down the hatch and back up |
| `view.asm` | Draws the map into the back screen buffer |
| `input.asm` | Keyboard matrix scan: movement and action keys |
| `people.asm` | Townspeople sprites: placement, visibility, blocking, Pip's wander |
| `status.asm` | Status line: place name and Geiger meter |
| `squad.asm` | Health, leader, actions, the skill spots (gate, valve, hatch, Jory, tracks), radiation, healing, messages, the ending |
| `hud.asm` | Squad strip: names, health bars, message line |
| `charset.asm` | Builds the character set (ROM font + tiles) |
| `talk.asm` | Talking screen: entering, the portrait, the raster split, leaving |
| `disk.asm` | Loading files from disk, the loading screen, the REU cache |
| `talktext.asm` | Bitmap text: the font, header, scrolling conversation, typing |
| `talkrules.asm` | Keyword matching, answers that need a find, flags, the Known list |
| `hw.inc` | Hardware registers and memory map |

- **Memory:** VIC bank 3 — two screen buffers at `$C000` / `$C400`, the character set at
  `$C800`, the squad sprite at `$E000`. BASIC ROM is banked out, so RAM runs up to `$BFFF`;
  the colour buffer is at `$0400`. Radiation is computed from the hot spots near the squad.
  `$A200`–`$BFFF` holds the file of the person being talked to: portrait, eye sprites and
  everything they say.
- **Character set:** codes 0–63 are the C64 ROM font, copied in at start-up. Tiles start at
  `$40`, and every tile code from `$80` up is impassable, so collision is a single compare.
- **Split screen:** a three-stage raster interrupt chain runs the status line and HUD at
  40 columns with no scroll, and the map band in between at 38 columns with the frame's fine
  scroll.
- **Talking screen:** it runs its own two-interrupt raster chain. Rows 0–18 are a hi-res bitmap
  at `$E000`, with cell colours at `$C000`. Rows 19–23 are text, switched over at the end of
  raster line 202. The bitmap sits under the KERNAL ROM, where the CPU can write but can't read
  back, so the conversation is kept in RAM and redrawn when it scrolls. Leaving rebuilds the
  walking screen from the game state.
- **Vertical scrolling:** uses FLD — badlines are only ever *delayed*, never brought forward, so
  rows never get fetched twice and the HUD never slips. The map shows through a fixed window
  (raster lines 74–210), so its top and bottom edges don't bounce as it scrolls.
- **Coarse scrolling:** each step redraws the back buffer in thirds across the first frames of
  the glide, then flips buffers mid-glide. The colour RAM copy is unrolled to fit in the
  flip frame. These long jobs run after the sprites are placed, so sprite positions are always
  written well before the map is drawn.
- **Townspeople:** each person's sprite position comes from the same camera and fine-scroll values
  as the map, so they move with it pixel for pixel. A sprite is only shown while all of its raster
  lines stay clear of the screen splits, so near the top and bottom of the map people pop in and
  out instead of sliding past the edge.

## Spoiler

> **Warning: this section gives away the whole mystery and the solution.** Stop reading here if you
> want to work it out yourself.

Corwin, the mayor, has been stealing the reactor's coolant. His men tapped the coolant line at the
valve behind the dome, filled tanker carts at night through the compound's back fence, stored the
water in the storehouse and sold it to the caravan by the barrel. Voss caught them and hid in the
sealed basement under the dome, keeping the reactor alive by hand.

To finish the game, find Voss and hear him name Corwin. For the good ending, also find **at least
two** of the four proofs: CARTS, BARRELS, TRACKS and TAPPED. **U** is the leader's skill, **T** talks,
and **1–4** choose the leader (Vesna, Dials, Maren, Rook). In a conversation you type a word and
press RETURN; you can type any word, even one that isn't on the Known list.

1. **Pip** (Market Row, wandering): ask NAME, then GHOST. Pip tells you about the HATCH behind the
   dome, which Dials needs to know about before forcing it. With Vesna leading, GHOST works at once.
2. **Brandt** (the reactor gate): with **Vesna** leading, press U next to Brandt. The Warden opens the
   gate. Talking alone never does.
3. **The valve** (inside the yard, behind the dome, at the left end of the pipe): with **Dials**
   leading, press U next to it: **TAPPED**.
4. **The cart tracks** (outside the compound, along the back fence and down its east side): with
   **Rook** leading, stand on them and press U: **TRACKS**.
5. **Jory** (the west-edge shack, West Shacks): with **Maren** leading, press U next to Jory to treat
   the fever, then talk and ask JOB: **CARTS**.
6. **Odalys** (the caravan camp): with **Vesna** leading, ask WATER: **BARRELS**. With anyone else
   leading, ask one other topic first (NAME, say).
7. **The hatch** (behind the dome, at the right end of the pipe): with **Dials** leading, press U next
   to it to force it open, then step onto it to climb down into the basement.
8. **Voss** (the basement): press T next to Voss and ask CORWIN (MAYOR works too). Then press RETURN
   on an empty line to leave the conversation, and the ending plays.

Hesper, Tamsin and Corwin aren't needed, but they fill in the story. Hesper, with Maren leading,
answers NAME and then TANKS: the town's water tanks are draining too fast. Tamsin, once Open, has seen
lights in the reactor at night. Corwin is friendly and lies about everything; his answers
can be caught against what the others say.



The quickest good ending uses the two skill proofs: steps 1–4, then 7 and 8.
