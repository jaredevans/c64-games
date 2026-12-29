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

The road west out of town leads to **Fort Union**, an old missile base with three silos. The people there have been waiting
for the Union to come back for longer than anybody remembers. They welcome guests, and keep an eye on them. The two places have
nothing to do with each other: each is a story of its own, with an ending of its own, in whichever order you like.

You explore the ruined town as a four-person squad and talk to the people who live there by
typing keywords. The town is a place to find things out: most questions get an answer, but some
people hold something back until you have found the right thing somewhere else. The squad:

| Member | Skill |
|--------|-------|
| **Vesna** | Talker |
| **"Dials" Okonkwo** | Tinker |
| **Sister Maren** | Medic |
| **Rook** | Scout |

There is no combat — the point is the places and their people. More
locations can be added as data files, with exits between them ([`places/README.md`](places/README.md)).

**Looking around.** `U` has the leader look at whatever is beside or under the squad. Skill spots and new
finds come first. A find is a word for the Known list: it lights up in yellow in the message, and somebody
in town may talk about something else once you know it. Some finds only one of the four can make; the others say
whose it is. After that, each press of `U` gives the next thing there is to say about the place, and every
member sees it differently.

**The squad in conversations.** Sometimes the bottom line says that one of the four wants to speak, for
example `rook wants to speak (4)`. Press the number and they do: a remark, or Vesna's hint when somebody
is hiding something. `1`–`4` also change the leader there, as in town.

**Going inside.** A dark, open doorway can be walked into; a brown door is only a door. Other ways in have to be
found and opened first. Each room is one screen, where the camera holds still, and the status line says where
you are. Let go of the direction key once you are through: the squad waits for that, so it doesn't walk
straight back. What you opened stays open. In some places there is something to hear.

**Saving.** `S` saves the game to its disk while you walk around, not in a conversation. There is one save per disk; the
next one replaces it. When the game starts and finds a save, RETURN goes on from there and F1 starts a new game, which leaves the
save alone until you press `S`. A save knows words, people and topics by number, so if a place you have been to gets new ones, the
game says that the save is from an old version. Other wording or a new place doesn't matter.

**Things move on.** People change what they say once you have found something, and once something has happened in
town. Walking into a part of town, the squad may overhear a line. At one point the whole town gathers, and
somebody is confronted in front of everybody.

**The confrontation.** It works like any conversation: type a word. The one confronted denies one thing after another, and a
denial only falls to something the squad has found out. The line under the name says what the crowd makes of it. Others
speak up if you found out what they know. You can leave at any time, look for more, and go on later.

**The ending.** Each place has one. It tells what the squad brought to light. RETURN goes back there, where a few things have changed;
F1 starts a new game. How to get there is in the [spoilers](#spoiler-cinderhill) at the bottom.

## Running it

```sh
./run_me.sh                          # play: goes on with your saved game disk
./start_new_game_and_run_me.sh       # play from the beginning, on a new disk
```

Both build the game and start it in VICE. They use `$X64SC` if set, else `x64sc` on your PATH, else
`/Applications/vice-arm64-gtk3-3.10/bin/x64sc`, and turn VICE's true drive emulation off, so loading takes next to no time.

**Your disks** are in `saves/` (not in git). `saves/nland.d64` is the one `run_me.sh` starts. If the game has changed since,
the disk is updated and your save stays on it. A new game puts a new disk there; the last one, if there is a save on it, is
kept under a name with the date and time, and `./run_me.sh saves/nland-2026-12-28-1543.d64`, say, plays it again (it only takes disks with this game on them). The disks in `build/` are
written anew by every build, so don't save there.

By hand, from `nuclear-land/`:

```sh
python3 tools/build_game.py           # build/nland.d64 (the build needs Python 3 and ACME)
x64sc -pal +drive8truedrive -trapdevice8 -autostart "$PWD/build/nland.d64"
```

(Before VICE 3.8 the last switch is called `-virtualdev8`.)

The town, and each person's portrait and everything they say, load from the disk the game was started
from, so run the D64, not the PRG on its own. On a real C64 with a stock 1541 the town takes about
30 seconds and each conversation 15 to 19; a fastload cartridge helps, and with an REU each person
loads only once. Saving takes 9 to 14 seconds there.

Pass an **absolute** path — on macOS the `x64sc` wrapper starts VICE from inside the app bundle, so a
relative path isn't found. The game is PAL-only; keep `-pal` if your VICE is set to NTSC.

### Controls

| Key | Action |
|-----|--------|
| Cursor keys | Move up / down / left / right |
| `I` / `K` / `J` / `L` | Move up / down / left / right |
| `1` `2` `3` `4` | Choose the leader: Vesna, Dials, Maren, Rook. While talking, also let them speak |
| `T` | Talk to the person next to you |
| `U` | Look around: use the leader's skill, find something, or remark on what is here (Maren: also treat the squad) |
| `S` | Save the game |
| Letters, `DEL`, `RETURN` | While talking: type a keyword (up to 12 letters) and ask; `RETURN` on an empty line leaves |
| `RETURN` | On the ending screen: stay. At the start, if there is a saved game: go on with it |
| `F1` | On the ending screen, and at the start if there is a saved game: start a new game |

Both sets of movement keys always work. There is no joystick support.

## Building the assets

`tools/build_game.py` turns the data files into everything the game loads, and assembles it. So after
editing the tile art in `tools/make_tiles.py`, a map in `maps/`, a location in `places/` or what somebody
says in `dialogue/`, just build again. What it generates is in `gen/`, which is committed. Only the
portraits have a step of their own, below.

**Maps.** A map is 48 rows of 64 legend characters followed by meta lines (`start`, `place`, `person`,
`wander`, `exit`). Ground and roads are passable: `.` ground, `=` road, `-` and `|` lane markings, `%`
cracked road, `^` hot spot, `,` and `'` cart tracks (across and down), `~` runoff ditch. Everything else blocks: `#`
brick wall, `C` concrete, `W` broken window, `D` door, `R`/`E` tin roof and its edge, `F`/`V`
chain-link fence, `+` fence post, `G` gate (Vesna opens it: each cell becomes the tile below it),
`!` hazard sign, `o` barrel, `g` greenhouse glass, `*` plants, `[` `]` wrecked car, `P` pump, `S`
market stall, `T` tent, `K` cart, `:` rubble, `Q` pipe, `Y` coolant valve, `H` service hatch, and
`@` for the 6×4 reactor dome. `O` is a doorway (passable) and `p` the loose board in the storehouse wall. Fort Union has some of its
own, such as flagstones, the flag, the altar and the silo lids: the whole list is `LEGEND` in `tools/make_map.py`.

A room is a file of its own, `maps/<map>-<room>.txt`: 18 rows of 40 characters. `f` floor, `U` stairs up and `O`
are passable; `X` darkness, `x` rock, `L` lamp, `B` bolted door, `d` desk, `t` table, `j` table with a book, `s` shelf,
`u` bed, `e` note on the wall, `c` sacks, `n` full drum, `k` tins, `r` grate and `a`/`b` (Voss's head and body) are not.
`tests/test_map_data.py` checks the rules for maps and rooms: no hot spot ever cuts off part of the town, everyone can be reached, and the valve and
hatch can only be reached through the open gate. `tests/test_fortunion.py` does the same for the base.

**Locations.** `places/cinderhill.txt` and `places/fortunion.txt` say who lives there, what each squad member's skill does
where, what there is to find, what the squad says about things, and how the place changes as the story moves on. [`places/README.md`](places/README.md) explains how to add a location.

**Portraits.** Each portrait is a 128×152 PNG in the C64 palette with at most two colours in every
8×8 block, saved as `assets/<name>_c64_128x152.png`. Convert it with:

```sh
python3 tools/make_portrait.py hesper Ilse-Brandt Tamsin-Reyes Jory-Platt Odalys-Finch Pip Silas-Corwin Abel-Voss
```

Somebody new can have a stand-in, a dark figure with a letter, until the real portrait is painted:
`python3 tools/standin_portrait.py Grant`. The six people of Fort Union have those for now. The real one takes its place under the same name.

The converter maps every pixel to the nearest C64 colour. In any block that has more than two, it
keeps the two most common, and it reports how many blocks it had to change.

A cell can't hold skin, black and white at once, so each portrait's eye whites and irises are a
second layer, `assets/<name>_eyes_128x152.png`. The same command turns it into `gen/eyes_<name>.bin`:
up to four white and coloured hardware sprites that the talking screen draws over the bitmap. The
talking screen saves the walking screen's sprite registers and puts them back on leaving.

Both PNGs are made from the painted sources in `assets/original/` by
`assets/original/convert_c64.py`, which has one settings block per character. It writes 4x
previews of the finished faces, eyes included, to `assets/original/c64_preview/`.

**Dialogue.** Each person's conversation is a plain text file, for example
`dialogue/cinderhill/hesper.txt`. It sets their name and role, and lists topics, each with a keyword, the
answer and, for a secret, the find it `needs`, what the person says until then and Vesna's hint. A squad
member can have an aside to an answer.
[`dialogue/README.md`](dialogue/README.md) explains the format.

`tests/talksim.py` holds the same conversation rules in Python, and the talking-screen tests compare
the game against it.

**Dead ends.** `python3 tools/solve_place.py` plays all the locations on paper and lists what can be found, in
an order that works. If something can never be reached, it says what. The tests run it too.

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
| `walk.asm` | Step glide, camera, collision, edge clamp |
| `view.asm` | Draws the map into the back screen buffer |
| `input.asm` | Keyboard matrix scan: movement and action keys |
| `people.asm` | Townspeople sprites: placement, visibility, blocking, wandering |
| `status.asm` | Status line: location, area and Geiger meter |
| `squad.asm` | Health, leader, actions, radiation, healing, messages, the ending |
| `place.asm` | Loading a location, setting the squad down in it, exits |
| `room.asm` | Rooms and the ways between them, unpacking maps, things to hear |
| `locfmt.inc` | The layout of a location in memory, shared by the game and the location files |
| `spots.asm` | Skill spots: what a member's skill does where |
| `scene.asm` | Scenes: people and tiles that change when the story moves on |
| `examine.asm` | What U does: finds, looks and remarks, one after the other |
| `state.asm` | What the squad has found out and done, per location |
| `save.asm` | Saving the game, and going on with it |
| `hud.asm` | Squad strip: names, health bars, message line |
| `charset.asm` | Builds the character set (ROM font + tiles) |
| `talk.asm` | Talking screen: entering, the portrait, the raster split, leaving |
| `confront.asm` | Confronting somebody: denials, what brings them down, the confession |
| `disk.asm` | Loading files from disk, the loading screen, the REU cache |
| `talktext.asm` | Bitmap text: the font, header, scrolling conversation, typing |
| `talkrules.asm` | Keyword matching, answers that need a find, flags, the Known list, the squad's asides |
| `hw.inc` | Hardware registers and memory map |

- **Memory:** the program runs from `$0801` to about `$4750`, followed by what the squad has done in each
  location (up to `$4DFF`); it may grow to `$57FF`. The location is at `$5800`–`$917F`: header with tables,
  texts, words and the packed maps. The town's map is unpacked to `$9180`, and the room the squad is in to
  `$9D80`, the 18 map rows below the town. `$A200`–`$BFFF` holds the file of the person being talked to: portrait, eye
  sprites and everything they say. VIC bank 3 has two screen buffers at `$C000` / `$C400`, the character
  set at `$C800` and the squad sprite at `$E000`. The colour buffer is at `$0400`. BASIC ROM is banked out.
  Radiation is computed from the hot spots near the squad.
- **Disk:** the program, then for each location a file `PLACE <n>` (map, texts, words) and a file
  `TALK <n><letter>` for each person who talks, and `FACE <n>` for the one who is confronted there. Going somewhere loads the one, starting a conversation
  the other. `SAVEGAME` is the save: a header with a checksum, the squad, and what it has done in every location. It is written
  as `SAVE NEW` first and only then takes the old one's place, so there is always a good one, even if the drive is
  switched off on the way (except in the split second in which it writes the directory itself). Without its location the game can't go on, so it waits for the disk; a conversation that
  can't be loaded just doesn't start.
- **Character set:** codes 0–63 are the C64 ROM font, copied in at start-up. Tiles start at
  `$40`, and every tile code from `$80` up is impassable, so collision is a single compare.
- **Split screen:** a three-stage raster interrupt chain runs the status line and HUD at
  40 columns with no scroll, and the map band in between at 38 columns with the frame's fine
  scroll.
  The white line above the squad's names is one raster line where the VIC has nothing to draw, with the background
  white for just that line.
- **Talking screen:** it runs its own two-interrupt raster chain. Rows 0–18 are a hi-res bitmap
  at `$E000`, with cell colours at `$C000`. Rows 19–23 are text. They start
  5 raster lines late, on line 208, which leaves room for the white line on 205. The bitmap sits under the KERNAL ROM, where the CPU can write but can't read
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

## Spoiler: Cinderhill

> **Warning: this section and the next give away both mysteries and their solutions.** Stop reading here if you
> want to work it out yourself.

Corwin, the mayor, has been stealing the reactor's coolant. His men tapped the coolant line at the
valve behind the dome, filled tanker carts at night through the compound's back fence, stored the
water in the storehouse and sold it to the caravan by the barrel. Voss caught them and hid
under the dome, behind the tunnels and a door he bolted himself, keeping the reactor alive by hand.

To finish the game, find Voss, bring him up, and confront Corwin with him in front of the whole town. Corwin
denies three things, and each denial falls to one word the squad has to have found:

| He says | It falls to |
|---|---|
| Nobody has touched the coolant line | TAPPED, TRACKS or CARTS |
| Only a few barrels of grain | BARRELS or DRUMS |
| Then my men did it behind my back | LEDGER |

**U** is the leader's skill, **T** talks, and **1–4** choose the leader (Vesna, Dials, Maren, Rook). In a conversation
you type a word and press RETURN; you can type any word, even one that isn't on the Known list.

1. **Pip** (Market Row, wandering) wants the lucky bolt back. It is in the wrecked car in Old Lots, in the
   north-west: press U next to it, whoever leads: **BOLT**. Then ask Pip about the GHOST, and Pip tells you
   about the HATCH behind the dome, which Dials needs to know about before forcing it.
2. **Brandt** (the reactor gate): with **Vesna** leading, press U next to Brandt. The Warden opens the
   gate. Talking alone never does.
3. **The valve** (inside the yard, behind the dome, at the left end of the pipe): with **Dials**
   leading, press U next to it: **TAPPED**.
4. **The cart tracks** (outside the compound, along the back fence and down its east side): with
   **Rook** leading, stand on or next to them and press U: **TRACKS**.
5. **Jory** (the west-edge shack, West Shacks): with **Maren** leading, press U next to Jory to treat
   the fever, then talk and ask JOB: **CARTS**.
6. **Odalys** (the caravan camp) needs a reason to talk. Either will do: with **Vesna** leading, press U next
   to the drums at the camp (**STAMP**), or with **Rook** leading, press U next to the cart by the
   storehouse, where the dog hides (**BISCUIT**). Then ask WATER: **BARRELS**.
7. **Voss's house** (Market Row, the open doorway in the north-west): the **LOGBOOK** is on the table, for any leader.
   With **Vesna** leading, press U below the note on the wall: **KNOCK**. Nobody gets to Voss without it.
8. **The storehouse** (next to the town hall): the door stays locked. Once the squad knows TRACKS, press U with
   **Rook** leading below the crooked board at the right end of the front wall, and step in. In there, with
   **Maren** leading, press U next to a drum: **DRUMS**. This opens Odalys, too.
9. **The town hall** (the open doorway beside Corwin): with **Dials** leading, press U at the desk: **LEDGER**.
10. **The hatch** (behind the dome, at the right end of the pipe): with **Dials** leading, press U next
    to it to force it open, then step onto it to climb down into the cellar.
11. **The cellar** looks empty. With **Rook** leading, press U below the grate in the pipes on the back wall, and step in.
12. **The old tunnels**: follow the banging, which gets louder, to the bolted door on the far right.
    With KNOCK known, press U next to it, whoever leads.
13. **Voss** (under the dome): press T next to Voss and ask CORWIN (MAYOR works too), then **COME**. Leave with
    RETURN on an empty line, and he comes along.
14. **The town hall**: climb back up. The whole town stands in front of the town hall, Voss beside Corwin. Press T next to
    Corwin and type a word for each denial, for example TAPPED, DRUMS, LEDGER. After a wrong word, Vesna has a hint (`1`).
15. When he has nothing left to say, press RETURN for his confession, and RETURN again for the ending.

Nothing is lost by fetching Voss early: everything can still be found afterwards, and the confrontation waits. Only
Corwin's lies end there, so talk to him first if you want to hear them. They change with what you have found.

**Who speaks up.** The ending has a sentence for each of these, and they also speak in the confrontation:

- **Hesper**, if you told about Jory's CARTS.
- **Jory**, if treated and asked about JOB. Jory is only in the crowd after the treatment.
- **Odalys**, if you know BARRELS.
- **Tamsin**, if Maren found the RUNOFF.
- **Brandt**, if you heard about VOSS from the Warden.

Hesper and Tamsin aren't needed, but they fill in the story. Hesper knows that the town's water tanks
are draining too fast, and says so about TANKS once Dials has read the pump's gauge (**GAUGE**). Tamsin has
seen lights in the reactor at night, and says so about VOSS once Maren has looked at the ditch by the
greenhouse (**RUNOFF**). The logbook opens both Tamsin and Brandt, too. Corwin is
friendly and lies about everything, until the end; his answers can be caught against what the others say. Brandt holds
something back about VOSS until Rook has found the tracks or somebody the logbook.

The quickest way through: steps 1, 2 and 3, STAMP and BARRELS in step 6, the note of step 7, then 9–15.

## Spoiler: Fort Union

The first twelve people here were the crew of the silos. They launched one missile and saw what it did. So that nobody would ever launch
the other, they made up a prayer: a scripture cut out of their manuals, a chant that is the launch checklist, a holy Angel
nobody may touch, and a last line, "let them be". Three generations later people believe every word. President Hale found the crew's log as a young
person, tore the last page out of the scripture and kept quiet. Now food is running out, and Hale has promised them Reunion Day: two keys will
be turned at the altar, and America will come back. Hale is sure that the missile is long dead. It isn't.

To finish, have everybody called together, and show them what Hale has hidden:

| Hale says | It falls to |
|---|---|
| The scripture is whole | PAGE |
| Silo Two drowned long ago | LOG or BOOTS |
| The Angel is cold | PANEL |

1. **The chapel** (Silo One, in the east): walk up the aisle and press U below the writing on the back wall, whoever leads: **PLEDGE**.
2. **Grant** (on the porch by the inner gate, in the west): with **Vesna** leading, press U next to Grant. The gate in the north opens.
3. **The padlock** (Silo Two, behind the gate): with **Rook** leading, press U next to it: **BOOTS**. Then press U next to the vent, further
   east, still with Rook, and climb down.
4. **The crew's quarters**: press U next to the desk on the right, whoever leads: **LOG**.
5. **The flag** (behind the altar): press U next to the foot of its pole, whoever leads: **STARS**. Forty-three is the number that opens **Silo Three**, in the
   north-west: press U next to its door.
6. **The Angel**: go round it to the key room on the right. With **Dials** leading, press U next to the lit panel, where the cable ends: **PANEL**.
7. **Hale** (at the altar): ask about BOOTS or SILO. Hale sends Grant away from the porch, and the **White Room** is free. With **Vesna** leading,
   press U next to the desk under the seal: **PAGE**. (Step 8 also gets Grant off the porch.)
8. **Mercy** (by the chapel door): ask about LOG. The bell rings, and everybody comes to the altar.
9. **Hale**, at the altar: PAGE, LOG, PANEL. When there is nothing left to say, press RETURN for the confession, and RETURN again for the ending.

**Who has a sentence in the ending:**

- **Libby**, a child on the parade ground, if you heard the end of the RHYME: ask about SECRET with PAGE or LOG known.
- **Penn** (in front of the stores), if **Maren** pressed U next to the sacks inside: **RATIONS**. Penn then also tells about the OIL.
- **Quill** (in the cage), if **Dials** opened the lock: press U next to Quill.

They also speak up while Hale is confronted. The quickest way through: steps 1 to 6, 8, the White Room of step 7, and 9.
