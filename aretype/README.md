# C64 Horizontal Shoot-'Em-Up

<img src="aretype-c64-preview.png" alt="OpeningTitle" width="600" height="400" />

An R-Type-style, horizontally-scrolling shoot-'em-up for the **Commodore 64**, written from
scratch in 6502 assembly. The whole game is a single source file (`scroll.asm`), assembled with
[ACME](https://sourceforge.net/projects/acme-crossass/) and tested in the
[VICE](https://vice-emu.sourceforge.io/) `x64sc` emulator (PAL).

view a video clip of the game:

https://github.com/user-attachments/assets/4f53f40c-f1fd-4eee-b770-f58aee638c58

## Gameplay

Pilot a ship through scrolling caves and open space, dodging and destroying waves of enemies.
Tap to fire, or hold to charge a piercing **beam** for the tougher moments. Each **stage** sends in
formations of enemies and ends with one of three big **bosses** — hit its green core, watch how it
attacks, and beat it for a score bonus and a harder stage. Quick kills build a **score multiplier** up to x5, and
shooting down a whole formation drops a **pickup**. Lose your last ship and it's **GAME OVER** — the starfield freezes under a **top-5
score table** with your new entry flashing, then it's back to the animated title screen, ready for
another run.

<img src="aretype-terrain.png" alt="The player's ship flying between rocks and machinery in stage 4" width="640" height="400" />

<img src="aretype-boss.png" alt="The player's ship firing at the stage 1 boss" width="640" height="400" />

<img src="aretype-vault.png" alt="The Vault, the stage 2 boss, with its jaws open and its core showing" width="640" height="400" />

<img src="aretype-carrier.png" alt="The Carrier, the stage 3 boss, sending two small ships at the player" width="640" height="400" />

From stage 4 on there are new enemies: the minelayer, the splitter and the shield guard.

<img src="aretype-minelayer.png" alt="A minelayer and its mines in stage 4" width="280" height="175" /> <img src="aretype-splitter.png" alt="Splitters in stage 5, one of them shot into two halves" width="280" height="175" /> <img src="aretype-shieldguard.png" alt="Shield guards in stage 6, one of them without its shield" width="280" height="175" />

### Controls

| Key | Action |
|-----|--------|
| `Space` (title screen) | Start the game |
| `I` | Move up |
| `J` | Move left |
| `K` | Move down |
| `L` | Move right |
| `Space` (tap) | Fire a normal shot |
| `Space` (hold, then release) | Charge and unleash the beam |

## Features

- **Boot splash screen** — the ARE-TYPE key art (`aretype.png`) converted to a full-screen
  multicolor bitmap (Koala format, 160×200 in VIC bank 1), displayed for 3 seconds at power-on
  before the title screen. See [`aretype-c64-preview.png`](aretype-c64-preview.png) for a pixel-exact
  render of what the VIC shows.
- **Animated title screen** — "ARE-TYPE" spelled out in all 8 hardware sprites, one letter per
  sprite. The letters glide in one at a time (last letter first), then ride a sine-wave bob with a
  rolling rainbow color cycle and a beat pulse, over the still-scrolling starfield. A blinking
  `PRESS FIRE TO START` prompt sits in the status bar. Rocks roll by along the bottom, and your ship
  flies past above them: it borrows the letter A's sprite once the beam is below the logo.
- **Game states & attract loop** — a TITLE → PLAY → GAME OVER state machine: lose the last ship and
  a flashing `GAME OVER` (plus a red border blip) shows before the game returns to the title. Left
  alone, the title screen alternates between the logo and the high scores; Space starts a game from
  either one.
- **High-score table** — the world freezes on GAME OVER and a `TOP SCORES` table of the session's
  five best runs appears over the halted starfield, with the score you just earned flashing. Held
  ~5 seconds, or press Space to skip back to the title. Scores live in RAM: they persist across
  runs and reset when the machine powers off (this is a C64 — no save files!).
- **Hardware smooth scrolling** — fine scroll via `$D016` plus a double-buffered coarse-flip, so the
  playfield scrolls pixel-by-pixel with no tearing.
- **Player ship** — keyboard-controlled (IJKL); tap Space for a single shot (up to 6 bullets on
  screen), with no autofire.
- **Charge beam** — an R-Type-style wave cannon: hold Space to charge (the ship's hull pulses, then
  glows steady when ready) and release to fire a wide, **piercing** beam that punches through
  a whole row of enemies. Against a boss it lands once: 3 HP on the core, 1 HP on the armor.
- **Sprite multiplexer** — a sorted, raster-driven multiplexer drives 16 virtual sprites from the
  C64's 8 hardware sprites (player bullets, enemies, enemy bullets, the pickup), next to the player's own.
- **Stages that get harder** — every boss kill starts a new stage: faster enemies, shorter gaps, more
  and faster fire, tougher waves and a stronger boss, up to stage 8 (later stages stay at that
  level). All of it is set by the `lv*` tables in `scroll.asm`, one column per stage.
- **Formations** — 16 waves in six shapes (lines, arrowheads, walls, staircases, pincers), picked at
  random from the eight that suit the stage. Shape and color tell you how an enemy moves:
  red fighters fly straight, green swimmers weave, orange spinners zig-zag, light red eyes home in on
  your height, and purple rams stop, blink and rush.
- **New enemies in later stages** — stages 4, 5 and 6 each open with a new kind, and from then on every
  third formation is one of the new kinds:
  - **Minelayer** (stage 4) — a slow grey barge, two sprites long. It takes three shots, fires, and drops
    mines that hang in the scenery and creep toward your height.
  - **Splitter** (stage 5) — a cyan crystal that drifts toward you. A shot breaks it in two, and the halves
    fly off up and down.
  - **Shield guard** (stage 6) — flies straight behind a yellow shield: the first shot breaks the shield,
    the second one destroys it.

  A charged beam destroys any of them at once.
- **Terrain** — boulders, peaks and stalactites above and below, with machinery and glowing pods set
  into the rock. It starts low in stage 1 and closes in later on, in different colors per stage.
  Touching it costs a ship (or your shield) and it stops every shot, so it is cover too. Enemies fly
  around it, and it ends before the boss arrives. Each stage's landscape is a short script of
  heights (`tsData` in `scroll.asm`), easy to change.
- **Turrets** — guns on the floor and the ceiling, on the machinery and from stage 2 also next to the
  pods. The barrel follows you, and it keeps firing after you have passed. One hit destroys a turret:
  50 points times the multiplier, and it counts for the combo. Like the rock, it is deadly to touch.
- **Your ship** tilts when it climbs or dives, and its engine flame flickers.
- **Combo multiplier** — every 4 kills raise the multiplier in the status bar by one, up to x5. It
  applies to everything you score, including the 1,000-point boss bonus. It ends when you lose a ship
  or go 3 seconds without a kill (it blinks for the last second); the clock stops during a boss.
- **Pickups** — shoot down every member of a formation and it leaves one behind. They come in a fixed
  order: **spread shot** (extra short-range shots that fan out), **speed**, **shield** (takes one
  hit for you) and **bonus points** (200 x the multiplier). A power you already have turns into bonus
  points. Losing a ship costs you all powers.
- **Extra ships** — one at 10,000 points, then one every 20,000.
- **Animated multicolor sprites** — two frames for every enemy, separate shots and beam, four pickups,
  and a three-stage explosion for enemies, the boss and your own ship. In `scroll.asm` each one is drawn as
  text next to its bytes.
- **Aimed fire** — every enemy shot flies straight at the place where you are when it is fired, in any
  direction. Enemies that have already passed you shoot back at you; those bullets are slower. Only
  enemies that are very close hold their fire. The boss aims its volleys and fans the same way.
- **Collisions, lives & respawn** — bullet-vs-enemy and enemy-vs-player hit detection, a life system
  with an invulnerable respawn, and a game-over reset.
- **HUD / score panel** — a static two-row status bar (score, multiplier, powers, ships left, stage, and
  the boss's health bar) held above the scrolling playfield by a **raster split**, with a BCD score and custom glyphs.
- **Three bosses** take turns, each built from four or five sprites with one weak point, the light
  green core; the armor stops normal shots. Below half health they turn red and attack harder.
  - **Claw** (stages 1, 4, 7...) — fires volleys, aimed shots and spreads, and blinks yellow before it
    charges across the screen.
  - **Vault** (stages 2, 5, 8...) — two heavy jaws cover the core. It follows you while shut, then blinks,
    stops, opens its jaws and fires a burst: that is your chance.
  - **Carrier** (stages 3, 6, 9...) — sweeps up and down and launches pairs of small ships that steer
    toward you and shoot. Shoot them down for points; the core hangs under the hull.
- **A warning you can see** — before a boss arrives, WARNING flies in and blinks in that boss's color
  (purple for the Claw, orange for the Vault, cyan for the Carrier) while its alarm sounds.
- **A proper finish** — a beaten boss blows up piece by piece, shaking the screen, and ends in one bright
  flash that fades from white to black (a single flash, never a strobe). Then **STAGE CLEAR** flies in from
  both sides and shows your bonus. The letters are painted at that moment from the small text characters
  into the sprite memory of the boss that is gone.
- **Background music** — a driving, three-voice *Dies irae* battle remix plays continuously across
  the title, gameplay, and game-over screens: pulse-wave lead and bass plus a noise/triangle drum
  kit (kick, snare, hi-hats), looping every ~25 seconds.
- **23 SID sound effects that share the chip with the music** — laser, charged beam, explosions, a glassy
  crack for the splitter, a metal clang for the shield, a different alarm for each boss and more. They all
  play on voice 3, briefly *stealing* the drum voice and handing it back on the beat, so the melody and
  bassline never stutter. Each sound has a priority: your own shots never drown an alarm. Every sound is a
  few steps in the `st*` tables of `scroll.asm` (waveform, length, pitch, slide), easy to change.

## Building & running

You need [ACME](https://sourceforge.net/projects/acme-crossass/) and
[VICE](https://vice-emu.sourceforge.io/).

```sh
cd aretype

# assemble (Commodore PRG output)
acme -f cbm -o scroll.prg scroll.asm

# run in VICE (PAL)
x64sc scroll.prg
```

The PRG includes a BASIC stub, so it auto-runs on load (or `SYS 2064`).

**Reading the code:** [`scroll-commented.asm`](scroll-commented.asm) is a line-by-line annotated copy
of `scroll.asm` — identical code (it assembles to the same binary), with every line explained.

## Technical notes

- **Target:** Commodore 64, PAL. Multicolor character mode for the scrolling playfield.
- **Display:** double-buffered screens with `$D018` flipping; color RAM shifted in step with the scroll.
- **Timing:** a stable raster-IRQ chain (`scroll_irq` → `split_irq` → multiplexer → back) does the
  per-frame scroll work, the HUD raster split, and the sprite multiplexing.
- **Memory:** everything lives in VIC bank 0 (`$0000–$3FFF`); buffers, charset, sprites, and the
  runtime data block are hand-placed to avoid the char-ROM shadow and code/buffer overlap.
  The sprite tables sit in that shadow (`$1C80`), where the processor can use them but the graphics chip
  can't; that leaves room for the later enemies' shapes at `$3480`.
- **Terrain:** every new map column moves the ceiling and floor one row toward the script's heights and
  is drawn over the stars before it scrolls in. Its limits go into a 64-entry ring that all collision
  tests read. Rock uses the two shared background colors, and color RAM (fixed per row, so it never
  has to scroll) adds the glow of pods and lamps.
- **Turrets** are part of the scrolling picture (2x2 characters), so they use none of the sprites. The
  ring marks their columns, which is how a shot finds out that it hit one.
- **Audio:** a frame-rate music player owns SID voices V1 (lead) and V2 (bass); V3 is shared —
  drums normally, stolen by the SFX sweep engine while an effect plays (the drum stream keeps
  advancing silently so the beat never drifts). Music code + note data live at `$4000`, outside
  the VIC bank, followed by the stage, formation, aiming, boss, combo, pickup and terrain code (which must end before the
  splash data at `$5800`; the build stops if it doesn't).

Built incrementally in stages (scroll → player → multiplexer → enemies → collisions → HUD → boss →
audio → charge beam → title screen & game states → high-score table → background music).

## Deep dive: keeping same-scanline sprites visible

The C64 has only **8 hardware sprites**, and at most **8 can appear on any single scanline** — that's
a hard VIC-II limit. A horizontal shooter stresses this badly: when you hold position and fire, every
bullet spawns at the same ship Y and travels along one scanline, so a stream of bullets (plus the ship
and any enemy fire crossing that line) easily piles up on a single row. Early on, bullets would simply
**vanish** under fire. Fixing it turned out to be more subtle than the 8-sprite limit suggests.

The VIC-II only has **8 hardware sprites** total — but games routinely show far more than that on
screen by *reusing* them down the frame, a trick called **multiplexing**. This game has **16 "virtual"
sprites** (player bullets, enemies, enemy bullets, and the pickup) driven by those hardware ones; that
is exactly what `sort_sprites` / `build_schedule` / `mux_irq` do — sort the virtual sprites top-to-bottom,
then hand each batch to a hardware sprite as the raster passes it. A hardware sprite drawn near the top
of the screen is free again lower down, so it can be reprogrammed to a different object further down.
(Sprite 0 stays dedicated to the player, so the multiplexer juggles the other **7** hardware sprites
across everything else — which is why the limits below are about 7, not 8.) The catch: you need time to
reprogram them, so a hardware sprite can only be reused **37 lines** further down (21 lines of sprite plus
16 lines of warning). The real limit is therefore 7 multiplexed sprites in any 37-line band.

A raster-driven multiplexer reuses those 7 hardware sprites down the screen: an interrupt fires some
lines *above* a sprite's Y position and reprograms a hardware sprite (its X/Y/colour/shape) just in time
to be drawn. The number of lines of warning is `MUX_LEAD`. The bug we fixed lived right at that
8-per-scanline ceiling: a bullet stream piled too many sprites onto one line, and the multiplexer
didn't have enough lead time to reprogram them all before the raster swept past.

**The real bug was lead time, not the 8-sprite limit.** A sprite only turns on if its Y register is
written *before* the raster reaches that line — it's a hard deadline. Reprogramming one sprite in the
interrupt costs ~100+ cycles — roughly a couple of scanlines once interrupt overhead is counted — so
setting up a full band of ~7 same-line sprites needs a dozen-plus scanlines of lead (hence
`MUX_LEAD = 16`). With the original `MUX_LEAD = 3`, there were only 3 lines of warning, so the first
2–3 sprites made the deadline and the rest missed their turn-on line and never appeared. A forced-scene
test of 7 sprites on one line confirmed it: **3 visible at `MUX_LEAD=3`, 5 at 9, all 7 at 16.** (Today's
game does a little more work per sprite, and the same test gives 1–2, 4–5 and 7.) The fix
is simply enough lead time to program the whole band before the raster arrives.

Five changes work together:

1. **`MUX_LEAD = 16`** *(the main fix)* — fire the interrupt far enough ahead to program a dense band
   of same-line sprites before the raster catches up.
2. **Beam clamp** — with a large lead, the interrupt for a sprite near the top of the playfield
   would want to fire *above* the HUD raster split — a line the raster has already passed, which
   would hang the chain for a whole frame. The first multiplexer interrupt is clamped to fire just
   ahead of wherever the beam actually is (`max(spriteY − MUX_LEAD, raster + 2)`). The price: above about
   line 86 there is less warning than 16 lines, and only 5 to 7 of 7 same-line sprites make it.
3. **Capacity guard** — a hardware sprite is reused 7 slots later in the schedule; if that reuse would
   land on a sprite still being drawn, the surplus sprite is **cleanly dropped** rather than half-drawn,
   so a band that genuinely exceeds 7 degrades gracefully instead of corrupting.
4. **Your shots give way first** — when something has to be dropped, `build_schedule` hides one of the
   player's shots rather than an enemy, a boss piece or an enemy bullet: first the side shots of a
   spread, then plain ones. Which plain shot goes
   alternates every frame. Shots also fly fast (`SHOT_SPEED`), so fewer share the line at once.
5. **Per-frame rotation** — the sort order is rotated by one each frame, so that among sprites at
   *exactly the same height* a different one can be dropped each time. This is only a partial remedy:
   another sprite higher up can cancel the rotation, and then the same sprites stay hidden. It seldom
   matters, because point 4 hides your own shots first.

The first point does the heavy lifting; the others make the edge cases (top of screen, true overflow)
behave instead of breaking. Net result: enemies, bosses and their bullets stay
solid during heavy combat, and the flicker lands on your own shots — barely noticeable against a wave,
more so against a boss, which takes four of the seven sprites in a band and leaves three for everything else. If only a
boss and its bullets are left to choose from, two bullets take turns and the boss stays solid.

**Sequel: the clamp that stalled the chain.** The original version of point 2 clamped the first
multiplexer interrupt to a *constant* line just below the split — but by the time the split handler
wrote the raster register, the beam was already a couple of lines past that constant. An interrupt armed
for a line the beam has already *passed* does not fire until the next frame: the whole sprite chain silently stalled, every multiplexed sprite stayed
parked off-screen, and the end-of-frame interrupt that ticks game logic was skipped too. Fighting
near the top of the playfield triggered this on every other frame — measured in the emulator as
**25 fps, exactly half of PAL's 50**, with all bullets and enemies blinking. The rule the fix enforces:
**never arm the raster register with a line the beam has already passed** — clamp against the live raster
position. Arming the line the beam is *on* is different: that interrupt fires at once (tested in VICE).
The multiplexer doesn't wait for it, though, and simply programs a sprite whose line has come right away.

**One more: the interrupt left behind.** When the multiplexer arms a line and the beam gets there
first, it programs that sprite straight away — but the VIC has already latched the interrupt. Left
pending, it fired as soon as the handler returned, by then as the *scroll* interrupt, in the middle of
the screen: a one-frame jolt every few seconds. The catch-up path now acknowledges that stale
interrupt before going on.

## Bonus: Dies Irae on the SID

This folder also includes [`dies-irae.asm`](dies-irae.asm) — the complete medieval *Dies irae*
plainchant rendered on the C64's SID chip, transcribed note-for-note from the manuscript and
arranged in three voices. See [`DIES-IRAE.md`](DIES-IRAE.md) for the full write-up (the chant,
the transcription process, the SID rendering, and how it was kept faithful), or just listen to
[`dies-irae.wav`](dies-irae.wav).

The game's in-game soundtrack is its battle-remix cousin: [`musical_score.asm`](musical_score.asm)
recasts the chant as driving D-minor game music (energised lead, galloping bassline, drum backbeat)
— hear it standalone in [`musical_score.wav`](musical_score.wav), or just play the game.
