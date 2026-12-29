# Dialogue

Every conversation, one file per person, in a folder per location: `dialogue/cinderhill/` and `dialogue/fortunion/`.
`tools/build_game.py` builds them into the game. The skill spots and what changes in town are in
`places/cinderhill.txt`. `confront.txt` is the mayor confronted, `ending.txt` the ending. `shared.txt` lists the few
words that mean the same in every location (see `places/README.md`).

## How to read a script

Each file is one person, in the same format as `dialogue/cinderhill/hesper.txt`:

- `greet` is the opening line. `greeting after WORD` is another one, for when that word is on the squad's Known
  list: the first in the file that applies is used, and `greet` if none does.
- `unknown` is the reply to a word the person knows nothing about.
- Each `topic` lists a keyword and any aliases. `say` under it is the answer. Most topics have
  nothing else: ask, and you're told.
- `needs WORD` under a topic makes it a secret: it's only answered once that word is on the squad's
  Known list. Up to three words, any one of them is enough. `needs flag TREATED` waits for something
  the squad has done instead. `needs` before the first topic counts for all of them.
- `else` is what the person says to a secret until then. Without one they say their `deflect` line.
  After being asked, the header shows `holding something back` until the secret is out.
- `topic CARTS after WORD` is another version of a topic. It stands before the ordinary one, and the first version
  that applies is the answer. Until then it doesn't exist: nobody is `holding something back`. That's how
  Corwin's lies work: he has a smooth answer for everything, and another one once the squad has seen the truth.
  `after` takes one or two words, any one is enough, or `after flag NAME`. A version has to teach the
  words and set the flags of the one it replaces (the tool checks it), so that nothing is lost for good. With a `needs` of its own it doesn't count as teaching them.
- `set NAME` sets a flag when the answer is given: something has been agreed on, or told.
- `hint` is what Vesna can say after that brush-off, if the player presses `1`. Every secret has one: it says
  where to look or whom to send, and teaches no word. `hint` before the first topic goes with a `needs` there.
- `aside ROOK ...` is what a squad member can add to an answer, once the player presses their number.
  One per topic. The game prints the name in front. An aside may teach a word in CAPITALS, but not a find's and
  not a word that answers a denial (see below). In Cinderhill each person has two asides, by different members, and Corwin one more in each other version of his answers.

An `else` line behind `; spare:` isn't used.

Words in CAPITALS in a `say` line join the squad's Known list when the answer is given, those in an
`aside` when it is spoken. Nothing else is capitalised, so no word gets added by accident. All text wraps to 24 columns in the game.

`hesper.txt` is the M3 file plus new topics at the end, marked NEW. The M3 answers are unchanged; TANKS is
now a secret, and two of them have asides.
The new topics answer words the squad learns from other people.

## Confronting somebody

`confront.txt` in a location's folder is for one person there: `person`, `name`, `role`, `greet`, `unknown` and
topics as in any script are what they say afterwards. Those answers need nothing and teach nothing. The confrontation
itself:

```
confront after flag OPENED until flag GONE
  start What is this? I keep the road, that's all I do.
  start VOSS You kept more than that.
  again Still here? I have a road to keep.
  brush That has nothing to do with it.
  unfound Who told you that? Show me.
  silence The keeper says nothing.
  crowd nobody listens
  confess Yes. I turned the wheel, and I left it turned.
denial I never saw a grave on this road.
  by RIBBON LANTERN
  hint There was something red by the sign.
  reply VOSS I tied it there myself.
  reply JORY after CARTS So did I.
  crowd nobody is listening
```

- From the first flag on, talking to that person is the confrontation, until the confession sets the second.
- There are 1 to 4 `denial`s, one after another. `by` has one to three words. The denial falls when the player types
  one of them **and** the squad has found it. Any other word it knows gets `brush`, everything else
  `unfound`, and after both Vesna has the `hint`.
- `reply` lines answer a denial that falls. A name in capitals in front is who says it, without one it's
  the person confronted (`start` and `confess` work the same way). `after` is one word or flag: they only say it if the
  squad found that out.
- `crowd` is the line under the person's name, 24 letters at most: once for the beginning, then one for each denial that has fallen.
- After the last one there is only `silence`, and RETURN brings `confess`.
- The squad can leave at any time and go on later. `again` is the greeting then.
- `start` with the first denial, and the replies with the next one, have to fit on one screen (15 lines).

## Cinderhill: the clue chain

| Who | Where | What they give up |
|---|---|---|
| Hesper | pump house | CARTS, once Jory has told about them: the numbers for those three nights (READS). VOSS: his house on Market Row stands open. TANKS, once Dials has read the GAUGE on the pump: the tanks drain too fast, which points to CORWIN and the CARAVAN. LEDGER, once Dials has found it: forty barrels a week is the missing water |
| Brandt | reactor gate | VOSS, once the squad has found the TRACKS or the LOGBOOK: Voss went into the compound that night and the Keepers sealed it. Also names PIP, who climbs the back fence. RUNOFF, once Maren has found it: Tamsin has a point |
| Tamsin | greenhouse | REACTOR: the runoff kills the plants. VOSS, once Maren has looked at the RUNOFF or somebody has found the LOGBOOK: there are LIGHTS in the reactor at night |
| Jory | west-edge shack | Only after Maren's treatment: the mayor's men filling tanker CARTS at the COOLANT VALVE |
| Odalys | caravan camp | WATER, once Vesna has seen the STAMP on the drums or Rook has found the dog BISCUIT, or Maren knows what is in the DRUMS: it's bought by the barrel from the back of the reactor, so BARRELS. Asked about the barrels, Odalys adds that they're stamped with the town hall's mark |
| Pip | Market Row | JOB gives the GHOST. GHOST gives the HATCH behind the dome, once somebody has found the lost BOLT. Also names JORY and ODALYS |
| Corwin | town hall | Answers everything warmly and lies. Blames OUTSIDERS. Changes his story about TANKS, TRACKS, BARRELS, TAPPED, CARTS, VOSS and the LEDGER once the squad has seen the truth. Confesses in `confront.txt`, once Voss has come up |
| Voss | under the dome | The tapped coolant line, and names Corwin (NAMED). Then he can be asked to COME along (COMING), and the town gathers. PROOF says what the town would need |

Nobody in town knows where Voss is, and no line may say so outright.

Corwin's denials fall to six words, and each comes from exactly one place:

- *Nobody has touched the line:* TAPPED, TRACKS or CARTS. *Only grain:* BARRELS or DRUMS. *My men, behind my back:* LEDGER.
- **CARTS:** Jory.
- **BARRELS:** Odalys.
- **TRACKS:** Rook's skill at the back fence.
- **TAPPED:** Dials's skill at the valve.
- **DRUMS:** Maren's skill at the drums in the storehouse.
- **LEDGER:** Dials's skill at the desk in the town hall.

Voss and everyone else mention these things in lower case, so talking can't count as finding
them.

Corwin's lies can be caught against the others:

- Grain barrels, against Odalys's town-hall drums.
- "My men take a short cut", against the tracks.
- "Brandt guards it day and night", against Brandt's "it's a long fence".

## Cinderhill: what the squad's skills add

These are the `use` lines of `places/cinderhill.txt`.

1. **Skill lines on the squad strip.** These are the message line in the HUD, 40 columns
   max. What they teach is in the keyword dictionary after every answer's word. U again at a
   spot is harmless: the word is already known, or `the gate stands open.` / `the hatch stands
   open.` Maren next to a treated Jory treats the squad.

   | Skill spot | Message | Effect |
   |---|---|---|
   | Rook, back of the compound fence | `rook: cart tracks lead to the storehouse` | TRACKS joins Known |
   | Dials, the coolant valve (inside the grounds) | `dials: someone tapped the coolant line!` | TAPPED joins Known |
   | Dials, the hatch, HATCH known | `dials forces the hatch. stairs go down.` | The hatch opens to the cellar |
   | Dials, the hatch, HATCH not known | `dials: a kid tried a stick. which kid?` | Nothing |
   | Rook, the loose board, TRACKS known | `rook pulls a loose board. a way in.` | The way into the storehouse opens |
   | Maren, a drum in the storehouse | `maren: warm drums. it's reactor water.` | DRUMS joins Known |
   | Dials, the desk in the town hall | `dials: a ledger. forty barrels a week!` | LEDGER joins Known |
   | Rook, the grate in the cellar | `rook shifts a grate behind the pipes.` | The way into the tunnels opens |
   | Anyone, the bolted door, KNOCK known | `two knocks, then three. bolts slide.` | The way to Voss opens, and the banging stops |
   | Anyone, the bolted door, KNOCK not known | `something moves inside. then silence.` | Nothing |
   | Vesna, next to Brandt | `vesna talks brandt into opening up.` | The gate opens |
   | Maren, next to Jory | `maren treats jory's fever.` | The TREATED flag is set, and Jory talks |

2. **Jory is locked.** Every topic needs the TREATED flag, which only Maren's treatment sets.
3. **The confrontation and the ending.** Once Voss has named Corwin and been asked to COME, the scene after COMING
   begins. Corwin's file is now `confront.txt`. His confession sets ENDED, and leaving him shows `ending.txt`, with a sentence for
   each of Hesper (READS), Jory (CARTS), Odalys (BARRELS), Tamsin (RUNOFF) and Brandt (NIGHT) if the squad has that.
   After it everybody goes home, except Brandt, who stays beside Corwin, and most people have something new to say.

## Fort Union: the clue chain

What happened there is in the README's spoilers. Everybody at Fort Union is "they". Nobody there mentions Cinderhill or anything about it, and nobody in
Cinderhill mentions the base; the only link is the road.

| Who | Where | What they give up |
|---|---|---|
| Grant | the porch, by the inner gate | BOOTS, once Rook has found them: it's all in the book. Vesna's skill with the PLEDGE opens the gate |
| Penn | the stores | FOOD and OIL, once Maren has counted the RATIONS: three weeks, and lamp oil for a silo that is said to be flooded |
| Libby | the parade ground | The end of the RHYME, under SECRET, once the squad knows the PAGE or the LOG |
| Mercy | the chapel door | PAGE: it fits the tear. LOG calls everybody together (CALLED) |
| Quill | the cage | PANEL, once Dials has read it: it still works. BOOTS. Dials's skill opens the lock (FREED) |
| Hale | the altar | Smooth and kind, and seldom a plain lie. BOOTS or SILO sends Grant to Silo Two (WATCHED), so the porch is free. Confesses in `confront.txt` (ENDED) |

- What Hale's denials fall to (PAGE; LOG, BOOTS; PANEL) are all finds, so nobody can just say them. Others mention them in lower case.
- Once everybody is called together, talking to Hale is the confrontation. So nothing anybody else says may depend on what only Hale can set off: the solver
  checks that (`going straight for flag CALLED`).

## Numbers

- **Keywords:** Cinderhill has 36 words of its own, of at most 48: 2 known at the start (besides the shared
  NAME and JOB), 23 from answers, 4 from skill spots and 7 finds. The two Known rows show about the newest dozen.
  Older words stay known and still work when typed.
- **Topics:** 201 across the 8 people, other versions included, and 6 for Corwin afterwards. Hesper has the most at 32, which is the limit.
- **Size:** each person's part of the talk file may be 4,668 bytes; in Cinderhill the largest is Hesper's with 4,558. The confrontation has 2,549.
- **Checks:** the draft passes all of the tool's own limits:
  - 24 columns per line;
  - 15 lines for a question, its answer and the aside;
  - no two keywords sharing their first 4 letters within one person;
  - only characters the font has.

Fort Union has 24 words of its own (2 known on arrival and 7 finds), 173 topics across its 6 people and 3 for Hale afterwards. Grant and Quill have 32, and
Mercy and Quill are within a few bytes of the size limit: a new answer there has to replace another.

## My calls (please check)

- Brandt, Tamsin, Odalys, Pip and Hesper never get a he or she. Voss and Corwin are "he", as in
  the built text. Jory is never he or she either.
- Jory's fever is left ambiguous: a cold, or standing in the warm runoff. It isn't poison.
- Pip's way into the compound is a hole only a kid fits through, so it doesn't bypass Vesna's
  persuasion.
- The Keepers watch the front gate, and the carts used the back fence. That's how the theft
  happened under their noses.
- Brandt's gate opens only to Vesna's skill. The tracks get the story out of Brandt, not the key.
- Small inventions: six Keepers, forty barrels a week, Corwin's twelve years as mayor, the
  caravan dog Biscuit, about three hundred people in town.
