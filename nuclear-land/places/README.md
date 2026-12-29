# Locations

Everything about a location is in data files, so adding one needs no assembly. The game disk holds the
locations that `list.txt` names, in that order: the first is where the game starts. There can be eight.

The smallest complete example is the tests' second location, a stretch of road with a keeper on it:
`places/testroad.txt` and `dialogue/testroad/keeper.txt`. (Its map is
`maps/testroad.txt`, and it isn't in `list.txt`.) Cinderhill, `places/cinderhill.txt`, uses everything there is. Fort Union, `places/fortunion.txt`, was added with these steps and no
new assembly.

## Adding one, file by file

Say the new location is called `reservoir`.

1. **`maps/reservoir.txt`** is the map: 48 rows of 64 characters, then lines for the start cell, named
   areas, people and exits. The README's "Building the assets" lists the characters, and
   `tools/make_map.py` starts with the exact format. A room of it is a file of its own, `maps/reservoir-<room>.txt` (see below).
2. **`places/reservoir.txt`** has the title (10 characters at most), the message on arriving, the words the
   squad knows from the start, the cast, what each squad member can do where, what there is to find, what
   the squad says about things (see below), and what changes when the story moves on. The format is at the top of `tools/make_place.py`.
3. **`dialogue/reservoir/<person>.txt`**, one for each person who talks. `dialogue/README.md` explains
   them.
4. **A portrait** for each person who talks, or a stand-in, as in the README's "Portraits". The cast line names it.
5. **Exits**, in both directions. In the map file of each side:

   ```
   exit X0 Y0 X1 Y1 PLACE AX AY
   ```

   A step into the rectangle X0,Y0 to X1,Y1 leads to cell AX,AY of PLACE. The arrival cell can't be in an
   exit itself, or a step would lead straight back.
   Where a road leaves at the edge of the map, draw it on through the wall there, so that it shows where one can
   leave, and let the rectangle cover that opening too: nobody may walk off the map.
6. Add the name to **`places/list.txt`**.
7. `python3 tools/build_game.py` builds the game and its disk. Mistakes are reported with the file and, in a
   place file, the line.
8. `python3 tools/solve_place.py` plays all the locations in `list.txt` on paper, starting in the first and
   going through the exits. It lists what can be found, in an order that works, or says which location,
   topic, skill spot or person can never be reached, or which exit has no way back. The tests do this too.
   If somebody is confronted there, it plays once more with a squad that goes straight for that.
   With a name (`solve_place.py reservoir`) it plays that location alone.

## Rooms

A room is one screen, `maps/<map>-<room>.txt`: 18 rows of 40 characters. Column 0 and the last two are dark (`X`), and the
squad can only be in rows 2 to 15. The place file names it and says how to get in and out, one `way` for each
direction. Cells in a room have its key in front:

```
room CELLAR DAMP CELLAR
way 34 4 to CELLAR 9 4
  say the squad climbs down into the dark.
way CELLAR 8 4 to 35 4
  say the squad climbs back up into the yard.
```

- A step onto the first cell leads to the second. That one can't be a way itself, a hot spot, or somebody's place.
- An exit from another location can't lead onto a way either.
- To shut a way, put something solid on its cell and have a skill spot change that (`become`). A spot can only
  change tiles that are all in the town, or all in the same room.
- What the squad opened in a room is still open when it comes back. There is no radiation in rooms, and no
  townspeople; somebody drawn on the map, as Voss is, can be there.
- Skill spots work in rooms as in town. `find` and `look` take `in`: `find RAG in CELLAR at 12 4`.

Two more things for skill spots: `use ANY ...` is for whoever leads, and `else`, in a spot with `needs`, is what `U` says
until one of them is met. It comes up in its turn with the finds and remarks there, so it hides nothing.

## Something to hear

```
hear in CELLAR 3 3 9 5 until flag SHUT
  say drip. drip. somewhere below.
hear 1 18 20 30 after MARKET until BOLT once
  say a kid shouts: "where's my lucky bolt?"
```

The line comes up when the squad enters the rectangle (without `in`: of the town), and not again until it has
left it. `after` takes one or two words, any one is enough, or a flag: before that there is nothing to hear.
`until` takes a word or a flag that ends it for good. `once` is for the first time only, which suits something
people say to each other. All three are optional, in this order. Where rectangles overlap, the first in the file
that has its time counts, so put the smallest first. After a step through a way, its own message stays up, and the sound comes with the next step.

## Scenes: when the story moves on

```
scene after flag TOLD
  say the keeper blocks the road.
  person k 27 17 after flag PAID
  tile 33 18 BARREL
  tile SHED 22 10 BARREL
```

From when the flag is set, people stand somewhere else and the map changes, in the town or in a room. A scene
begins when the squad leaves the conversation in which its flag was set (`set` in a dialogue file), and `say` is
the message then. Of several scenes the last one in the file whose flag is set counts, and only that one:
whoever it doesn't mention is back where the map has them. `after` on a `person` line is one word or flag they
wait for: they come at once when a skill spot sets it. Someone a scene has moved doesn't wander. A person who is drawn on the map is moved with
`tile`. The tool checks that everybody has a cell to stand on and that nobody and nothing gets out of reach.

## An ending

A location can have one: somebody is confronted there (`dialogue/<name>/confront.txt`, see `dialogue/README.md`), and
leaving them after the confession shows `dialogue/<name>/ending.txt`. The place file only says where the squad stands if the
player stays:

```
scene after flag ENDED
  say the crowd goes home. it's quiet again.
ending 30 43
```

It needs a scene that begins with the confession's flag, whose line is the message then. In `ending.txt` a blank line
starts a new paragraph, and `after WORD:` or `after flag FLAG:` in front of a sentence has it only if the squad found that out. All of
it together has 17 rows of 36 columns.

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
- Something new always comes first: a skill spot that works now, then a find that is the leader's. After that `U` goes through
  what is there one press at a time: skill spots that aren't open yet (`else`), used ones (`again`), finds for somebody else, finds made,
  looks, and kinds in the order of the file. So put rare kinds first and fences last.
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
| Looks and kinds together | 48 |
| Tiles in all kinds together | 64 |
| Exits | 8 |
| Rooms | 8 |
| Ways | 24 |
| Rectangles with something to hear | 24 |
| Scenes | 4, with at most 63 tiles each |
| Named areas | 16 |
| Words of its own | 48 |
| Flags, one for each skill spot, each `once`, each name after `set`, and for a confrontation two more than it has denials | 64 |
| Topics per person | 32 |
| Everything one person says | 4.6 KB |
| Tables, texts, words and packed maps together | 14.3 KB |

The disk is the tightest one. A person takes 22 to 30 of its 664 blocks, a confrontation about 22 and a town like Cinderhill
about 47, so a town with eight talking people needs roughly 280. With the program, Cinderhill and Fort Union on it, 79 are free, and
a saved game takes 6 (12 while a new one is being written). So the next town needs a second disk, which the game can't use yet.

A saved game knows words, flags, people, topics, skill spots and rooms by number. Adding, removing or reordering any of them makes the
saves of everybody who has been to that place unusable (the game says so); changing what is said, the map, or adding another place doesn't
(but moving the area of a line that is heard only `once` does).
