# Locations

Everything about a location is in data files, so adding one needs no assembly. The game disk holds the
locations that `list.txt` names, in that order: the first is where the game starts. There can be eight.

The smallest complete example is the tests' second location, a stretch of road with a keeper on it:
`places/testroad.txt` and `dialogue/testroad/keeper.txt`. (Its map is
`maps/testroad.txt`, and it isn't in `list.txt`.) Cinderhill, `places/cinderhill.txt`, uses everything there is.

## Adding one, file by file

Say the new location is called `reservoir`.

1. **`maps/reservoir.txt`** is the map: 48 rows of 64 characters, then lines for the start cell, named
   areas, people and exits. The README's "Building the assets" lists the characters, and
   `tools/make_map.py` starts with the exact format. Add 18 more rows for a basement.
2. **`places/reservoir.txt`** has the title (10 characters at most), the message on arriving, the words the
   squad knows from the start, the cast, what each squad member can do where, what there is to find, what
   the squad says about things (see below), and the ending if the game can end here. The format is at the top of `tools/make_place.py`.
3. **`dialogue/reservoir/<person>.txt`**, one for each person who talks. `dialogue/README.md` explains
   them.
4. **A portrait** for each person who talks, as in the README's "Portraits". The cast line names it.
5. **Exits**, in both directions. In the map file of each side:

   ```
   exit X0 Y0 X1 Y1 PLACE AX AY
   ```

   A step into the rectangle X0,Y0 to X1,Y1 leads to cell AX,AY of PLACE. The arrival cell can't be in an
   exit itself, or a step would lead straight back.
6. Add the name to **`places/list.txt`**.
7. `python3 tools/build_game.py` builds the game and its disk. Mistakes are reported with the file and, in a
   place file, the line.
8. `python3 tools/solve_place.py` plays all the locations in `list.txt` on paper, starting in the first and
   going through the exits. It lists what can be found, in an order that works, or says which location,
   topic, skill spot or person can never be reached, or which exit has no way back. The tests do this too.
   With a name (`solve_place.py reservoir`) it plays that location alone.

## Something to look at

`U` should have an answer almost everywhere. Three kinds of lines in the place file give it one:

```
find GAUGE at 7 16 by DIALS
  say chalk on the gauge. going down.
  again same marks. still going down.
look at 40 40
  DIALS good lock. too good for grain.
  ALL locked.
kind BARREL
  ROOK fresh mud. these barrels move.
  ALL a drum.
```

- A **`find`** teaches its word, which no answer, known word or other find may teach as well. The word has to be
  in the `say` line, where it lights up. Without `by`, any leader makes it; with it, the others say whose it is.
  Topics and skill spots can need the word.
- A **`look`** is about one cell, a **`kind`** about every tile of these kinds (the names in
  `tools/make_tiles.py`, or `DOME`). Both have a line for each member; `ALL` is for those without one.
- They all work from the cell itself and the four beside it. A find or look goes on something the player
  can see: plain ground, road and floor are refused.
- `U` goes through what is there one press at a time: new things, then used skill spots, finds, looks,
  and kinds in the order of the file. So put rare kinds first and fences last.
- The game puts the speaker's name in front (`dials: `), and name and line together have 40 characters.

## What the squad takes along

Each location remembers what the squad did there: who it met and what they were asked, the skill spots
used, the open gates, and its own Known list. The squad's health and leader go along.

Words belong to the location they are used in, except the ones in `dialogue/shared.txt`. Those, 16 at
most, mean the same everywhere: once found, they are on the Known list in every location. That is the way to
have something learned in one place matter in another.

## Limits

| Per location | At most |
|---|---|
| People with a sprite | 7 |
| Cast, figures on the map included | 8 |
| Skill spots | 16 |
| Map cells that one skill spot changes | 85 |
| Finds | 16 |
| Looks | 16 |
| Looks and kinds together | 32 |
| Tiles in all kinds together | 64 |
| Exits | 8 |
| Named areas | 16 |
| Words of its own | 48 |
| Flags, one for each skill spot and each `set` | 64 |
| Topics per person | 32 |
| Everything one person says | 4.6 KB |
| Map, texts and words together | 18.5 KB |

The disk is the tightest one. A person takes about 23 of its 664 blocks and a location's map and texts
about 39, so a town with eight talking people needs roughly 225.
