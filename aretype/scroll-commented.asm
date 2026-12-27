; =====================================================================
;  R-TYPE-STYLE SHMUP  -  STAGE 2: SCROLL + PLAYER SHIP (IJKL) + BULLET (SPACE)
;  Target: Commodore 64 (PAL)   Assembler: ACME
;  Build:  acme -f cbm -o scroll.prg scroll.asm
;  Run:    x64sc scroll.prg    (auto-runs via BASIC stub, or SYS 2064)
; =====================================================================

VIC      = $d000                ; base address of VIC-II register block
RASTER   = $d012                ; VIC-II raster counter / IRQ compare register
SCROLY   = $d011                ; vertical scroll, screen height, bitmap/MCM mode
SCROLX   = $d016                ; horizontal scroll (bits0-2), 38/40-col (bit3), MCM (bit4)
VICMEM   = $d018                ; screen RAM base (top nibble) + charset base (bits1-3)
VICIRQ   = $d019                ; VIC IRQ status latch; write to acknowledge
IRQMASK  = $d01a                ; VIC IRQ enable mask (bit0 = raster IRQ enable)
BORDER   = $d020                ; border color register
BGCOL0   = $d021                ; background color 0 (main background in MCM)
BGCOL1   = $d022                ; background color 1 (char bit-pair 01): stars, light side of the rock
BGCOL2   = $d023                ; background color 2 (char bit-pair 10): ground and body of the rock

CIA1_ICR = $dc0d                ; CIA 1 interrupt control register; bit7=set/clr, bit0=timer A
CIA2_ICR = $dd0d                ; CIA 2 interrupt control register; same layout as CIA1_ICR

IRQVEC   = $0314                ; KERNAL IRQ vector (lo byte); +1 = hi byte

MUX_LEAD = 16               ; raster lead before sprite Y: must be big enough to
                            ; program a full band (~7) of same-line sprites before
                            ; the raster reaches them. Each costs ~100+ cycles (a
                            ; couple of scanlines), so a band needs a dozen-plus
                            ; lines of lead. Measured: 3 of 7 same-line sprites
                            ; appeared at LEAD=3, all 7 at 16; the late ones were
                            ; missing their turn-on line, not short of hw slots.
SPRSPAN  = 37               ; min Y gap to safely reuse a hw sprite (21 tall + MUX_LEAD)

NSLOTS   = 16               ; virtual sprites: 0-5 player shots, 6-10 enemies or boss,
                            ; 11-14 enemy bullets, 15 pickup
PICKUP_SLOT = 15
EXPLODE_FRAMES = 12             ; enemy explosion: 3 shapes, 4 frames each
EXPLODE_COLOR = 1          ; white
HITW          = 12         ; hit box half-width (pixels)
HITH          = 12         ; hit box half-height (pixels)
EBULLET_COLOR = 3          ; cyan
SHOT_SPEED    = 8          ; player shots (px/frame). Slower = more in flight = more flicker

D016_HUD      = $18        ; MCM=1, 40-col, fine=0  (HUD rows)
D016_PLAY_BASE = $10       ; MCM=1, 38-col          (| fine_x for playfield)
SPLIT_LINE    = 65         ; raster line of the row1/row2 split (tunable)
HUD_COLOR     = 1          ; HUD band color (white)
DIGIT_BASE    = 16         ; screen codes for digit 0..9 (16-25)
SCORE_PER_KILL = $10       ; 10 points per kill (BCD)

BOSS_COLOR    = 4          ; purple armor
CORE_COLOR    = 13         ; light green weak point
BOSS_ENTER_SPEED = 2            ; pixels/frame boss moves onto screen during ENTER state
BOSS_DEATH_FRAMES = 60          ; frames the boss death animation runs
BOSS_FLASH_FRAMES = 4           ; frames the boss flashes white when hurt
BS_INACTIVE = 0                 ; bossState: boss not yet spawned
BS_ENTER    = 1                 ; bossState: boss sliding onto screen from right
BS_FIGHT    = 2                 ; bossState: boss active, bobbing and firing
BS_DYING    = 3                 ; bossState: boss hit-kill animation playing
BS_CLEAR    = 4                 ; bossState: STAGE CLEAR on screen
BS_WARN     = 5                 ; bossState: WARNING on screen, the boss comes next

PLAYER_LIVES    = 3             ; starting lives
PEXPLODE_FRAMES = 24            ; frames for player explosion animation
INVULN_FRAMES   = 100           ; frames of invulnerability after respawn
PHITW           = 16            ; player vs enemy bodies: half-width (pixels)
PHITH           = 12            ; player vs enemy bodies: half-height
BHITW           = 13            ; player vs enemy bullets: half-width
BHITH           = 8             ; player vs enemy bullets: half-height
PS_ALIVE        = 0             ; playerState: ship active, accepting input
PS_EXPLODE      = 1             ; playerState: playing death explosion
PS_INVULN       = 2             ; playerState: respawned, blinking, can't be hit

GS_TITLE = 0                    ; gameState: showing animated title screen
GS_PLAY  = 1                    ; gameState: in-game play
GS_OVER  = 2                    ; gameState: showing game-over / high-score screen
GS_SCORES = 3               ; title screen, high-score page (states >= GS_OVER freeze the scroll)
OVER_FRAMES = 250          ; ~5s GAME OVER + TOP SCORES screen (one byte; FIRE skips)
ATTRACT_FRAMES = 250       ; ~5s: how long the logo (once it is complete) and the scores each stay
HS_COLOR = 3               ; cyan. Must be 0-7: 8-15 turn text into striped multicolor

; --- charge beam ---
CHARGE_THRESHOLD  = 40         ; frames held before release fires the beam
CHARGE_MAX        = 90         ; cap for chargeTimer
BEAM_COLOR        = 1          ; white (distinct from yellow-7 normal shots)
SHIP_COLOR_NORMAL = 1          ; white hull (matches SP0COL init)
SHIP_COLOR_CHARGE = 3          ; cyan  (pulses with SHIP_COLOR_NORMAL while charging)
SHIP_COLOR_READY  = 7          ; yellow (steady, charge >= threshold)

LOGO_Y      = 96              ; base raster Y of the title logo band
SLIDE_SPEED = 4               ; px/frame a title letter glides right during slide-in
HS_COUNT    = 5               ; high-score table entries

; ---- two screen buffers (both inside VIC bank 0) -----------------------
BUF_A    = $0400                ; front screen buffer A (VIC default screen page)
BUF_B    = $3800            ; moved from $0c00: program code+tables grew past $0c00 and
                            ; clobbered the row-address tables that lived inside the old BUF_B
COLORRAM = $d800                ; color RAM (fixed at $D800, cannot be relocated by VIC)
CHARSET  = $2000                ; custom charset base address (within VIC bank 0)

; $D018 values: screen ptr in top nibble (units of $0400), charset $2000
D18_A    = %00011000        ; screen $0400, charset $2000
D18_B    = %11101000        ; screen $3800 (VM=14), charset $2000 (CB=4)

; ---- zero page ---------------------------------------------------------
zp_dst   = $f9              ; 16-bit dst pointer
zp_map   = $fb              ; map pointer (next right-edge column, 25 bytes)
zp_fsrc  = $f7              ; front-buffer row src (for building back buffer)
zp_bdst  = $f5              ; back-buffer row dst

fine_x   = $02              ; fine scroll 7..0
build_row= $03              ; next screen row to build this char-step (0..24)
front_is_a = $04            ; 1 = buffer A is front, 0 = buffer B is front
frame_ready = $06           ; nonzero = a frame elapsed; cleared by main loop

; --- music player zp (ported from musical_score.asm $f0-$f9, relocated
;     clear of front_is_a ($04), frame_ready ($06), and the game's
;     zp_bdst/zp_fsrc/zp_dst/zp_map pointer block at $f5-$fe) ---
mus_lead_ptr = $07           ; $07/$08
mus_lead_cd  = $09               ; frames left on the current lead note
mus_bass_ptr = $0a           ; $0a/$0b
mus_bass_cd  = $0c               ; frames left on the current bass note
mus_drum_ptr = $0d           ; $0d/$0e
mus_drum_cd  = $0f               ; frames left on the current drum step
mus_tmp      = $10               ; scratch: note/hit value just read from a stream

ROWS_PER_FRAME = 4          ; build 4 rows/frame -> 25 rows done in ~7 frames

; =====================================================================
;  BASIC stub: 10 SYS 2064
; =====================================================================
* = $0801                       ; BASIC program start address
        !byte $0c,$08,$0a,$00,$9e,$32,$30,$36,$34,$00,$00,$00 ; BASIC line: 10 SYS 2064 + end-of-program sentinel

* = $0810                       ; machine code entry point at $0810 (= decimal 2064, the SYS target)
start                           ; boot entry: reached via BASIC SYS or a direct cold-start
        sei                     ; disable maskable IRQs while setting up interrupt system
        lda #$7f                ; $7F: bit7=0 (clear mode), bits 0-4 select all CIA interrupt sources
        sta CIA1_ICR            ; write $7F to CIA1 ICR: clears all CIA1 interrupt enables (bit7=0 means clear)
        sta CIA2_ICR            ; write $7F to CIA2 ICR: clears all CIA2 interrupt enables (prevents NMI/IRQ from CIAs)
        lda CIA1_ICR            ; read CIA1 ICR to acknowledge and drain any pending CIA1 interrupt flags
        lda CIA2_ICR            ; read CIA2 ICR to acknowledge and drain any pending CIA2 interrupt flags

        jsr show_splash          ; 3-second ARE-TYPE bitmap, before any other init

        jsr build_charset       ; construct custom multicolor charset at $2000 (digits, letters, tile glyphs)
        jsr set_colors          ; set VIC background/border colors and color RAM for playfield
        jsr sid_init            ; initialize SID chip: silence all voices, set volume
        jsr music_init           ; stream ptrs + V1/V2 music voice setup

        ; --- initial state: A is front, fill A from first 40 map columns,
        ;     and copy A->B so both buffers start identical -------------
        lda #1                  ; value 1 = buffer A is front
        sta front_is_a          ; flag buffer A as the current front (visible) buffer

        jsr fill_front_from_map     ; initial starfield fill so scrolling is ready
        jsr copy_a_to_b             ; B starts identical to A (both buffers in sync before first flip)
        jsr enter_title             ; set up logo sprites, enter GS_TITLE

        lda #7                  ; fine scroll starts at 7 = rightmost pixel of the 8-px step; counts down to 0 then coarse-flips
        sta fine_x              ; store initial fine-scroll value in zero page
        lda #2                  ; start back-buffer builds at row 2 (rows 0-1 are HUD, never rebuilt by scroll)
        sta build_row           ; store starting row index for back-buffer construction

        ; --- VIC setup: multicolor, 38-col, show buffer A ---------------
        lda #D18_A              ; D18_A = %00011000: screen $0400 (VM=1), charset $2000 (CB=4)
        sta VICMEM              ; point VIC screen to $0400 (BUF_A) and charset to $2000

        lda #%00011000              ; MCM=1, 38col=0(set later), xscroll=0
        ora #7                      ; fine = 7
        sta SCROLX              ; SCROLX: MCM on, fine X-scroll = 7 (initial fine offset)
        ; switch to 38-column to hide seam (clear bit3)
        lda SCROLX              ; read back SCROLX to preserve existing bits
        and #%11110111          ; clear bit3 to select 38-column mode (hides left/right border seam during scroll)
        sta SCROLX              ; write back: MCM=1, 38-col, fine=7

        lda #%00011011          ; SCROLY value: screen on (bit4), 25 rows (bit3), ECM=0, bitmap=0, vert scroll=3
        sta SCROLY              ; SCROLY: screen on, 25 rows, bitmap=0, ECM=0, vert scroll=3
        and #$7f                ; clear bit7 of last value (raster MSB bit; ensures IRQ compare uses $D012 only, not bit8)
        sta SCROLY              ; write back with bit7 clear (raster MSB = 0, so scroll_irq fires at line < 256)

        lda #0                  ; value 0 = black
        sta BORDER              ; black border (space aesthetic: invisible border merges with background)
        sta BGCOL0              ; black background color 0 (space/starfield background in MCM)

        ; --- raster IRQ at line 250 ------------------------------------
        lda #<scroll_irq        ; low byte of scroll_irq handler address
        sta IRQVEC              ; install scroll_irq as the KERNAL IRQ handler (low byte at $0314)
        lda #>scroll_irq        ; high byte of scroll_irq handler address
        sta IRQVEC+1            ; install scroll_irq handler (high byte at $0315)
        lda #250                ; raster line 250 = bottom of visible area, safe for per-frame work
        sta RASTER              ; set VIC raster IRQ compare to line 250
        lda #%00000001          ; bit0 = raster IRQ enable; all other VIC IRQ sources disabled
        sta IRQMASK             ; enable raster IRQ in VIC ($D01A)
        lda VICIRQ              ; read $D019 VIC IRQ status latch
        sta VICIRQ              ; acknowledge any pending VIC IRQ by writing latch back to itself (clears flags)
        cli                     ; enable IRQs: raster IRQ chain now active

main_loop                       ; main loop: idles on frame_ready flag, then dispatches per game state
        lda frame_ready         ; poll frame flag set by scroll_irq each VBI
        beq main_loop               ; wait for next frame
        lda #0                  ; value 0 = consumed
        sta frame_ready             ; consume it
        lda gameState           ; 0=GS_TITLE, 1=GS_PLAY, 2=GS_OVER
        cmp #GS_PLAY            ; are we in gameplay?
        bne ml_not_play         ; no: branch to title/over dispatch
        jsr terr_frame          ; scroll position for all rock tests of this frame
        jsr player_update       ; read input, move ship, handle fire/explosion/invuln states
        jsr spawn_enemies       ; tick spawn timer; release next wave entry when it fires
        jsr enemy_fire          ; tick enemy fire timer; launch enemy bullet when it fires
        jsr turrets             ; barrels and shots of the turrets
        jsr boss_update         ; run boss state machine: ENTER slide-in, FIGHT bob+fire, DYING flash
        jsr update_enemies      ; move active enemies left by ENEMY_SPEED; deactivate when off screen
        jsr update_enemy_bullets ; move enemy bullets left; deactivate when off screen
        jsr update_bullets      ; move player bullets right; deactivate when off screen
        jsr check_hits          ; test player bullets vs enemies/boss; score kills, trigger explosions
        jsr check_player_hit    ; test enemy bullets + enemy bodies vs player; trigger PS_EXPLODE if hit
        jsr terr_hits           ; ship and bullets against the rock
        jsr pickup_update       ; drift, blink, collect
        jsr sound_update        ; advance all active SID effects one frame (frequency sweep, envelope)
        jsr draw_hud            ; render score (BCD->digits) and lives count into HUD rows of both buffers
        jsr stage_hud           ; blink the STAGE label at a stage start
        jsr combo_hud           ; combo clock, extra ships, multiplier and power icons
        jsr sort_sprites        ; sort virtual sprite array by Y for multiplexer
        jsr build_schedule      ; populate mux IRQ trigger table from sorted virtual sprites
        jmp main_loop           ; loop forever; frame pacing is IRQ-driven via frame_ready flag
ml_not_play                     ; gameState != GS_PLAY: check for TITLE or OVER
        lda gameState               ; re-load: prior cmp may have clobbered A
        cmp #GS_TITLE           ; is it the title screen?
        bne ml_over             ; no: must be GS_OVER
        jsr title_update        ; animate logo, handle FIRE-to-start input
        jsr sound_update        ; keep music running during title
        jmp main_loop           ; back to top of main loop
ml_over                         ; gameState == GS_OVER: show high-score table, wait for FIRE or timeout
        cmp #GS_SCORES          ; title screen showing the scores?
        beq ml_scores           ; yes
        jsr over_update         ; no: GAME OVER screen
        jsr sound_update        ; keep music running during game-over screen
        jmp main_loop           ; back to top of main loop

ml_scores                       ; high-score page of the title screen
        jsr scores_update       ; prompt, fire button, page timer
        jsr sound_update        ; music goes on
        jmp main_loop           ; wait for the next frame

; start_game: per-run gameplay setup (called on TITLE->PLAY).
start_game                      ; per-run init called on TITLE->PLAY transition
        lda #0                  ; value 0
        sta tsOn                ; no ship from the title screen
        sta score               ; clear BCD score byte 0 (ones/tens)
        sta score+1             ; clear BCD score byte 1 (hundreds/thousands)
        sta score+2             ; clear BCD score byte 2 (ten-thousands/hundred-thousands)
        sta bossState           ; boss state = BS_INACTIVE (0): no boss on screen
        sta chargeTimer          ; reset charge so a leftover charge can't fire on first release
        jsr rebuild_playfield    ; sei-guarded (see helper); boot uses raw calls
        jsr init_hud_bar         ; rows 0-1 only, absolute writes — no guard needed
        jsr init_sprites        ; sprite pointers (both buffers), hardware regs, and art data
        jsr clear_actors        ; nothing left of the last game (it may have ended in STAGE CLEAR)
        lda #PLAYER_LIVES       ; starting lives constant
        sta lives               ; set lives to default at game start
        jsr stage_reset         ; stage 1: difficulty, wave countdown, HUD label
        lda #PS_ALIVE           ; playerState = 0 (alive, accepting input)
        sta playerState         ; mark player as alive at game start
        lda #60                 ; starting X low byte = 60 (left quarter of screen)
        sta player_x            ; set player X position low byte
        lda #0                  ; high bit = 0 (X < 256, no MSB bit needed)
        sta player_x_hi         ; clear 9th bit of player X
        lda #120                ; starting Y = 120 (vertically centred in play area)
        sta player_y            ; set player Y coordinate
        jsr write_player_sprite ; push starting position to VIC-II sprite 0 registers immediately
        rts                     ; return to caller (title_update after FIRE press)

; rebuild_playfield: sei-guarded map fill + A->B copy. copy_a_to_b shares
; zp_fsrc/zp_bdst with the scroll IRQ's build_back_slice — an IRQ mid-copy
; repoints the pointers and the resumed (zp),y writes walk past BUF_B's end
; into the title letter sprites at $3C00. NOT for use at boot: `start` runs
; under its own sei until init ends, and this cli would unmask IRQs early.
rebuild_playfield               ; sei-guarded map fill + A->B copy (safe during active IRQ chain)
        sei                     ; mask IRQs: prevents scroll_irq mid-copy from corrupting zp_fsrc/zp_bdst
        jsr fill_front_from_map ; fill front buffer from map, position zp_map at col 40
        jsr copy_a_to_b         ; copy front buffer to back so both start identical
        cli                     ; re-enable IRQs once both buffers are in sync
        rts                     ; return to caller

; =====================================================================
;  BOOT SPLASH: aretype.kla multicolor bitmap, shown ~3 s at power-on
;  Data lives in VIC bank 1 (colram $5800, screen $5c00, bitmap $6000)
;  so the packed bank-0 layout is untouched. Boot-only: runs under
;  start's sei with IRQs masked, so the wait polls $D012 raster wraps.
;  Exits with the screen blanked (border-only black); the rest of boot
;  rebuilds bank 0, then $D011/$D016/$D018 turn the display back on.
; =====================================================================
show_splash                     ; boot-only: called once from start, still under sei
        ; color RAM <- splash color table. Copies 4 x 256: the last 24
        ; source bytes are zero fill past the 1000-byte table and land
        ; in the unused color-RAM tail at $dbe8-$dbff.
        ldx #0                  ; X counts 0..255; four interleaved page copies per pass
ss_cram lda splash_colram,x     ; page 0 of the Koala color-RAM table (low nibbles used)
        sta $d800,x             ; color RAM page 0: cells 0-255
        lda splash_colram+$100,x ; page 1 of the table
        sta $d900,x             ; color RAM page 1: cells 256-511
        lda splash_colram+$200,x ; page 2 of the table
        sta $da00,x             ; color RAM page 2: cells 512-767
        lda splash_colram+$300,x ; page 3: only 232 real bytes, then zero fill (see above)
        sta $db00,x             ; color RAM page 3: cells 768-999 + unused tail
        inx                     ; next byte within each page
        bne ss_cram             ; wraps to 0 after 256 iterations -> all 4 pages copied

        lda splash_bg            ; Koala background byte (shared bit-pair 00 color)
        sta BGCOL0              ; $d021: bitmap background color
        lda #0                  ; black
        sta BORDER              ; $d020: black border frames the splash

        lda $dd00                ; CIA2 port A: bits 0-1 select the VIC's 16K bank (inverted)
        and #%11111100          ; clear the bank bits...
        ora #%00000010          ; ...and select %10 = bank 1 ($4000-$7fff)
        sta $dd00               ; VIC now fetches all video data from bank 1
        lda #$78                 ; screen $5c00 (7<<4) + bitmap second half -> $6000
        sta VICMEM              ; $d018: bitmap screen RAM / bitmap base within the bank
        lda #%00111011           ; bit5 BMM=1 bitmap mode, bit4 DEN=1 screen on, bit3 25 rows, yscroll=3
        sta SCROLY              ; $d011: turn the bitmap display on
        lda #%00011000           ; bit4 MCM=1 multicolor, bit3 40 columns, xscroll=0
        sta SCROLX              ; $d016: multicolor bitmap = Koala's 160x200 double-wide pixels

        ldx #150                 ; 150 PAL frames = 3.0 s (PAL = 50 frames/s)
ss_wait lda #251                 ; line 251 is unique per frame ($d012 re-values
ss_w1   cmp RASTER               ; for lines 256+ stop at 55)
        bne ss_w1               ; spin until the raster reaches line 251...
ss_w2   cmp RASTER              ; ...then spin until it moves off the line,
        beq ss_w2               ; so one pass of the loop = exactly one frame
        dex                     ; count down the 150 frames
        bne ss_wait             ; keep holding the splash until X hits 0

        lda #%00001011           ; text mode again but screen OFF: black out the
        sta SCROLY               ; transition while boot rebuilds bank 0
        lda $dd00                ; back to VIC bank 0
        ora #%00000011          ; bank bits %11 = bank 0 ($0000-$3fff, the game's bank)
        sta $dd00               ; VIC fetches from bank 0 again (screen still blanked)
        rts                     ; fall back into start; init turns the display on later

; =====================================================================
;  TITLE ROUTINES
; =====================================================================

; enter_title: set up the 8 logo sprites and enter GS_TITLE.
enter_title                     ; called from start (boot) and from over_update (attract loop)
        jsr rebuild_playfield    ; wipe the frozen GAME OVER table; fresh starfield
        jsr terr_title          ; rocks along the bottom
title_show                      ; same, but keep the starfield (coming from the score page)
        jsr cl_letters          ; A, R, E may have been used for a bonus
        lda #0                  ; value 0
        sta tsOn                ; no ship yet
        sta titleFrame          ; reset frame counter so animations restart from frame 0
        sta titlePhase           ; 0 = slide-in entrance
        ; clear stale mux schedule (Amendment C: stale schedule clobbers logo sprites)
        sta schCount            ; clear mux schedule count for bank 0 (no gameplay sprites queued)
        sta schCount+1          ; clear mux schedule count for bank 1
        ; sprite pointers: sprites 0-7 -> logo letter blocks, both buffers
        ldx #7                  ; 8 logo sprites (indices 7 down to 0)
et_ptr  lda logoPtrs,x         ; load sprite block pointer for logo letter X
        sta BUF_A+$3f8,x       ; write sprite pointer into BUF_A sprite pointer area ($07F8+X)
        sta BUF_B+$3f8,x       ; write same pointer into BUF_B sprite pointer area (keep buffers in sync)
        dex                     ; next logo letter
        bpl et_ptr              ; loop until all 8 letters programmed (X wraps negative after 0)
        ; all hires (not multicolor), Y-expanded, no X-expand, sprites in front
        lda #0                  ; value 0
        sta SPMC                ; $D01C: all sprites hires (not multicolor) — logo uses 1-bit art
        sta XXPAND              ; $D01D: no X-expansion — logo sprites are normal width
        sta $d010                ; MSB clear (all sprites X < 256)
        sta SPBGPR               ; sprites in front of background
        lda #%11111111          ; all 8 bits set
        sta YXPAND              ; $D017: Y-expand all 8 sprites (double height: 21->42px) for bold logo
        ; seed slide-in: all letters at X=0, hidden behind the left border;
        ; they enter one at a time (slideIdx counts 7 -> 0, last E first)
        ldx #7                  ; start seed loop at letter index 7 (rightmost letter E)
        stx slideIdx            ; slideIdx = 7: letter 7 (E, rightmost) starts sliding first
        lda #TS_FIRST           ; the ship comes a little later
        sta tsWait              ; store
et_seed lda #0                  ; all letters start at X=0 (hidden behind the left border)
        sta logoCurX,x          ; set current X for letter X to 0 (off-screen left)
        dex                     ; next letter
        bpl et_seed             ; loop until all 8 letters seeded
        ; clear HUD rows 0-1 in both buffers so title shows only the prompt
        jsr clear_hud_rows      ; blank HUD rows 0-1 in both buffers
        lda #0                  ; value 0 = black
        sta BORDER               ; ensure border is always black on title entry
        ; put the letters behind the border now: old X positions would show for a frame
        ldx #14                 ; X register of sprite 7
        lda #0                  ; behind the left border
et_x    sta VIC,x               ; sprite X register
        dex                     ; registers are
        dex                     ; two apart
        bpl et_x                ; all eight sprites
        lda #%11111111          ; all eight sprites
        sta SPENA               ; logo on
        lda #ATTRACT_FRAMES     ; how long the finished logo stays
        sta attractTimer        ; title_update counts it down
        jsr draw_title_hud      ; prompt back at once, no blink
        lda #GS_TITLE           ; gameState value 0 = title screen
        sta gameState           ; enter title state: main loop will now call title_update each frame
        rts                     ; return to caller (start at boot, or over_update at attract cycle)

; title_update: per-frame TITLE logic (sprite placement + prompt + start input).
title_update                    ; called once per frame by main loop while gameState = GS_TITLE
        inc titleFrame          ; advance frame counter (drives sine bob, rainbow roll, blink, slide-in)
        ; --- sequential slide-in: one letter at a time, last (E) first ---
        ; letter slideIdx glides from X=0 (behind the left border) to its
        ; home; on arrival the next letter to the left takes its turn.
        ; letters not yet started sit at X=0, hidden by the border.
        lda titlePhase          ; 0=slide-in, 1=all letters home (steady)
        bne tu_hold             ; logo complete: only the timer is left
        ldx slideIdx            ; X = index of the letter currently sliding in
        lda logoCurX,x          ; current X pixel position of the active sliding letter
        clc                     ; clear carry for addition
        adc #SLIDE_SPEED        ; advance position by SLIDE_SPEED pixels this frame
        cmp logoHomeX,x         ; has this letter reached its home position?
        bcc tu_sl_store          ; still short of home
        lda logoHomeX,x          ; arrived: clamp to home...
        sta logoCurX,x          ; lock letter at its home X (no overshoot)
        dec slideIdx             ; ...and start the letter to the left
        bpl tu_pos_setup        ; slideIdx still >= 0: another letter to animate
        lda #1                   ; letter 0 (A) arrived: entrance done
        sta titlePhase          ; switch to steady phase (1): all letters home, no more sliding
        bne tu_pos_setup        ; A=1: always taken — fall through impossible
tu_hold                         ; logo is complete
        dec attractTimer        ; time for the other page?
        bne tu_pos_setup        ; not yet
        jmp scores_show         ; show the high scores (returns for us)
tu_sl_store                     ; letter still en route: save updated X and fall into position setup
        sta logoCurX,x          ; store updated sliding X for the active letter
tu_pos_setup                    ; place all 8 logo sprites each frame (whether sliding or steady)
        ; --- precompute logoShift = titleFrame >> 2 (rainbow roll speed) ---
        jsr title_ship          ; first of all: sprite 0 back to its letter, ship one step on
        lda titleFrame          ; load frame counter
        lsr                     ; divide by 2
        lsr                     ; divide by 4: slow the rainbow roll to one color step per 4 frames
        sta logoShift           ; store shift amount for rainbow palette lookup
        ; --- write sprite registers each frame ---
        ldx #7                  ; process 8 letters: X counts 7 down to 0
tu_pos  txa                     ; A = letter index (0-7)
        asl                     ; A = X*2 (each hw sprite uses 2 position registers: Xreg at even, Yreg at odd)
        tay                      ; Y = 2*x (VIC sprite register offset)
        lda logoCurX,x          ; current X pixel for this letter (home or mid-slide)
        sta VIC,y                ; $D000 + 2x  (X low byte)
        ; --- sine bob Y: LOGO_Y + sineTable[(titleFrame + X*8) & 63] ---
        txa                     ; A = letter index X
        asl                     ; *2
        asl                     ; *4
        asl                      ; A = X*8
        clc                     ; clear carry for addition
        adc titleFrame          ; phase-shift each letter by 8 frames so they bob at different heights
        and #%00111111           ; index = (titleFrame + X*8) & 63
        stx tmpSlot             ; save letter index X (A is about to be clobbered by sine table lookup)
        tax                     ; X = sine table index
        lda sineTable,x         ; signed byte offset from sineTable (range -8..+7); negative entries wrap correctly
        ldx tmpSlot              ; restore X = letter index
        clc                     ; clear carry for addition
        adc #LOGO_Y              ; unsigned add; negative entries wrap correctly
        sta VIC+1,y              ; Y register (Y still = 2*x)
        ; --- rainbow color: logoPalette[(logoShift + X) & 7] ---
        txa                     ; A = letter index X
        clc                     ; clear carry for addition
        adc logoShift           ; add rolling offset so colors cycle each 4 frames
        and #7                  ; wrap to palette range 0-7
        stx tmpSlot             ; save letter index X (about to be clobbered by palette lookup)
        tax                     ; X = palette index
        lda logoPalette,x       ; load rainbow color value for this letter
        ldx tmpSlot              ; restore X = letter index
        sta SP0COL,x            ; $D027+X: write color to hardware sprite X color register
        ; --- pulse: every 32 frames, 4-frame white flash overrides rainbow ---
        lda titleFrame          ; load frame counter
        and #%00011111          ; mask to 5-bit cycle (repeats every 32 frames)
        cmp #4                  ; first 4 frames of each 32-frame cycle trigger the white flash
        bcs tu_nopulse          ; >= 4: not in flash window, keep rainbow color
        lda #1                  ; color 1 = white: overrides rainbow for the brief pulse
        sta SP0COL,x            ; $D027+X: force sprite X to white for the pulse flash
tu_nopulse                      ; pulse window done; continue to next letter
        dex                     ; next letter (counting down)
        bpl tu_pos              ; loop while X >= 0 (letters 7 down to 0)
tu_prompt                       ; the score page joins in here
        jsr draw_title_hud      ; blink "PRESS FIRE TO START" in the HUD band
        ; --- scan the Space row ourselves (player_update doesn't run in TITLE) ---
        lda #$7f                ; $7F: select CIA port A row 7 (space bar row)
        sta $dc00                ; select CIA port A row $7f (space key row)
        lda $dc01               ; read CIA port B: column bits for the selected row (0=pressed)
        sta keyrow7             ; cache key row 7 (space bar); also read by update_bullets in PLAY
        ; --- FIRE (space) edge detect -> start game ---
        and #%00010000           ; bit4: 0 = pressed, 1 = not pressed (active-low)
        bne tu_nofire            ; bit set = NOT pressed
        lda prevSpace           ; check if space was already down last frame
        bne tu_held              ; was already down last frame -> no new edge
        ; rising edge: space freshly pressed -> start the game
        lda #1                  ; value 1 = held
        sta prevSpace            ; carry "down" into PLAY so no stray first shot
        jsr start_game          ; initialize all game state for a new run
        lda #GS_PLAY            ; gameState value 1 = playing
        sta gameState           ; switch main loop dispatch to gameplay path
        rts                     ; return; main loop will call player_update next frame
tu_held                         ; space held (not a new press): debounce, don't re-trigger start
        lda #1                  ; value 1 = still held
        sta prevSpace           ; update hold state
        rts                     ; return without starting game
tu_nofire                       ; space not pressed: clear hold state
        lda #0                  ; value 0 = released
        sta prevSpace           ; clear hold state so next press is detected as a fresh edge
        rts                     ; return

; scores_show: switch the title screen to the high-score page. The starfield
; freezes (the table is part of the scrolling picture). scores_update: one
; frame of that page; when its time is up, erase the table and show the logo.
scores_show                     ; from title_update
        lda #GS_SCORES           ; first: the scroll IRQ must not move the table
        sta gameState           ; freezes the starfield
        lda #0                  ; no sprites
        sta SPENA               ; logo off
        lda #ATTRACT_FRAMES     ; how long the page stays
        sta attractTimer        ; count it down
        jmp draw_score_table    ; draw it (returns for us)
scores_update                   ; once per frame
        inc titleFrame          ; blink clock of the prompt
        dec attractTimer        ; time for the logo again?
        bne tu_prompt           ; no: prompt and fire button, as on the title
        jsr erase_score_table   ; clean sky again
        jmp title_show          ; slide the logo in (returns for us)

; draw_title_hud: blink "PRESS FIRE TO START" in the static HUD band.
; label_press terminates with $ff (interior spaces are screen code 0 = blank tile).
draw_title_hud                  ; called each frame from title_update
        ; --- write chars to both screen buffers, row 1 col 10 ---
        ldx #0                  ; X = character index within label
dth_txt lda label_press,x       ; load next character code from "PRESS FIRE TO START" string
        cmp #$ff                ; $FF = string terminator
        beq dth_done            ; terminator reached: all chars written
        sta BUF_A+40+10,x       ; write char to front buffer: row 1 (offset 40), col 10+
        sta BUF_B+40+10,x       ; write same char to back buffer (kept in sync so it shows in either flip state)
        inx                     ; advance to next character
        bne dth_txt             ; loop (X never reaches 0 before $FF terminator)
dth_done                        ; all text chars written; now set color
        ; --- determine blink color and stash in scratch ---
        ; blink on when titleFrame bit5 = 0, dim when bit5 = 1
        lda titleFrame          ; load frame counter for blink timing
        and #%00100000          ; test bit 5: toggles every 32 frames (~1.5 Hz blink at 50fps)
        beq dth_on               ; bit5 = 0 -> bright
        lda #6                   ; bit5 = 1 -> dim
        jmp dth_savecolor       ; use dim color (6 = dark blue)
dth_on  lda #HUD_COLOR          ; bit5 = 0: use HUD_COLOR (white = 1, bright phase)
dth_savecolor                   ; A holds the blink color (white or dim blue)
        sta dth_col_val          ; save color; reload per-iteration below
        ; --- write color to color RAM for each label char ---
        ldx #0                  ; X = character index for color RAM pass
dth_cl  lda label_press,x       ; read char to detect terminator ($FF)
        cmp #$ff                ; end of string?
        beq dth_cret            ; yes: done writing color
        lda dth_col_val          ; reload color (A was clobbered by label read)
        sta COLORRAM+40+10,x    ; write blink color to color RAM: row 1 col 10+X
        inx                     ; next character
        bne dth_cl              ; loop
dth_cret                        ; color RAM updated
        rts                     ; return
dth_col_val !byte 0              ; scratch: blink color for color-RAM pass (reused by draw_over_hud)
; =====================================================================
;  GAME OVER STATE ROUTINES
; =====================================================================

; over_update: per-frame GS_OVER logic — blink GAME OVER text, then
; return to title after OVER_FRAMES frames.
over_update                     ; per-frame GS_OVER driver: blink text, handle FIRE, count to title
        inc titleFrame           ; reuse titleFrame for blink cadence (drives draw_over_hud flash)
        ; border flash countdown (player_update doesn't run in OVER; without
        ; this the red border sticks and exposes the 40/38-col band offsets)
        lda flashTimer           ; border-flash countdown: non-zero = death flash still pending
        beq ou_noflash           ; zero = flash expired, skip border work
        dec flashTimer           ; tick the flash countdown down one frame
        bne ou_noflash           ; still counting: leave border color unchanged
        lda #0                   ; timer just hit zero: prepare black (color 0)
        sta BORDER               ; $D020: restore border to black when flash expires
ou_noflash                       ; border flash handled; proceed to FIRE key check
        ; --- FIRE skips to the title (after a short lockout) ---
        lda overTimer            ; load frames-remaining counter for GAME OVER display
        cmp #OVER_FRAMES-30      ; first ~0.6 s (30 frames at 50 Hz): ignore fire
        bcs ou_nofire            ; first ~0.6s: ignore fire (death mash guard)
        lda #$7f                 ; %01111111: assert row 7 (PA7 low) — space bar row
        sta $dc00                ; select the space key row (CIA port A)
        lda $dc01                ; read CIA1 port B: column bits for row 7 (0=pressed)
        sta keyrow7              ; cache row 7 (shared with update_bullets fire read)
        and #%00010000           ; bit4: 0 = pressed (active low)
        bne ou_spup              ; bit set = space NOT pressed this frame
        lda prevSpace            ; space is pressed: was it already held last frame?
        bne ou_nofire            ; held, not a fresh press
        lda #1                   ; new press: latch it to block re-edge on continued hold
        sta prevSpace            ; consume the press (title won't re-edge on it)
        jsr enter_title          ; fresh FIRE press: skip straight to title
        rts                      ; enter_title set up new state; we're done here
ou_spup                          ; space released this frame: clear hold latch
        lda #0                   ; prepare zero
        sta prevSpace            ; reset hold latch so next press registers as fresh
ou_nofire                        ; fire-key check done; run per-frame over duties
        lda overTimer            ; first OVER frame: wipe the HUD band here —
        cmp #OVER_FRAMES         ; on the death frame itself draw_hud still ran
        bne ou_noclear           ; after pu_gameover and re-stamped the digits
        jsr clear_hud_rows       ; first frame only: blank HUD band before score table
        jsr draw_score_table     ; stamp TOP SCORES + 5 entries onto frozen playfield (once)
ou_noclear                       ; every frame: refresh GAME OVER blink + new-rank flash
        jsr draw_over_hud        ; blink "GAME OVER" text in HUD row 1 (color via titleFrame)
        jsr hs_flash             ; flash the newly-inserted score row yellow/white (no-op if no new rank)
        dec overTimer            ; count down the GAME OVER display duration
        bne ou_ret               ; still time remaining: return
        jsr enter_title          ; timer expired: back to animated title
ou_ret  rts                      ; return to main loop

; draw_over_hud: stamp flashing "GAME OVER" in HUD row 1 starting at col 16.
; Blinks on titleFrame bit 4: red (color 2) when bit=0, off (color 0) when bit=1.
; Uses $ff-terminated label_gameover; reuses dth_col_val scratch byte.
draw_over_hud                    ; write and blink-color "GAME OVER" text in HUD row 1
        ; --- write chars to both screen buffers, row 1 col 16 ---
        ldx #0                   ; X = character index into label_gameover string
doh_txt lda label_gameover,x     ; load next GAME OVER char code ($ff = end sentinel)
        cmp #$ff                 ; end-of-string sentinel?
        beq doh_done             ; yes: all chars written, proceed to color pass
        sta BUF_A+40+16,x        ; write char to front buffer row 1 (offset 40) col 16+X
        sta BUF_B+40+16,x        ; mirror to back buffer (HUD synced across flip)
        inx                      ; advance character index
        bne doh_txt              ; loop (string < 256 chars; X never wraps in practice)
doh_done                         ; chars written; determine blink-phase color
        ; --- determine blink color ---
        lda titleFrame           ; frame counter incremented each over_update call
        and #%00010000           ; bit 4: toggles every 16 frames -> ~1.6 Hz blink at 50 fps
        beq doh_on               ; bit clear = "on" phase: show text in red
        lda #0                   ; bit set = "off" phase: black (hide text between blinks)
        jmp doh_col              ; go write the chosen color to COLORRAM
doh_on  lda #2                   ; red: VIC-II color 2 (game-over accent)
doh_col sta dth_col_val          ; stash resolved blink color for the COLORRAM write pass
        ; --- write color to color RAM ---
        ldx #0                   ; X = character index for color write pass
doh_cl  lda label_gameover,x     ; reload char code to count characters (same string as text pass)
        cmp #$ff                 ; end of string?
        beq doh_cret             ; yes: color write done
        lda dth_col_val          ; load resolved blink color (red or black)
        sta COLORRAM+40+16,x     ; write color to matching COLORRAM cell (row 1 col 16+X)
        inx                      ; advance to next cell
        bne doh_cl               ; loop over all GAME OVER chars
doh_cret                         ; color pass complete
        rts                      ; return

; draw_score_table: stamp TOP SCORES + 5 entries onto the frozen playfield
; (both buffers + color RAM). Called once, on the first over_update frame.
; Uses zp_dst (main-line only) — never zp_fsrc/zp_bdst (IRQ-shared).
draw_score_table                 ; one-shot: write heading + 5 high-score rows to frozen playfield
        jsr terr_box            ; no rock behind the table
        lda #HS_COLOR           ; plain, readable text
        sta hsColor             ; hs_put uses it
        ; --- heading: "TOP SCORES" white at row 8 col 15 ---
        ldx #0                   ; X = char index into label_topscores
dst_head                         ; heading write loop: text + color to both buffers
        lda label_topscores,x    ; load next char of "TOP SCORES" label ($ff = end sentinel)
        cmp #$ff                 ; sentinel?
        beq dst_entries          ; yes: heading done, move to entry rows
        sta BUF_A+HS_HEAD_OFF,x  ; write char to front buffer at heading row/col offset
        sta BUF_B+HS_HEAD_OFF,x  ; mirror to back buffer (playfield frozen; keep both clean)
        lda #1                   ; white
        sta COLORRAM+HS_HEAD_OFF,x ; heading color in color RAM
        inx                      ; next character
        bne dst_head             ; loop (sentinel stops iteration before X wraps)
dst_entries                      ; begin writing 5 score entry rows below the heading
        ; --- 5 entry rows: "<rank>  <6 digits>" in HS_COLOR ---
        lda #0                   ; start at entry 0 (rank 1)
        sta hsEntry              ; hsEntry: current entry index (0..HS_COUNT-1)
dst_row                          ; outer loop: one pass per score entry row
        ldx hsEntry              ; X = current entry index
        lda hs_row_lo,x          ; low byte of this entry's BUF_A row base address
        sta zp_dst               ; set ZP pointer low: hs_put uses (zp_dst),Y for all three pages
        lda hs_row_hi,x          ; high byte of this entry's BUF_A row base address
        sta zp_dst+1             ; set ZP pointer high (points into BUF_A page for this row)
        ; rank digit (1..5) at col 0 of the row
        txa                      ; A = entry index (0..4)
        clc                      ; clear carry before add
        adc #DIGIT_BASE+1        ; DIGIT_BASE=16; +1+index gives screen code for '1'..'5'
        ldy #0                   ; column 0: rank digit
        jsr hs_put               ; write char to col 0 of both buffers + color RAM
        ; two blank cols (screen code 0)
        lda #0                   ; blank tile (screen code 0 = empty cell in custom charset)
        ldy #1                   ; column 1: blank separator
        jsr hs_put               ; write blank at col 1
        lda #0                   ; blank
        ldy #2                   ; column 2: blank separator
        jsr hs_put               ; write blank at col 2
        ; six score digits: hiScores entry bytes hi,mid,lo -> cols 3..8
        lda hsEntry              ; reload entry index to compute byte offset into hiScores
        asl                      ; entry * 2
        clc                      ; clear carry before add
        adc hsEntry              ; A = entry * 3 (three BCD bytes per score: hi, mid, lo)
        tax                      ; X = byte offset of this entry in the hiScores array
        lda hiScores+2,x         ; high BCD byte -> digit cols 3,4
        jsr dh_split             ; split into two digit codes: hundred-thousands + ten-thousands
        lda dhHi                 ; char code for the leftmost digit (hundred-thousands)
        ldy #3                   ; column 3
        jsr hs_put               ; write digit to col 3
        lda dhLo                 ; char code for the ten-thousands digit
        ldy #4                   ; column 4
        jsr hs_put               ; write digit to col 4
        lda hsEntry              ; recompute entry*3 — deliberate: no reliance on X surviving the jsrs
        asl                      ; entry * 2
        clc                      ; clear carry
        adc hsEntry              ; entry * 3
        tax                      ; X = byte offset
        lda hiScores+1,x         ; mid byte -> cols 5,6
        jsr dh_split             ; split into thousands + hundreds digit codes
        lda dhHi                 ; char code for the thousands digit
        ldy #5                   ; column 5
        jsr hs_put               ; write the thousands digit
        lda dhLo                 ; char code for the hundreds digit
        ldy #6                   ; column 6
        jsr hs_put               ; write the hundreds digit
        lda hsEntry              ; recompute entry*3 again (same no-assumptions discipline)
        asl                      ; entry * 2
        clc                      ; clear carry
        adc hsEntry              ; entry * 3
        tax                      ; X = byte offset
        lda hiScores+0,x         ; low byte -> cols 7,8
        jsr dh_split             ; split into tens + ones digit codes
        lda dhHi                 ; char code for the tens digit
        ldy #7                   ; column 7
        jsr hs_put               ; write the tens digit
        lda dhLo                 ; char code for the ones digit (rightmost)
        ldy #8                   ; column 8
        jsr hs_put               ; write the ones digit
        inc hsEntry              ; advance to next score entry
        lda hsEntry              ; reload updated entry index
        cmp #HS_COUNT            ; all HS_COUNT (5) entries written?
        beq dst_done             ; branch-range trampoline: bne dst_row was >127 bytes back
        jmp dst_row              ; not done: jmp because bne would exceed short-branch range
dst_done                         ; all 5 score rows written to both buffers and color RAM
        rts                      ; return

; hs_put: write char A at column Y of the current entry row (zp_dst holds
; the row's BUF_A address). Writes to BUF_A, BUF_B (+$34 page), and
; COLORRAM (+$D4 page, color hsColor). Preserves Y; restores zp_dst
; to the BUF_A page.
hs_put                           ; write char A at col Y to BUF_A, BUF_B, and COLORRAM
        sta hsChar               ; save char code (A destroyed by page arithmetic below)
        lda zp_dst+1             ; load BUF_A page high byte for this row
        sta hsHi                 ; stash high byte for restoration after two page adjustments
        lda hsChar               ; reload char code
        sta (zp_dst),y           ; BUF_A: write char at column Y of current row
        lda hsHi                 ; recover BUF_A high byte
        clc                      ; clear carry before add
        adc #$34                 ; BUF_B is $3400 above BUF_A in memory ($3800 - $0400 = $3400)
        sta zp_dst+1             ; redirect zp_dst to BUF_B page for this row
        lda hsChar               ; reload char
        sta (zp_dst),y           ; BUF_B: write same char at column Y
        lda hsHi                 ; recover BUF_A high byte again
        clc                      ; clear carry
        adc #$d4                 ; COLORRAM is $D400 above BUF_A ($D800 - $0400 = $D400)
        sta zp_dst+1             ; redirect zp_dst to COLORRAM page for this row
        lda hsColor             ; text color, or the sky color when erasing
        sta (zp_dst),y           ; COLORRAM: write color at column Y
        lda hsHi                 ; recover original BUF_A high byte
        sta zp_dst+1             ; restore zp_dst to BUF_A page (caller may loop with same pointer)
        rts                      ; return

; erase_score_table: blank the heading and the 5 entries in both buffers.
erase_score_table               ; leaves empty sky
        lda #<(BUF_A+HS_HEAD_OFF); first cell of the heading
        sta zp_dst              ; low byte
        lda #>(BUF_A+HS_HEAD_OFF); high byte
        sta zp_dst+1            ; pointer is set
        ldx #HS_COUNT+1         ; heading + entries, every second row
est_row txa                     ; X counts down
        asl                     ; every other row
        eor #255                ; negative
        sec                     ; (two's complement)
        adc #20                 ; row = 20 - 2*X
        tay                     ; index
        lda floor_color_tbl,y   ; color of that row
        sta hsColor             ; for hs_put
        ldy #9                  ; 10 columns
est_col lda #0                  ; blank tile
        jsr hs_put              ; both buffers + color
        dey                     ; next cell
        bpl est_col             ; until the row is done
        lda zp_dst              ; row address
        clc                     ; clear carry for add
        adc #80                 ; two rows down
        sta zp_dst              ; low byte
        bcc est_nc              ; no carry
        inc zp_dst+1            ; into the high byte
est_nc  dex                     ; next row
        bne est_row             ; until all are blank
        rts                     ; done

; hs_flash: flash the newly-inserted row's color cells (yellow/white) on
; titleFrame bit 3. No-op when the run didn't place (newRank = $ff).
hs_flash                         ; flash color cells of the new-rank score row (yellow/white blink)
        ldx newRank              ; X = rank slot that just placed (0..4), or $ff = didn't place
        cpx #HS_COUNT            ; $ff (or >= HS_COUNT=5): sentinel meaning no new placement
        bcs hf_ret               ; no placement this run: skip flash entirely
        lda hs_row_lo,x          ; low byte of the placed row's BUF_A address
        sta zp_dst               ; set ZP pointer low
        lda hs_row_hi,x          ; high byte of placed row's BUF_A address
        clc                      ; clear carry
        adc #$d4                 ; offset to COLORRAM page ($D800 - $0400 = $D400 above BUF_A)
        sta zp_dst+1             ; zp_dst -> COLORRAM row for the newly-placed entry
        lda titleFrame           ; per-frame counter driven by over_update inc each frame
        and #%00001000           ; bit 3: toggles every 8 frames -> ~3 Hz flash at 50 fps
        beq hf_white             ; bit clear = white phase
        lda #7                   ; yellow (VIC-II color 7): alternates with white for attention
        bne hf_paint             ; branch always (yellow != 0) — go write color
hf_white                         ; white phase of the flash cycle
        lda #1                   ; white (VIC-II color 1)
hf_paint                         ; A = flash color for this frame (yellow or white)
        ldy #8                   ; 9 cells: rank digit + 2 blanks + 6 score digits = cols 0..8
hf_loop                          ; write flash color to every cell of the placed row
        sta (zp_dst),y           ; write to COLORRAM cell Y of the new-rank row
        dey                      ; step to next lower column index
        bpl hf_loop              ; loop while Y >= 0 (writes cols 8 down to 0 inclusive)
hf_ret  rts                      ; return (either after flash or from no-placement early exit)

; =====================================================================
;  RASTER IRQ CHAIN
;  scroll_irq: bottom-of-frame work (scroll + frame flag) + arm mux chain
;  mux_irq:    programs hw sprites 1-7 round-robin, chains on raster
; =====================================================================

; --- bottom-of-frame IRQ: scroll work, set HUD $D016, arm split_irq ---
scroll_irq                       ; raster IRQ at line 250: per-frame scroll work + chain hand-off
        lda VICIRQ               ; read $D019: VIC-II IRQ status latch (which IRQ fired)
        sta VICIRQ               ; write latch back: clears raster flag — acknowledges the IRQ
        jsr fx_irq              ; shake and flash
        lda gameState            ; GS_OVER, GS_SCORES: freeze — no fine scroll,
        cmp #GS_OVER             ; no row rebuild, no flip. frame_ready and the
        bcs scr_frozen           ; IRQ chain still run so over_update keeps ticking.
        jsr scroll_step          ; GS_PLAY/TITLE: advance fine-x; every 8 steps flip buffers
scr_frozen                       ; join: GS_OVER skips scroll_step; both paths continue here
        inc frame_ready          ; tell main loop a frame has elapsed (poll flag in main_loop)
        ; HUD region (top of next frame): 40-col, no fine scroll
        lda #D016_HUD            ; MCM=1, 40-col, fine=0: correct $D016 for the static HUD rows
        sta SCROLX               ; write to $D016: VIC-II uses 40-col at start of next frame
        ; arm the split IRQ at the HUD/playfield boundary
        lda #<split_irq          ; low byte of split_irq handler address
        sta IRQVEC               ; set KERNAL IRQ vector low byte ($0314) to split_irq
        lda #>split_irq          ; high byte of split_irq handler address
        sta IRQVEC+1             ; set KERNAL IRQ vector high byte ($0315) to split_irq
        lda #SPLIT_LINE          ; scanline 65: where HUD ends and scrolling playfield begins
        sta RASTER               ; arm VIC-II to fire next raster IRQ at the HUD/playfield boundary
        pla                      ; restore Y (IRQ entry pushed Y; pulled in reverse order)
        tay                      ; Y register restored
        pla                      ; restore X from IRQ stack frame
        tax                      ; X register restored
        pla                      ; restore A from IRQ stack frame
        rti                      ; return; split_irq will fire at raster SPLIT_LINE (65)

; --- split IRQ: switch to playfield scroll mode, then arm the mux chain ---
split_irq                        ; raster IRQ at SPLIT_LINE=65: switch to scroll mode, arm mux
        lda VICIRQ               ; read $D019: acknowledge raster IRQ at the HUD/playfield split
        sta VICIRQ               ; write back to clear latch (must do or IRQ re-fires immediately)
        ; playfield region below the split: 38-col + fine scroll
        lda #D016_PLAY_BASE      ; $D016 base: MCM=1, 38-col — base mask for scrolling playfield
        ora fine_x               ; OR in current fine-scroll offset (0-7 pixels) from zero page
        sta SCROLX               ; write to $D016: VIC-II switches to 38-col scrolling mode below HUD
        ; arm next: mux chain (if sprites) else scroll_irq@250
        ; Amendment B: only park mux sprites during GS_PLAY; in TITLE the logo
        ; sprites are written directly each frame and must not be clobbered.
        lda gameState            ; load current game state to decide whether to park sprites
        cmp #GS_PLAY             ; only park hw sprites during GS_PLAY (not title or game-over)
        bne sp_nopark            ; TITLE/OVER: logo sprites are direct-written — leave them alone
        jsr park_mux_sprites     ; GS_PLAY: move hw sprites 1-7 to Y=$F8 before mux reprograms them
sp_nopark                        ; join: park gating done; set up mux schedule pointers
        lda #1                   ; hw sprite 1 is the first mux slot (slot 0 = player, reserved)
        sta muxHW                ; muxHW: which hw sprite slot (1-7) is programmed next
        ldx #0                   ; default: front bank 0 starts at schedule array index 0
        lda schFront             ; which double-buffer bank (0 or 1) is the live front schedule?
        beq sp_base0             ; front==0: base index stays 0
        ldx #NSLOTS             ; second half of the schedule arrays
sp_base0                         ; X = base index of the live front schedule bank
        stx muxIdx               ; muxIdx = first schedule entry to program this frame
        ldy schFront             ; index into schCount by bank (0 or 1)
        txa                      ; A = base index of this bank
        clc                      ; clear carry before add
        adc schCount,y           ; add active-sprite count for this bank
        sta muxEnd               ; muxEnd = one-past-last valid entry (end sentinel for mux_irq)
        lda muxEnd               ; re-read sentinel
        cmp muxIdx               ; equal -> count was 0 -> no virtual sprites this frame
        beq sp_nosprites         ; nothing to display: skip mux chain entirely
        lda #<mux_irq            ; low byte of mux_irq handler address
        sta IRQVEC               ; redirect IRQ vector to mux_irq (low byte)
        lda #>mux_irq            ; high byte of mux_irq handler address
        sta IRQVEC+1             ; redirect IRQ vector to mux_irq (high byte)
        ldx muxIdx               ; X = first schedule entry index
        lda schY,x               ; Y screen position of the first sprite to program this frame
        sec                      ; set carry for subtraction
        sbc #MUX_LEAD            ; fire IRQ MUX_LEAD=16 lines BEFORE sprite Y: allows programming time
        sta spArm               ; desired arm line = schY - lead. The beam is
        lda RASTER              ; already ~2 lines past the split by now, so
        clc                     ; clamp against the LIVE raster, not the split
        adc #2                  ; constant: arming a passed line would not fire
        cmp spArm               ; until NEXT frame (chain stall: sprites stay
        bcc sp_armok            ; parked + no frame tick = half-speed game).
        sta spArm               ; beam+2 >= desired -> arm beam+2 instead; the
sp_armok                       ; mux burst then programs late entries immediately
        lda spArm               ; via its behind-check.
        sta RASTER               ; arm raster IRQ: max(schY-MUX_LEAD, beam+2) — always ahead of beam
        jmp sp_exit              ; sprites exist: skip no-sprites fallback path
sp_nosprites
        lda tsOn                ; ship on the title screen?
        beq sp_noship           ; no
        lda #<title_irq         ; yes: it needs a sprite
        sta IRQVEC              ; below the logo
        lda #>title_irq         ; high byte
        sta IRQVEC+1            ; vector is set
        lda #TS_LINE            ; line below the logo
        sta RASTER              ; arm it
        jmp sp_exit             ; done
sp_noship
        lda #<scroll_irq        ; no sprites at all: straight to line 250
        sta IRQVEC               ; restore IRQ vector low byte to scroll_irq
        lda #>scroll_irq         ; high byte of scroll_irq
        sta IRQVEC+1             ; restore IRQ vector high byte to scroll_irq
        lda #250                 ; re-arm at line 250: bottom-of-frame position for next frame
        sta RASTER               ; write raster compare for no-mux path
sp_exit                          ; IRQ armed; restore registers and return from interrupt
        pla                      ; restore Y from IRQ stack frame
        tay                      ; Y register restored
        pla                      ; restore X from IRQ stack frame
        tax                      ; X register restored
        pla                      ; restore A from IRQ stack frame
        rti                      ; return; mux_irq or scroll_irq fires next depending on path taken

; --- multiplex IRQ: program next hw sprite(s), chain to next raster line ---
mux_irq                          ; raster IRQ: program one hw sprite per band, chain to next Y
        lda VICIRQ               ; read $D019: acknowledge the raster IRQ
        sta VICIRQ               ; write back: clears flag — must do or IRQ re-fires immediately
mux_loop                         ; inner loop: program sprites at or behind the current raster
        ldx muxIdx               ; X = schedule index of next virtual sprite to program
        cpx muxEnd               ; compare to end sentinel
        bcc mx_go               ; mux_done is past short-branch range from here
        jmp mux_done             ; muxIdx >= muxEnd: all virtual sprites done for this frame
mx_go
        ; program hw sprite muxHW from schedule entry x
        lda muxHW                ; A = current hardware sprite slot number (1-7)
        asl                      ; multiply by 2: X reg at even offset, Y reg at odd offset
        tay                      ; y = 2*hw (X/Y register index)
        lda schXlo,x             ; low 8 bits of virtual sprite screen X position
        sta $d000,y              ; write to VIC-II sprite X register ($D000 + 2*hw)
        lda schY,x               ; virtual sprite screen Y position
        sta $d001,y              ; write to VIC-II sprite Y register ($D001 + 2*hw)
        ldy muxHW                ; y = muxHW (for bit-table lookup and color register index)
        lda schXhi,x             ; X position MSB: nonzero if sprite X > 255 (right half of screen)
        beq mx_clr               ; zero: X fits in 8 bits — clear MSB bit for this sprite
        lda $d010                ; read $D010: sprite X MSB register (1 bit per hw sprite)
        ora msbset,y             ; RMW: set bit for this hw sprite
        sta $d010                ; write back: sprite can now reach X positions 256-343
        jmp mx_col               ; MSB set; skip the clear path
mx_clr                           ; X fits in 8 bits: clear this sprite's MSB bit in $D010
        lda $d010                ; read $D010 sprite X MSB register
        and msbclr,y             ; RMW: clear bit for this hw sprite (X restricted to 0-255)
        sta $d010                ; write back: sprite constrained to left half of screen
mx_col                           ; color and shape follow
        ldy muxHW                ; y = muxHW (index into $D027-$D02E color registers)
        lda schColor,x           ; virtual sprite color index (0-15)
        sta $d027,y              ; write to VIC-II sprite color register ($D027 + hw)
        ; shape: same pointer into both screens, so buffer flips do not matter
        lda schPtr,x            ; sprite block number
        sta BUF_A+$3f8,y        ; pointer for this hw sprite, buffer A
        sta BUF_B+$3f8,y        ; same, buffer B
        ; advance schedule index + round-robin hw 1..7
        inc muxIdx               ; step to next virtual sprite in the schedule
        ldy muxHW                ; Y = current hw sprite slot
        iny                      ; advance hw slot: 1->2->...->7->wrap
        cpy #8                   ; past slot 7 (mux range is slots 1-7)?
        bne mx_hwok              ; no: slot 2-7 still valid, keep it
        ldy #1                   ; yes: wrap back to slot 1 (slot 0 = player ship, never muxed)
mx_hwok                          ; Y = next valid hw sprite slot (1-7)
        sty muxHW                ; save updated hw sprite number for next iteration
        ; decide next IRQ line or loop
        ldx muxIdx               ; X = next schedule index (just incremented above)
        cpx muxEnd               ; all virtual sprites scheduled?
        bcs mux_done             ; yes: hand chain off to scroll_irq
        lda schY,x               ; Y position of the next virtual sprite to program
        sec                      ; set carry for subtraction
        sbc #MUX_LEAD            ; desired IRQ line = next sprite Y minus MUX_LEAD=16
        cmp RASTER               ; desired line vs. current raster position (live $D012 read)
        bcc mux_ltramp           ; desired < current: beam already past it — loop to program now
        beq mux_ltramp          ; desired == current -> its line has come: program
                                ; it now. (Arming this line would fire at once,
                                ; only a PASSED line waits until the next frame.)
        sta RASTER               ; arm next IRQ at (next sprite Y - MUX_LEAD)
        cmp RASTER               ; re-read $D012: race check (did beam pass while storing?)
        bcc mux_lstale           ; still behind — loop immediately rather than stalling a frame
        beq mux_lstale          ; raster reached the armed line as we wrote it ->
                                ; its IRQ is latched already -> drop it, program now
        jmp mux_exit             ; IRQ armed safely — exit handler and wait for it to fire
mux_done                         ; all virtual sprites programmed; hand chain back to scroll_irq
        ; last sprite done -> hand off to scroll_irq at line 250
        lda #<scroll_irq         ; low byte of scroll_irq address
        sta IRQVEC               ; restore IRQ vector low byte to scroll_irq
        lda #>scroll_irq         ; high byte of scroll_irq address
        sta IRQVEC+1             ; restore IRQ vector high byte to scroll_irq
        lda #250                 ; raster 250 = bottom-of-frame: where next frame's scroll work runs
        sta RASTER               ; arm scroll_irq to fire at line 250 next frame
mux_exit                         ; restore CPU state and return from IRQ
        pla                      ; restore Y from IRQ stack frame
        tay                      ; Y register restored
        pla                      ; restore X from IRQ stack frame
        tax                      ; X register restored
        pla                      ; restore A from IRQ stack frame
        rti                      ; return from interrupt
mux_ltramp                      ; trampoline: mux_loop is out of short-branch range
        jmp mux_loop             ; beam behind schedule — jump back to program the lagging sprite now
mux_lstale                      ; the beam reached the line we just armed, so its IRQ is already
        lda #1                  ; latched. Drop it: we program that sprite now, and left
        sta VICIRQ              ; pending it would fire as scroll_irq in mid-screen.
        jmp mux_loop            ; (kept off the path above: a full band has no cycles to spare)

; --- init_hud_bar: fill rows 0-1 of BOTH buffers with char 2 + HUD color ---
; (temporary HUD marker; Task 2 replaces with score/lives digits)
init_hud_bar                     ; initialize 2-row HUD band to blank in both screen buffers
        ldx #0                   ; X = byte offset into screen buffer, start at cell 0
ihb_loop                         ; loop over 80 HUD cells (rows 0-1 x 40 cols)
        cpx #80                  ; 2 rows x 40 cols = 80 cells total
        bcs ihb_done             ; X >= 80: all HUD cells written
        lda #0                   ; blank tile (char 0 = empty cell in custom charset)
        sta BUF_A,x              ; clear cell in front screen buffer (BUF_A = $0400)
        sta BUF_B,x              ; clear same cell in back screen buffer (BUF_B = $3800)
        lda #HUD_COLOR           ; HUD color attribute (white = 1)
        sta COLORRAM,x           ; write color to color RAM ($D800+X); fixed at $D800 always
        inx                      ; advance to next cell
        jmp ihb_loop             ; loop until all 80 HUD cells initialized
ihb_done                         ; HUD cells blanked and colored; now stamp static text labels
        ; --- static labels: "Score: " row 0 col 0, "Ships left: " row 1 col 0 ---
        ldx #0                   ; X = character index within the "Score: " label
ihb_sc                           ; loop: write "Score: " (7 chars) to row 0
        cpx #7                   ; "Score: " is 7 characters (cols 0-6)
        bcs ihb_sc_done          ; X >= 7: all 7 chars written
        lda label_score,x        ; load next character code from "Score: " label data
        sta BUF_A,x              ; write to front buffer row 0
        sta BUF_B,x              ; write to back buffer row 0 (keep both in sync)
        inx                      ; next character
        jmp ihb_sc               ; loop until all 7 chars written
ihb_sc_done                      ; "Score: " label written; now write "Ships left: "
        ldx #0                   ; X = character index within the "Ships left: " label
ihb_sh                           ; loop: write "Ships left: " (12 chars) to row 1
        cpx #12                  ; "Ships left: " is 12 characters (cols 0-11)
        bcs ihb_sh_done          ; X >= 12: all 12 chars written
        lda label_ships,x        ; load next character from "Ships left: " label data
        sta BUF_A+40,x           ; row 1
        sta BUF_B+40,x           ; write to back buffer row 1 (offset 40 = second row start)
        inx                      ; next character
        jmp ihb_sh               ; loop until all 12 chars written
ihb_sh_done                      ; both static labels written to both buffers
        rts                      ; return — HUD rows initialized in both buffers

; clear_hud_rows: blank rows 0-1 in both screen buffers (80 bytes, indices 0-79).
; Writes char 0 (blank tile) so the HUD band shows only what is explicitly stamped.
; Called from enter_title (before title prompt) and pu_gameover (before GAME OVER text).
clear_hud_rows                   ; wipe 80-cell HUD band (rows 0-1) to blank in both screen buffers
        lda #0                   ; blank tile: char code 0 (custom charset empty cell)
        ldx #79                  ; start at last HUD cell (index 79 = row 1 col 39)
chr_lp  sta BUF_A,x              ; clear cell in front buffer (counts down; bpl terminates at 0)
        sta BUF_B,x              ; clear same cell in back buffer
        dex                      ; step to next lower cell index
        bpl chr_lp               ; loop while X >= 0 (clears indices 79 down to 0 inclusive)
        rts                      ; return: both HUD rows are blank in both screen buffers

; ---------------------------------------------------------------------
; draw_hud: write 6 score digits (cols 0..5) + lives digit (col 38) to
; row 0 of both screen buffers. BCD score; score+2 = leftmost pair.
; ---------------------------------------------------------------------
draw_hud                         ; refresh HUD row 0 score digits and row 1 lives count each frame
        ; "Score: " is at row0 cols 0-6; score digits go at cols 7-12.
        ; high pair (score+2) -> cols 7,8
        lda score+2              ; most-significant BCD byte of score (digits 5-4, ten-thousands)
        jsr dh_split             ; A hi-nibble -> dhHi (code), lo-nibble -> dhLo (code)
        lda dhHi                 ; char code for score digit 5 (leftmost displayed digit)
        sta BUF_A+7              ; write to front buffer row 0 col 7
        sta BUF_B+7              ; write same char to back buffer row 0 col 7
        lda dhLo                 ; char code for score digit 4
        sta BUF_A+8              ; write to front buffer row 0 col 8
        sta BUF_B+8              ; write same char to back buffer row 0 col 8
        ; mid pair (score+1) -> cols 9,10
        lda score+1              ; middle BCD byte of score (digits 3-2, hundreds)
        jsr dh_split             ; split into two digit char codes
        lda dhHi                 ; char code for score digit 3
        sta BUF_A+9              ; write to front buffer row 0 col 9
        sta BUF_B+9              ; write same to back buffer
        lda dhLo                 ; char code for score digit 2
        sta BUF_A+10             ; write to front buffer row 0 col 10
        sta BUF_B+10             ; write same to back buffer
        ; low pair (score+0) -> cols 11,12
        lda score+0              ; least-significant BCD byte of score (digits 1-0, ones)
        jsr dh_split             ; split into two digit char codes
        lda dhHi                 ; char code for score digit 1
        sta BUF_A+11             ; write to front buffer row 0 col 11
        sta BUF_B+11             ; write same to back buffer
        lda dhLo                 ; char code for score digit 0 (rightmost)
        sta BUF_A+12             ; write to front buffer row 0 col 12
        sta BUF_B+12             ; write same to back buffer
        ; "Ships left: " is at row1 cols 0-11; lives digit at row1 col 12 (offset 52)
        lda lives                ; current lives count (0-9)
        clc                      ; clear carry before add
        adc #DIGIT_BASE          ; convert raw count to custom charset digit char code (base 16)
        sta BUF_A+52             ; write to front buffer: row 1 col 12 (40+12=52)
        sta BUF_B+52             ; write same to back buffer row 1 col 12
        rts                      ; return — both buffers now show updated score and lives

; split BCD byte A into two digit char codes: dhHi (high nibble), dhLo (low nibble)
dh_split                         ; unpack one BCD byte into two custom-charset digit char codes
        pha                      ; save original BCD byte (need lo nibble after extracting hi)
        lsr                      ; shift right 1
        lsr                      ; shift right 2
        lsr                      ; shift right 3
        lsr                      ; shift right 4: high nibble now in bits 0-3
        clc                      ; clear carry before add
        adc #DIGIT_BASE          ; add charset offset: nibble 0-9 -> digit char code 16-25
        sta dhHi                 ; store high-nibble digit char code (tens/hundreds position)
        pla                      ; restore original BCD byte
        and #$0f                 ; mask off upper nibble: keep only low nibble (bits 0-3)
        clc                      ; clear carry
        adc #DIGIT_BASE          ; convert low nibble to digit char code (16-25)
        sta dhLo                 ; store low-nibble digit char code (ones/tens position)
        rts                      ; return: dhHi = high digit code, dhLo = low digit code
dhHi !byte 0                     ; temp: char code for high (left) BCD digit of the last split
dhLo !byte 0                     ; temp: char code for low (right) BCD digit of the last split
; =====================================================================
;  PLAYER UPDATE  (once per frame from main loop)
;  TEMPORARY heartbeat: tints the border each frame to prove the frame
;  flag + main loop are alive. Replaced by real input/movement in Task 4.
; =====================================================================

; ---------------------------------------------------------------------
; player_update: state dispatcher. ALIVE -> normal play; EXPLODE ->
; frozen+explosion+countdown then respawn/game-over; INVULN -> play+blink.
; ---------------------------------------------------------------------
player_update                   ; entry: per-frame state dispatcher, called from main loop
        ; border flash countdown (game over feedback)
        lda flashTimer          ; load border-flash countdown (set to 20 on game over, 0 = no flash)
        beq pu_disp             ; zero = no flash active, skip straight to state dispatch
        dec flashTimer          ; decrement flash timer each frame
        bne pu_disp             ; still counting down, leave border color as-is
        lda #0                  ; timer just hit zero: prepare black (color 0)
        sta BORDER              ; $D020: restore border to black when flash expires
pu_disp                         ; dispatch on playerState: 0=ALIVE, 1=EXPLODE, 2=INVULN
        lda playerState         ; 0=PS_ALIVE, 1=PS_EXPLODE, 2=PS_INVULN
        bne pu_not_alive        ; nonzero = not fully alive, branch away
        jmp pu_normal_play      ; ALIVE: normal play (ends in rts)
pu_not_alive                    ; playerState nonzero: PS_EXPLODE or PS_INVULN
        cmp #PS_INVULN          ; test for invulnerability state (value 2)
        beq pu_invuln           ; branch to invuln handler if so
        ; PS_EXPLODE: frozen, explode, count down
        lda #$ff                ; $FF = all bits set (no key appears pressed)
        sta keyrow7             ; freeze firing during explosion (update_bullets reads keyrow7)
        jsr player_blast        ; show the explosion
        dec playerTimer         ; count down explosion duration (set to PEXPLODE_FRAMES on hit)
        beq pu_explode_end      ; reached zero: explosion animation finished
        rts                     ; still exploding, nothing more to do this frame
pu_explode_end                  ; explosion timer reached zero: check remaining lives
        lda lives               ; check remaining lives
        beq pu_gameover         ; zero lives -> trigger game over sequence
        jsr player_respawn      ; lives remain: respawn at start position as invulnerable
        rts                     ; return; player is now PS_INVULN
pu_gameover                     ; no lives left: record score, tear down play state, enter GS_OVER
        jsr score_insert         ; record the run before tearing the game down
        jsr clear_actors         ; park all 16 virtual sprite slots
        lda #0                  ; prepare zero: silence all hardware sprites
        sta SPENA                ; blank all hardware sprites (starfield + GAME OVER only)
        ; (HUD band is wiped on the first over_update frame, not here: draw_hud
        ;  still runs later in this same frame and would re-stamp the digits)
        lda #2                   ; red border flash on death
        sta BORDER              ; $D020: flash border red as game-over death feedback
        lda #20                 ; flash duration: 20 frames (~0.4 s at 50 fps)
        sta flashTimer          ; arm flash countdown; player_update clears border when it expires
        lda #OVER_FRAMES        ; load game-over screen display duration (~5 s)
        sta overTimer           ; arm over-screen countdown; over_update decrements then returns to title
        lda #GS_OVER            ; game-over state code (2)
        sta gameState           ; transition main loop to GS_OVER; over_update replaces player_update
        rts                     ; return; main loop now routes each frame through over_update
pu_invuln                       ; INVULN path: player can move and fire while blinking
        jsr pu_normal_play      ; can move/fire while invulnerable
        jsr pu_blink            ; blink sprite 0 to signal invulnerability to player
        dec playerTimer         ; count down invulnerability duration (set to INVULN_FRAMES on respawn)
        bne pu_inv_ret          ; still counting, return
        lda #PS_ALIVE           ; timer expired: transition to fully ALIVE state
        sta playerState         ; write new state (0 = PS_ALIVE)
        lda SPENA               ; $D015: sprite enable register (1 bit per hardware sprite)
        ora #%00000001          ; ensure bit 0 (sprite 0 = player ship) is set
        sta SPENA               ; guarantee player sprite is visible at end of invulnerability
pu_inv_ret                      ; invuln timer still running, or just expired and state updated
        rts                     ; return to player_update caller


pu_normal_play                  ; ALIVE or INVULN: scan keys, apply movement, write sprite registers
        ; --- scan keyboard matrix rows ---
        lda #$ef                ; %11101111: assert row 4 (PA4 low) — contains I, J, K keys
        sta $dc00                ; CIA1 port A ($DC00): select keyboard matrix row for reading
        lda $dc01               ; CIA1 port B ($DC01): read column bits for row 4 (0=pressed)
        sta keyrow4             ; cache row 4: bit1=I(up), bit2=J(left), bit5=K(down)
        lda #$df                ; %11011111: assert row 5 (PA5 low) — contains L key
        sta $dc00                ; CIA1 port A: select keyboard matrix row 5
        lda $dc01               ; read column bits for row 5
        sta keyrow5             ; cache row 5: bit2=L(right)
        lda #$7f                ; %01111111: assert row 7 (PA7 low) — contains space bar
        sta $dc00                ; CIA1 port A: select keyboard matrix row 7
        lda $dc01               ; read column bits for row 7
        sta keyrow7             ; cache row 7: bit4=space(fire); also read by update_bullets

        ; --- vertical: I (bit1)=up, K (bit5)=down ---
        lda keyrow4             ; reload row 4 key state
        and #%00000010          ; isolate bit 1 = I key
        bne pu_not_up           ; bit set = key NOT pressed (C64 matrix: 0=pressed, 1=released)
        lda player_y            ; I held: load current Y pixel position
        sec                     ; set carry for subtraction
        sbc shipSpeed           ; 2, or 3 with the speed pickup
        sta player_y            ; store updated Y (clamped below by clamp_player)
pu_not_up                       ; I not held: check for downward input
        lda keyrow4             ; reload row 4 key state
        and #%00100000          ; isolate bit 5 = K key
        bne pu_not_down         ; bit set = K NOT pressed
        lda player_y            ; K held: load current Y
        clc                     ; clear carry for addition
        adc shipSpeed           ; 2, or 3 with the speed pickup
        sta player_y            ; store updated Y
pu_not_down                     ; vertical movement applied: check horizontal input

        ; --- horizontal: J (row4 bit2)=left, L (row5 bit2)=right ---
        lda keyrow4             ; reload row 4 key state
        and #%00000100          ; isolate bit 2 = J key
        bne pu_not_left         ; bit set = J NOT pressed
        lda player_x            ; J held: load X low byte (player uses 9-bit X: hi:lo)
        sec                     ; set carry for 16-bit subtraction
        sbc shipSpeed           ; 2, or 3 with the speed pickup
        sta player_x            ; store updated X low byte
        lda player_x_hi         ; load X high bit (9th bit, 0 or 1)
        sbc #0                  ; propagate borrow from low byte into high bit
        sta player_x_hi         ; store updated high bit (handles crossing 256 boundary)
pu_not_left                     ; J not held: check right movement
        lda keyrow5             ; load row 5 key state
        and #%00000100          ; isolate bit 2 = L key
        bne pu_not_right        ; bit set = L NOT pressed
        lda player_x            ; L held: load X low byte
        clc                     ; clear carry for 16-bit addition
        adc shipSpeed           ; 2, or 3 with the speed pickup
        sta player_x            ; store updated X low byte
        lda player_x_hi         ; load X high bit
        adc #0                  ; propagate carry into high bit (9-bit X: handles crossing 256)
        sta player_x_hi         ; store updated X high bit
pu_not_right                    ; all movement applied: clamp to play area then write sprite

        jsr clamp_player        ; enforce screen boundaries: X in [24,320], Y in [70,229]
        jsr write_player_sprite ; push player_x/player_y to VIC-II sprite 0 hardware registers
        jsr ship_shape          ; tilt and engine flame
        rts                     ; return; movement applied, position written to hardware

; blink sprite 0 by toggling SPENA bit 0 on (playerTimer & 4)
pu_blink                        ; subroutine: toggle player sprite for ~8 Hz blink effect
        lda playerTimer         ; load current state countdown (explosion or invuln timer)
        and #%00000100          ; test bit 2: changes every 4 frames -> ~8 Hz blink at 50 fps
        beq pb_show             ; bit clear = even phase: show the sprite
        lda SPENA               ; odd phase: load sprite enable register ($D015)
        and #%11111110          ; clear bit 0: disable hardware sprite 0 (player ship)
        sta SPENA               ; write back: sprite 0 hidden this frame
        rts                     ; return; sprite hidden for this blink half
pb_show                         ; even phase: turn sprite 0 back on
        lda SPENA               ; even phase: load sprite enable register
        ora #%00000001          ; set bit 0: enable hardware sprite 0 (player ship)
        sta SPENA               ; write back: sprite 0 visible this frame
        rts                     ; return; sprite shown for this blink half

; player_blast: explosion shape for the ship, from playerTimer (24..1).
player_blast                    ; three shapes, 8 frames each
        lda playerTimer         ; frames left
        lsr                     ; blast_shape wants 1..12
        bne pbl_ok              ; 1..12: fine
        lda #1                  ; last frame: stay on the last shape
pbl_ok  jsr blast_shape         ; A = explosion shape
        sta BUF_A+$3f8          ; sprite 0 pointer, buffer A
        sta BUF_B+$3f8          ; sprite 0 pointer, buffer B
        rts                     ; done

; respawn player at start, become invulnerable
player_respawn                  ; subroutine: place player at start position, enter PS_INVULN
        lda #PLAYER_PTR         ; back to the ship shape
        sta BUF_A+$3f8          ; sprite 0 pointer, buffer A
        sta BUF_B+$3f8          ; sprite 0 pointer, buffer B
        lda #60                 ; starting X low byte = 60 (left quarter of screen)
        sta player_x            ; set player X lo (9-bit: 60 < 256, so hi=0)
        lda #0                  ; high bit = 0 (X < 256, no MSB needed in $D010)
        sta player_x_hi         ; clear 9th bit of player X
        lda #120                ; starting Y = 120 (vertically centred in play area)
        sta player_y            ; set player Y coordinate
        jsr terr_middle         ; or in the middle of the gap, if there is rock
        lda #PS_INVULN          ; enter PS_INVULN state (value 2): can't be hit
        sta playerState         ; write new player state
        lda #INVULN_FRAMES      ; load invulnerability duration constant (frames)
        sta playerTimer         ; set countdown; pu_invuln decrements each frame
        lda SPENA               ; read sprite enable register ($D015)
        ora #%00000001          ; set bit 0: ensure player sprite is on after respawn
        sta SPENA               ; write back sprite enable
        jsr write_player_sprite ; immediately update hardware sprite 0 X/Y registers
        rts                     ; return; player positioned and PS_INVULN active

; player_hit: only acts when ALIVE. lose a life, start explosion.
player_hit                      ; subroutine: register one hit when player is ALIVE
        lda playerState         ; check current player state
        bne ph_ret              ; exploding or invulnerable: ignore
        lda pwShield            ; shield on?
        beq ph_hurt             ; no
        jmp shield_break        ; it takes the hit (returns for us)
ph_hurt dec lives               ; lose a ship
        jsr power_loss          ; and its powers and the combo
        lda #PS_EXPLODE         ; enter PS_EXPLODE state (value 1): frozen, blinking
        sta playerState         ; write explosion state
        lda #PEXPLODE_FRAMES    ; load explosion animation duration (frames)
        sta playerTimer         ; set countdown; player_update decrements each frame
        jsr sfx_hit             ; trigger hit/explosion sound effect via SID engine
ph_ret                          ; already exploding or invulnerable: ignore the hit
        rts                     ; return; hit registered or silently ignored

; cph_overlap: bounding box between the PLAYER and virtual slot X.
; C set = overlap. Uses chDlo/chDhi scratch.
cph_overlap                     ; subroutine: axis-aligned bounding box test; C set = hit
        lda vsXlo,x             ; 16-bit dX = slotX - player_x
        sec                     ; set carry for 16-bit subtraction
        sbc player_x            ; low byte: vsXlo[x] - player_x lo
        sta chDlo               ; store delta X low byte in scratch
        lda vsXhi,x             ; load virtual sprite X high bit (9th bit)
        sbc player_x_hi         ; high byte: vsXhi[x] - player_x_hi - borrow
        sta chDhi               ; store delta X high byte (sign bit for 9-bit X)
        bpl co_xpos             ; result >= 0: dX is positive, skip negation
        lda #0                  ; dX is negative: negate to get |dX| (two's complement)
        sec                     ; set carry for subtraction from zero
        sbc chDlo               ; negate low byte: 0 - chDlo
        sta chDlo               ; store |dX| low byte
        lda #0                  ; reload zero for high byte negation
        sbc chDhi               ; negate high byte: 0 - chDhi - borrow
        sta chDhi               ; store |dX| high byte
co_xpos                         ; |dX| now absolute: compare against hit-box half-width
        lda chDhi               ; check high byte of |dX|
        bne co_no               ; nonzero = |dX| >= 256: far outside hit box, no overlap
        lda chDlo               ; high byte is 0: check low byte of |dX|
        cmp cphW                ; half-width for this kind of target
        bcs co_no               ; |dX| >= cphW: outside horizontal hit box, no overlap
        lda vsY,x               ; 8-bit |dY|: load virtual sprite Y
        sec                     ; set carry for subtraction
        sbc player_y            ; dY = vsY[x] - player_y
        bpl co_ypos             ; result >= 0: dY is already positive
        eor #$ff                ; dY negative: one's complement (flip all bits)
        clc                     ; clear carry for +1
        adc #1                  ; complete two's complement negation: |dY|
co_ypos                         ; |dY| now absolute: compare against hit-box half-height
        cmp cphH                ; half-height for this kind of target
        bcs co_no               ; |dY| >= cphH: outside vertical hit box, no overlap
        sec                     ; overlap: both axes within hit box — set carry = hit detected
        rts                     ; return C set: caller reads a hit
co_no                           ; no overlap detected: clear carry = miss
        clc                     ; clear carry: caller (bcc) knows there was no hit
        rts                     ; return C clear: caller reads a miss

; ---------------------------------------------------------------------
; check_player_hit: only when ALIVE. Test player vs enemy bullets
; (11..14) and enemy bodies (6..10). On hit -> despawn/explode source,
; call player_hit, return (one hit/frame).
; ---------------------------------------------------------------------
check_player_hit                ; subroutine: detect and apply player-vs-enemy collision
        lda playerState         ; check player state
        bne cph_ret             ; only when ALIVE (0)
        lda #BHITW              ; bullet box, width
        sta cphW                ; used by cph_overlap
        lda #BHITH              ; bullet box, height
        sta cphH                ; used by cph_overlap
        ldx #11                 ; (a) enemy bullets: virtual slots 11-14
cph_eb                          ; enemy bullet scan loop: test slots 11..14
        cpx #15                 ; tested all four enemy bullet slots?
        bcs cph_enemies         ; yes: move on to enemy body checks
        lda vsActive,x          ; is bullet slot X active (1=alive, 0=empty)?
        beq cph_eb_next         ; inactive bullet: skip
        lda vsState,x           ; small ship, already burning?
        bne cph_eb_next         ; harmless
        jsr cph_overlap         ; test bounding box: player vs this bullet (C set = hit)
        bcc cph_eb_next         ; no overlap: skip
        jsr ue_despawn          ; enemy bullet gone
        jsr player_hit          ; register the hit: lose a life, start explosion state
        rts                     ; one hit per frame maximum; return immediately
cph_eb_next                     ; no hit on this bullet slot: advance to next
        inx                     ; advance to next bullet slot
        jmp cph_eb              ; continue bullet scan loop
cph_enemies                     ; switch to enemy body scan: virtual slots 6-10
        lda #PHITW              ; body box, width
        sta cphW                ; used by cph_overlap
        lda #PHITH              ; body box, height
        sta cphH                ; used by cph_overlap
        ldx #6                  ; (b) enemy bodies: virtual slots 6-10
cph_en                          ; enemy body scan loop: test slots 6..10
        cpx #11                 ; tested all five enemy/boss slots?
        bcs cph_ret             ; yes: all checks done, no hit this frame
        lda vsActive,x          ; is enemy slot X active?
        beq cph_en_next         ; inactive: skip
        lda vsState,x           ; check enemy state: 0=alive, 1=exploding
        bne cph_en_next         ; already exploding: don't collide with explosion sprite
        jsr cph_overlap         ; test bounding box: player vs this enemy (C set = hit)
        bcc cph_en_next         ; no overlap: skip
        lda bossState           ; are we currently in a boss fight?
        beq cph_en_kamikaze     ; no boss -> explode enemy
        ; boss piece is solid: damage the player, leave the piece
        jsr player_hit          ; boss body hit: hurt player (boss piece stays on screen)
        rts                     ; return; one hit per frame; boss piece untouched
cph_en_kamikaze                 ; kamikaze: explode enemy and hurt player simultaneously
        ; kamikaze: explode enemy + hit player
        lda #1                  ; vsState value 1 = exploding
        sta vsState,x           ; put enemy into explosion state (stops it firing/moving)
        lda #EXPLODE_FRAMES     ; load explosion animation duration constant
        sta vsExplodeTimer,x    ; set explosion countdown for this enemy slot
        lda #1                  ; white
        sta vsColor,x           ; color 1 = white: bright explosion flash
        txa                     ; a minelayer
        tay                     ; has two
        jsr ne_burn             ; halves
        jsr player_hit          ; also hurt the player from the kamikaze collision
        rts                     ; return; enemy exploding and player hit, one event per frame
cph_en_next                     ; no hit on this enemy slot: advance to next
        inx                     ; advance to next enemy slot
        jmp cph_en              ; continue enemy body scan loop
cph_ret                         ; no hit detected this frame
        rts                     ; return; player unharmed this frame

; ---------------------------------------------------------------------
; clear_actors: park all 16 virtual sprite slots (vsActive=0, vsY=255).
; Called from pu_gameover when entering GS_OVER.
; ---------------------------------------------------------------------
clear_actors                    ; subroutine: deactivate all 16 virtual sprite slots
        ldx #0                  ; start clearing from virtual sprite slot 0
ca_loop cpx #NSLOTS             ; all slots done?
        bcs ca_done             ; yes: done clearing
        lda #0                  ; prepare inactive flag
        sta vsActive,x          ; mark slot X as inactive (no sprite rendered)
        lda #255                ; Y=255: well below the visible screen (sprites 21 px tall)
        sta vsY,x               ; park sprite Y off-screen so multiplexer won't schedule it
        inx                     ; advance to next slot
        jmp ca_loop             ; loop over all 16 slots
ca_done rts                     ; all 16 slots cleared; mux will produce an empty schedule

; ---------------------------------------------------------------------
; score_insert: place the finished run's score into the top-5 table.
; hiScores = 5 entries x 3-byte BCD (lo,mid,hi), entry 0 = rank 1.
; Strictly-greater wins the slot; a tie ranks below the older equal
; entry. Sets newRank = 0..4 (inserted rank) or $ff (didn't place).
; Clobbers A/X/Y. Main-line only (no IRQ-shared state).
; ---------------------------------------------------------------------
score_insert                    ; subroutine: rank current score into top-5 BCD high-score table
        lda #$ff                ; prime sentinel: $FF = "did not place" until si_insert fires
        sta newRank             ; newRank stays $ff if score beats no entry
        ldy #0                  ; byte offset of entry under test (0,3,6,9,12)
        ldx #0                  ; rank index 0..4
si_find                         ; compare loop: test score against each rank, best first
        lda score+2             ; compare high BCD byte first
        cmp hiScores+2,y        ; score hi vs this rank's hi byte (BCD digits 5-4)
        bcc si_next             ; score < entry -> try the next rank down
        bne si_insert           ; score > entry -> insert at this rank
        lda score+1             ; high bytes equal: compare mid BCD byte (digits 3-2)
        cmp hiScores+1,y        ; score mid vs this rank's mid byte
        bcc si_next             ; score mid < entry mid: score loses this comparison
        bne si_insert           ; score mid > entry mid: insert at this rank
        lda score+0             ; mid bytes equal: compare low BCD byte (digits 1-0)
        cmp hiScores+0,y        ; score lo vs this rank's lo byte
        bcc si_next             ; score lo < entry lo: score loses
        beq si_next             ; full tie -> ranks below the older score
        bne si_insert           ; low byte greater -> insert (BNE always taken: tie handled above)
si_next                         ; score <= this entry: advance to the next lower rank
        iny                     ; advance byte offset: +1 of the 3-byte per-entry step
        iny                     ; advance byte offset: +2
        iny                     ; advance byte offset: now at next 3-byte entry (Y += 3 total)
        inx                     ; advance rank index (0..4)
        cpx #HS_COUNT           ; compared all HS_COUNT (5) ranks?
        bne si_find             ; no: test next rank
        rts                     ; beaten by all 5 -> newRank stays $ff
si_insert                       ; found insertion rank: X = rank index, Y = byte offset
        stx newRank             ; record the achieved rank (0 = top) for title screen highlight
        sty siStop              ; siStop = byte offset of insertion slot (shift loop stops here)
        ; shift lower ranks down one slot: entry[dst] = entry[dst-3],
        ; dst walking 12,9,6,... until it reaches the insertion offset
        ldx #(HS_COUNT-1)*3     ; X = 12: byte offset of rank 4 (last entry); shift walks up
si_shift                        ; shift loop: copy entry at X-3 into X, then X -= 3
        cpx siStop              ; reached the insertion slot?
        beq si_store            ; reached the insertion slot -> stop shifting
        lda hiScores-3+0,x      ; load lo byte of rank above (entry at X-3)
        sta hiScores+0,x        ; copy lo byte down one slot (X is the destination)
        lda hiScores-3+1,x      ; load mid byte of rank above
        sta hiScores+1,x        ; copy mid byte down one slot
        lda hiScores-3+2,x      ; load hi byte of rank above
        sta hiScores+2,x        ; copy hi byte down one slot: entry at X is now a copy of X-3
        dex                     ; X -= 1 (three decrements = move back one 3-byte entry)
        dex                     ; X -= 2
        dex                     ; X -= 3: point at next rank to displace downward
        jmp si_shift            ; continue shifting until reaching the insertion slot
si_store                        ; insertion slot cleared: write current score at byte offset Y
        lda score+0             ; Y still holds the insertion offset
        sta hiScores+0,y        ; store score lo byte (BCD digits 1-0) into rank entry
        lda score+1             ; load mid BCD byte of final score
        sta hiScores+1,y        ; store score mid byte (BCD digits 3-2)
        lda score+2             ; load hi BCD byte of final score
        sta hiScores+2,y        ; store score hi byte (BCD digits 5-4): entry fully written
        rts                     ; score inserted; newRank holds achieved rank (0-4)

; --- clamp player_x to [24,320], player_y to [70,229] ---
clamp_player                    ; subroutine: enforce play-area bounds on player_x and player_y
        ; Y low bound 70
        lda player_y            ; load current Y pixel position
        cmp #70                 ; compare against upper screen boundary (row below HUD)
        bcs cy_hi               ; Y >= 70: OK or too low, check upper limit
        lda #70                 ; Y < 70: would enter HUD area — clamp to minimum Y
        sta player_y            ; enforce minimum Y (keeps ship below the 2-row HUD)
        jmp cx                  ; skip upper-bound check, proceed to X clamp
cy_hi                           ; Y >= low bound: check upper (bottom-screen) bound
        cmp #230                 ; >=230 -> clamp to 229
        bcc cx                  ; Y < 230: in range, proceed to X clamp
        lda #229                ; Y >= 230: clamp to maximum Y (229 = last safe row)
        sta player_y            ; enforce maximum Y
cx                              ; Y clamped: now clamp X
        ; X low bound 24 (only possible when hi==0)
        lda player_x_hi         ; check high bit of 9-bit X position
        bne cx_high             ; hi != 0 means X >= 256: skip low-bound check
        lda player_x            ; hi==0: load X low byte
        cmp #24                 ; compare against left edge (24 pixels from left border)
        bcs cx_done             ; X >= 24: in range
        lda #24                 ; X < 24: clamp to left screen edge
        sta player_x            ; enforce minimum X
        jmp cx_done             ; done
cx_high                         ; player_x_hi >= 1 (X >= 256): check right-edge maximum
        ; hi>=1: clamp to max 320 ($140)
        lda player_x_hi         ; reload X high bit
        cmp #2                  ; hi >= 2 means X >= 512: way past right edge (320=$140)
        bcs cx_max               ; hi>=2 -> over max
        lda player_x             ; hi==1
        cmp #$41                 ; lo>$40 -> over max (320=$140)
        bcc cx_done             ; lo < $41: X = $100+lo <= 320, still in range
cx_max                          ; X exceeds right edge (320): clamp to ($1,$40) = 320
        lda #$40                ; clamp lo byte to $40 (so X = $0140 = 320)
        sta player_x            ; store clamped X low byte
        lda #1                  ; hi byte = 1 (X = $140 = 320: right edge of play area)
        sta player_x_hi         ; store clamped X high bit
cx_done                         ; X and Y both clamped to play area: return
        rts                     ; return; player_x and player_y safe to write to hardware

; --- write player_x/player_y to sprite 0 registers ---
write_player_sprite             ; subroutine: push player_x/player_y to VIC-II sprite 0 registers
        lda player_x            ; load player X low byte (bits 0-7 of 9-bit X)
        sta $d000               ; $D000: VIC-II sprite 0 X position (low 8 bits)
        lda player_y            ; load player Y coordinate
        sta $d001               ; $D001: VIC-II sprite 0 Y position
        sei                     ; disable IRQs: read-modify-write of $D010 must be atomic
        lda $d010               ; $D010: MSB X bits for all 8 hardware sprites (1 bit each)
        and #%11111110           ; clear sprite 0 MSB
        ldx player_x_hi         ; load player X high bit (0 or 1)
        beq wps_done            ; if zero (X < 256), leave bit 0 clear
        ora #%00000001          ; X >= 256: set bit 0 so sprite 0 appears past the 256px boundary
wps_done                        ; $D010 updated; cli follows (known quirk: callers work around it)
        sta $d010               ; $D010: write updated MSB register (9-bit X for all sprites)
        cli                     ; re-enable IRQs now that $D010 update is complete
        rts                     ; return; sprite 0 hardware registers updated

; park hardware sprites 1-7 below the screen (Y=$ff) so unused ones don't show stale data
park_mux_sprites                ; subroutine: park hw sprites 1-7 off-screen each PLAY frame
        lda #$ff                ; $f8 would show the top 2 rows of a tall shape
        sta $d003               ; $D003: hardware sprite 1 Y position — park off-screen
        sta $d005               ; $D005: hardware sprite 2 Y position — park off-screen
        sta $d007               ; $D007: hardware sprite 3 Y position — park off-screen
        sta $d009               ; $D009: hardware sprite 4 Y position — park off-screen
        sta $d00b               ; $D00B: hardware sprite 5 Y position — park off-screen
        sta $d00d               ; $D00D: hardware sprite 6 Y position — park off-screen
        sta $d00f               ; $D00F: hardware sprite 7 Y position — park off-screen
        rts                     ; return; all mux hw sprite slots parked off-screen

; =====================================================================
;  SORT_SPRITES: insertion-sort sortIdx[0..15] ascending by vsY[sortIdx[i]]
;  Outer index kept in ss_x (memory) to avoid X clobbering across inner loop.
; =====================================================================
sort_sprites                    ; subroutine: Y-sort 16 virtual sprite slots for multiplexer
        ; --- flicker fairness: rotate sortIdx left by 1 each frame before
        ;     sorting. The insertion sort below is STABLE (stops on ==), so
        ;     this only permutes the order of EQUAL-Y entries -> on a band that
        ;     overflows the 7 mux-able hw slots, a different entry can be the one
        ;     build_schedule drops each frame. Only a partial remedy: an entry
        ;     higher up can cancel the rotation (the same ones stay hidden). ---
        lda sortIdx             ; A = sortIdx[0]: the slot we're about to rotate off the front
        sta tmpSlot             ; stash it; it will become the new sortIdx[14]
        ldx #0                  ; X = 0: start of the shift-down loop
fk_rot                          ; rotation loop: shift sortIdx[0..13] left by one position
        lda sortIdx+1,x         ; sortIdx[i] = sortIdx[i+1]
        sta sortIdx,x           ; shift entry left: every element moves one position toward front
        inx                     ; i++
        cpx #NSLOTS-1           ; last entry reached?
        bne fk_rot              ; loop for indices 0..13
        lda tmpSlot             ; recover the old sortIdx[0]
        sta sortIdx+NSLOTS-1    ; old [0] -> last
        lda #1                  ; insertion sort starts at element 1 (element 0 is trivially sorted)
        sta ss_x                ; store outer loop index in memory (X register is used by inner loop)
ss_outer
        ldx ss_x                ; entry to place
        lda sortIdx,x           ; its slot
        sta tmpSlot             ; keep it
        tay                     ; as index
        lda vsY,y               ; its Y
        sta sortKey             ; key to compare with
ss_inner
        ldy sortIdx-1,x         ; slot one position up
        lda vsY,y               ; its Y
        cmp sortKey             ; compare with the key
        bcc ss_place            ; smaller: this is the place
        beq ss_place            ; equal: keep their order (the sort must be stable)
        tya                     ; larger:
        sta sortIdx,x           ; move it down
        dex                     ; one position up
        bne ss_inner            ; until the top
ss_place
        lda tmpSlot             ; the slot we kept
        sta sortIdx,x           ; goes here
        inc ss_x                ; next entry
        lda ss_x                ; position
        cmp #NSLOTS             ; all sorted?
        bcc ss_outer            ; no
        rts                     ; sorted by Y, top to bottom

; =====================================================================
;  BUILD_SCHEDULE: emit active sprites from sortIdx (Y order) into the
;  BACK schedule buffer, set schCount, swap schFront.
;  Double-buffered: schFront (read by mux_irq) and schBack (written here)
;  alternate each frame so the IRQ always reads a complete, consistent list.
;  schY/schXlo/schXhi/schColor/schPtr are parallel arrays; each entry
;  corresponds to one active virtual sprite in ascending Y order for mux.
; =====================================================================
build_schedule                  ; entry: build back schedule from Y-sorted virtual-sprite list
        lda schFront            ; load current front buffer index (0 or 1)
        eor #1                  ; toggle: back = 1-front (the buffer safe to write this frame)
        sta schBack             ; schBack = index of the buffer we may freely write this frame
        ; write index -> schBackBase (base = 0 or 16)
        ldx #0                  ; assume back==0: schedule arrays start at offset 0
        lda schBack             ; reload back index to decide which half of the arrays to use
        beq bs_base0            ; back==0: base offset stays 0, skip adjustment
        ldx #NSLOTS             ; buffer 1 starts here
bs_base0                        ; X = correct base offset (0 or 16) for this frame's back buffer
        stx schBackBase         ; schBackBase = write pointer into back-buffer schedule arrays
        stx bsBase              ; bsBase = starting write pointer; used below to count emits
        ldy #0                  ; sortIdx position 0..15
bs_loop                         ; per-sprite: walk Y-sorted virtual sprite list from top to bottom
        cpy #NSLOTS             ; all slots looked at?
        bcs bs_end              ; yes: schedule is complete for this frame
        lda sortIdx,y           ; load virtual slot number at sorted position Y (top-to-bottom)
        sta tmpSlot             ; stash slot number; Y register will be reused for array indexing
        sty sortJ               ; save sortIdx position so Y can be restored after the guard
        ldx tmpSlot             ; X = virtual slot index (into vsActive/vsY/vsXlo/etc.)
        lda vsActive,x          ; is this virtual sprite slot active (1=yes, 0=empty)?
        beq bs_skip             ; inactive slot: don't add to schedule
        ; --- capacity guard: the round-robin mux reuses each hw sprite 7
        ;     emit-slots later. Don't emit if the sprite emitted 7 ago is
        ;     still on screen (Y gap < SPRSPAN); that would overwrite a
        ;     visible sprite. Cleanly DROP the overflow instead. Once >7
        ;     active fall in one SPRSPAN-line band, the surplus is skipped; the
        ;     player's own shots go first (bs_full below). ---
bs_room                         ; is a hw sprite free for this one?
        lda schBackBase         ; current write pointer (= base + entries emitted so far)
        sec                     ; set carry for subtraction
        sbc bsBase              ; A = number of entries emitted so far this frame
        cmp #7                  ; have we emitted a full hw round-robin cycle (hw sprites 1-7)?
        bcc bs_emit             ; <7 emitted -> a hw slot is free, safe to emit this sprite
        lda schBackBase         ; >=7 emitted: locate the entry from 7 slots ago (shares our hw sprite)
        sec                     ; set carry for subtraction
        sbc #7                  ; index = schBackBase - 7 (entry that last used this hw slot)
        tay                     ; Y = index of entry emitted 7 ago
        lda vsY,x               ; thisY (>= schY[7ago], Y-ascending)
        sec                     ; set carry for subtraction
        sbc schY,y              ; gap = thisY - Y of the prior user of this same hw slot
        cmp #SPRSPAN            ; gap >= SPRSPAN means old sprite has finished drawing, hw slot is free
        bcc bs_full             ; gap too small -> hw still busy -> make room or DROP
bs_emit                         ; safe to emit: no hw conflict; copy sprite fields to back schedule
        ; src slot = X (tmpSlot); dst = schBackBase
        ldy schBackBase         ; Y = destination index in back-buffer schedule arrays
        lda vsY,x               ; load virtual sprite Y coordinate
        sta schY,y              ; schY[dst] = vsY[slot] (Y position for mux to program $D001 etc.)
        lda vsXlo,x             ; load virtual sprite X position low byte
        sta schXlo,y            ; schXlo[dst] = vsXlo[slot] (low 8 bits of screen X)
        lda vsXhi,x             ; load virtual sprite X high bit (9th bit, 0 or 1)
        sta schXhi,y            ; schXhi[dst] = vsXhi[slot] (drives $D010 MSB register)
        lda vsColor,x           ; load virtual sprite color index (0-15)
        sta schColor,y          ; schColor[dst] = vsColor[slot] (mux writes to $D027-$D02E)
        lda vsPtr,x             ; shape of this sprite
        sta schPtr,y            ; the mux writes it to the sprite pointer
        inc schBackBase         ; advance write pointer to next schedule entry
bs_skip                         ; rejoin here for inactive slots and overflow-dropped sprites
        ldy sortJ               ; restore sortIdx position counter
        iny                     ; advance to next sorted virtual sprite
        jmp bs_loop             ; loop back to process remaining sprites
bs_end                          ; all 16 virtual sprite slots have been walked
        ; count = schBackBase - base
        lda schBackBase         ; final write pointer (= base + number of entries emitted)
        ldx schBack             ; which buffer was the back this frame?
        beq bs_cnt0             ; back==0: count = schBackBase directly (base was 0)
        sec                     ; back==1: must subtract base offset 16 to get true count
        sbc #NSLOTS             ; minus the start of buffer 1
bs_cnt0                         ; A = number of active sprite entries emitted into back buffer
        ldx schBack             ; reload back buffer index (A may have changed after SBC above)
        sta schCount,x          ; schCount[back] = entry count; mux_irq reads this next frame
        ; swap front
        lda schBack             ; load back buffer index
        sta schFront            ; promote back to front: mux_irq will read this list next frame
        rts                     ; schedule built and double-buffer swap complete; return

; no hw sprite left for slot X. Hide a plain player shot rather than an enemy,
; a boss piece or an enemy bullet: drop one of the last 7 entries and retry.
; Which shot goes alternates every frame, so shots flicker instead of vanishing.
bs_full                         ; band is full
        lda vsPtr,x             ; is it a side shot itself?
        cmp #SPR_SIDE           ; those go first
        beq bs_drop             ; yes: hide this one
        lda pwSpread            ; can there be side shots at all?
        beq bs_plain            ; no
        lda #7                  ; entries to look at
        sta bsTry               ; countdown
        ldy schBackBase         ; one past the newest entry
bs_side dey                     ; one entry older
        lda schPtr,y            ; its shape
        cmp #SPR_SIDE           ; a side shot?
        beq bs_shift            ; yes: take its place
        dec bsTry               ; all 7 checked?
        bne bs_side             ; no: keep looking
bs_plain                        ; none: a plain shot has to go
        lda #7                  ; entries to look at
        sta bsTry               ; countdown
        lda schBack             ; 0, 1, 0, 1... from frame to frame
        beq bs_newer            ; even frames: newest shot goes
        lda schBackBase         ; odd frames: oldest shot goes,
        sec                     ; even to make room for another shot
        sbc #7                  ; 7 entries back
        tay                     ; start there
bs_old  lda schPtr,y            ; its shape
        cmp #SPR_SHOT           ; a plain shot?
        beq bs_shift            ; yes: take its place
        iny                     ; one entry newer
        dec bsTry               ; all 7 checked?
        bne bs_old              ; no: keep looking
        beq bs_drop             ; none: drop this one after all
bs_newer                        ; search from the newest back
        cpx #6                  ; slots 0-5 are player shots
        bcc bs_drop             ; this one is a shot itself: drop it
        ldy schBackBase         ; one past the newest entry
bs_find dey                     ; one entry back
        lda schPtr,y            ; its shape
        cmp #SPR_SHOT           ; a plain shot?
        beq bs_shift            ; yes: take its place
        dec bsTry               ; no: keep looking
        bne bs_find             ; up to 7 back
bs_drop lda bossState           ; a boss on screen?
        beq bs_leave            ; no
        cpx #6                  ; is this one
        bcc bs_leave            ; a piece
        cpx #11                 ; of it?
        bcs bs_leave            ; no
        lda schBack             ; then a bullet goes: 0, 1, 0, 1...
        sta bsNth               ; newest or the one before, so they flicker
        lda #255                ; none found yet
        sta bsHit               ; remember
        lda #7                  ; entries to look at
        sta bsTry               ; countdown
        ldy schBackBase         ; one past the newest entry
bs_eb   dey                     ; one entry back
        lda schPtr,y            ; its shape
        cmp #SPR_EBUL           ; a bullet?
        bne bs_en               ; no
        sty bsHit               ; this one would do
        dec bsNth               ; the one we want?
        bmi bs_shift            ; yes: take its place
bs_en   dec bsTry               ; all 7 checked?
        bne bs_eb               ; no
        ldy bsHit               ; only one found?
        bpl bs_shift            ; take it
bs_leave
        jmp bs_skip             ; leave this one out
bs_shift                        ; close the gap, keeping the list in Y order
        iny                     ; next entry
        cpy schBackBase         ; past the end?
        bcs bs_shut             ; yes: gap closed
        lda schY,y              ; move it...
        sta schY-1,y            ; ...one entry down
        lda schXlo,y            ; move it...
        sta schXlo-1,y          ; ...one entry down
        lda schXhi,y            ; move it...
        sta schXhi-1,y          ; ...one entry down
        lda schColor,y          ; move it...
        sta schColor-1,y        ; ...one entry down
        lda schPtr,y            ; move it...
        sta schPtr-1,y          ; ...one entry down
        jmp bs_shift            ; next entry
bs_shut dec schBackBase         ; one entry fewer
        jmp bs_room             ; there is room now

; update_bullets: edge-based firing with charge state; move live bullets
; right; despawn past the right edge (X > 344 = $158).
update_bullets                  ; per-frame player bullet update: fire input, charge, move, despawn
        ; --- exploding player: no fire, reset charge, normal ship color ---
        lda playerState         ; load player state (0=ALIVE, 1=EXPLODE, 2=INVULN)
        cmp #PS_EXPLODE         ; is player currently in explosion animation?
        bne ub_input            ; not exploding: proceed to normal input handling
        lda #0                  ; zero for charge and edge-detector reset
        sta chargeTimer         ; clear charge accumulator (cannot hold-fire while exploding)
        sta prevSpace           ; clear previous-frame Space state (reset rising-edge detector)
        jsr restore_ship_color  ; revert ship color to normal (cancel any charge-feedback tint)
        jmp ub_move             ; skip all input; only move already-live player bullets
ub_input                        ; player is alive or invulnerable: process Space key for firing
        lda keyrow7             ; load CIA keyboard row-7 scan byte (cached by player_update)
        and #%00010000          ; Space, active-low: 0 = DOWN; isolate bit 4 (Space key, C64 matrix row 7)
        bne ub_up               ; bit high = Space NOT pressed this frame: go to release handler
        ; ---- Space DOWN this frame ----
        lda prevSpace           ; load previous-frame Space state (1 = was held, 0 = was up)
        bne ub_hold             ; already down -> charging; non-zero: held since last frame, not a new press
        jsr fire_normal_shot    ; rising edge (was up, now down): fire one normal shot immediately
        lda #0                  ; zero for charge reset after tap-fire
        sta chargeTimer         ; reset charge (a tap shot does not accumulate charge)
        jmp ub_downend          ; done with down-edge handling
ub_hold                         ; Space was already held last frame: accumulate charge each frame held
        lda chargeTimer         ; load current charge accumulator value
        cmp #CHARGE_MAX         ; has charge reached the cap?
        bcs ub_downend          ; capped; already at maximum charge: stop incrementing
        inc chargeTimer         ; increment charge accumulator (one unit per frame held)
        lda chargeTimer         ; just now
        cmp #CHARGE_THRESHOLD   ; enough for a beam?
        bne ub_downend          ; no
        jsr sfx_ready           ; ping
ub_downend                      ; common tail for Space-down: record state and show feedback
        lda #1                  ; value 1 = Space was down
        sta prevSpace           ; remember Space was down this frame (for next-frame edge detection)
        jsr charge_feedback     ; pulse ship color to reflect current charge level to player
        jmp ub_move             ; proceed to move existing live bullets
ub_up                           ; Space is UP this frame: check for a falling edge (release event)
        ; ---- Space UP this frame ----
        lda prevSpace           ; load previous-frame Space state
        beq ub_move             ; was already up -> nothing to do; no falling edge (no release) this frame
        lda chargeTimer         ; load accumulated charge
        cmp #CHARGE_THRESHOLD   ; did the player hold Space long enough to earn a beam?
        bcc ub_upclear          ; not enough charge -> no beam; charge too low: discard accumulation
        jsr fire_beam           ; charge met threshold on release: fire a charged beam shot
ub_upclear                      ; clear charge state on Space release (beam fired or charge discarded)
        lda #0                  ; zero for charge and edge-detector clear
        sta chargeTimer         ; reset charge accumulator to zero
        sta prevSpace           ; record Space is now up (for next frame's edge detection)
        jsr restore_ship_color  ; restore ship to normal color (cancel charge or ready-color feedback)
        jmp ub_move             ; proceed to move live bullets
ub_move                         ; move all live player bullets rightward; despawn those past right edge
        ; move all live bullets (slots 0..5) right by SHOT_SPEED; despawn past $158
        ldx #0                  ; start from slot 0 (first player bullet slot)
ub_mloop                        ; per-bullet movement loop over slots 0..5
        cpx #6                  ; all 6 player bullet slots checked?
        bcs ub_done             ; X >= 6: all slots processed, exit movement loop
        lda vsActive,x          ; is this bullet slot live?
        beq ub_mnext            ; slot inactive: skip movement for this slot
        lda vsVY,x              ; side shot of a spread?
        beq ub_right            ; no: straight
        clc                     ; clear carry for add
        adc vsY,x               ; drift up or down
        sta vsY,x               ; new height
        cmp #68                 ; reached the HUD?
        bcc ub_kill             ; yes: gone
        cmp #240                ; reached the ground?
        bcs ub_kill             ; yes: gone
        dec vsExplodeTimer,x    ; short range
        beq ub_kill             ; used up
ub_right                        ; everything flies right
        lda vsXlo,x             ; load bullet X lo byte for movement
        clc                     ; clear carry for 16-bit addition
        adc #SHOT_SPEED         ; move right
        sta vsXlo,x             ; store updated X lo byte
        lda vsXhi,x             ; load X hi byte for carry propagation
        adc #0                  ; propagate carry into hi byte (handles 16-bit crossing of 256-px boundary)
        sta vsXhi,x             ; store updated X hi byte
        ; despawn if X > 344 ($158): hi>=2, or (hi==1 and lo>=$59)
        lda vsXhi,x             ; load X hi byte to test right-edge conditions
        cmp #2                  ; hi >= 2 means X >= 512: well past the right edge
        bcs ub_kill             ; hi >= 2: definitely off-screen right, despawn bullet
        cmp #1                  ; is hi == 0?
        bcc ub_mnext            ; hi==0 -> on screen; X < 256, bullet still on visible playfield
        lda vsXlo,x             ; hi == 1: check lo to see if X >= $159 (345 px, past right edge)
        cmp #$59                ; compare lo against $59 (X = $0159 = 345, just past the 344 boundary)
        bcc ub_mnext            ; lo < $59: X = $0100+lo < 345, bullet still on screen
ub_kill                         ; bullet has passed right edge: deactivate and park it
        lda #0                  ; zero = inactive
        sta vsActive,x          ; clear active flag: bullet removed from play
        lda #0                  ; zero for the beam flag
        sta vsExpand,x          ; clear beam flag to avoid stale pierce state on slot reuse
        lda #255                ; park (sorts last); Y=255 sentinel
        sta vsY,x               ; Y=255 pushes slot to end of multiplexer sort order
ub_mnext                        ; advance to next player bullet slot
        inx                     ; X++ (slot 0->1->2->3->4->5)
        jmp ub_mloop            ; loop back to process next slot
ub_done                         ; all player bullet slots processed
        rts                     ; return to main_loop

; spawn_player_bullet: find free slot 0..5, spawn at ship nose using
; bulColor / bulExpand. Plays sfx_fire. No-op if no free slot.
spawn_player_bullet             ; entry: find free player bullet slot and spawn bullet at ship nose
        ldx #0                  ; begin linear search from slot 0 (first player bullet slot)
spb_find                        ; scan for a free (inactive) slot
        cpx #6                  ; all 6 player bullet slots checked?
        bcs spb_full            ; none free
        lda vsActive,x          ; is this slot already in use?
        beq spb_do              ; active==0: this slot is free, use it
        inx                     ; slot occupied: try the next one
        jmp spb_find            ; loop back to check next slot
spb_do                          ; free slot found at X: initialise and activate the bullet
        lda player_x            ; load player ship X position low byte
        clc                     ; clear carry for 16-bit addition
        adc #24                 ; +24 px right of ship origin: places bullet at the ship's right nose
        sta vsXlo,x             ; store bullet spawn X lo byte
        lda player_x_hi         ; load player X high byte (9-bit X)
        adc #0                  ; propagate carry from lo addition into hi byte
        sta vsXhi,x             ; store bullet spawn X hi byte
        lda player_y            ; load player ship Y position
        clc                     ; clear carry for addition
        adc #8                  ; +8 px below ship Y origin: vertically centres bullet on sprite
        sta vsY,x               ; store bullet spawn Y coordinate
        lda bulColor            ; load caller-set bullet color (yellow for normal; beam color for charged)
        sta vsColor,x           ; assign color to this bullet's virtual sprite slot
        lda bulExpand           ; load caller-set beam flag (0=normal, 1=charged beam)
        sta vsExpand,x          ; 0=non-piercing normal shot; 1=charged beam (check_hits tests this)
        clc                     ; clear carry for add
        adc #SPR_SHOT           ; SPR_BEAM is the next block
        sta vsPtr,x             ; shot or beam shape
        lda #1                  ; active flag value
        sta vsActive,x          ; mark slot as live (bullet is now active and will be moved)
        lda #0                  ; straight, no drift
        sta vsVY,x              ; (spread_shots changes it)
        lda bulExpand           ; a beam?
        beq spb_shot            ; no
        jmp sfx_beam            ; its own sound (returns for us)
spb_shot
        jsr sfx_fire            ; laser
spb_none                        ; no free slot found (or bullet just spawned): return either way
        rts                     ; return to fire_normal_shot or fire_beam
spb_full
        jmp take_side           ; use a side shot's slot if there is one

fire_normal_shot                ; set up a normal (yellow, non-piercing) bullet then spawn it
        lda #7                  ; yellow; sprite color index 7 = yellow on C64
        sta bulColor            ; set bullet color to yellow for normal tap-fire shot
        lda #0                  ; zero = no expansion, non-piercing
        sta bulExpand           ; 0 = plain shot: normal shape, no piercing
        jsr spawn_player_bullet ; the straight one
        jmp spread_shots        ; two more with the spread pickup (returns for us)

fire_beam                       ; set up a charged beam (BEAM_COLOR, piercing) bullet then spawn it
        lda #BEAM_COLOR         ; load beam color constant (distinctive color, different from normal)
        sta bulColor            ; set bullet color to charged-beam color
        lda #1                  ; 1 = charged beam
        sta bulExpand           ; picks the beam shape; check_hits lets it pierce
        jsr spawn_player_bullet ; find a free slot and spawn the beam bullet at the ship nose
        rts                     ; return to update_bullets

; charge_feedback: pulse SP0COL while charging, steady READY at threshold.
charge_feedback                 ; update player ship sprite color to reflect charge state
        lda chargeTimer         ; load current charge accumulator value
        cmp #CHARGE_THRESHOLD   ; has charge reached the beam-fire threshold?
        bcs cf_ready            ; charge at or above threshold: show steady READY color
        lda chargeTimer         ; reload charge (cmp does not leave chargeTimer in A)
        and #%00001000          ; ~8-frame pulse; bit 3 toggles every 8 frames -> ~3 Hz blink at 50fps
        bne cf_alt              ; bit 3 set: show alternate (charging-color) phase
        lda #SHIP_COLOR_NORMAL  ; bit 3 clear: normal-color phase of the pulse blink
        sta SP0COL              ; write normal color to sprite-0 color register
        rts                     ; return; ship shows normal color this frame
cf_alt                          ; alternate blink phase: indicate charge is accumulating
        lda #SHIP_COLOR_CHARGE  ; load charging color (e.g. orange): pulse to show charge building
        sta SP0COL              ; write charging color to sprite-0 color register
        rts                     ; return; ship shows charging color this frame
cf_ready                        ; charge at or above threshold: display steady ready-to-fire indicator
        lda #SHIP_COLOR_READY   ; load ready color (e.g. cyan): beam is primed to release
        sta SP0COL              ; write ready color to sprite-0 color register; held steady (no blink)
        rts                     ; return; ship shows READY color until Space is released or charge lost

restore_ship_color              ; reset player ship sprite color to default (cancel all charge feedback)
        lda #SHIP_COLOR_NORMAL  ; load normal (uncharged, non-flashing) ship color
        sta SP0COL              ; write to sprite 0 color register ($D027)
        rts                     ; return to caller

; ---------------------------------------------------------------------
; check_hits: each live bullet (0..5) vs each alive enemy (6..10).
; bounding box |dX|<HITW and |dY|<HITH -> bullet despawns, enemy explodes.
; X = bullet slot, Y = enemy slot.
; ---------------------------------------------------------------------
check_hits                      ; entry: test every live bullet against every alive enemy/boss piece
        ldx #0                  ; start outer (bullet) loop at slot 0
ch_bloop                        ; top of outer loop: iterate bullet slots 0..5
        cpx #6                  ; all 6 bullet slots checked?
        bcc ch_notdone1         ; X < 6: still have bullet slots to check
        jmp ch_done             ; all bullet slots tested: exit routine
ch_notdone1                     ; trampoline (bcc above cannot reach ch_done directly)
        lda vsActive,x          ; is bullet slot X live?
        bne ch_notbnext1        ; bullet active: proceed to test against enemies
        jmp ch_bnext            ; bullet slot empty: skip to next bullet slot
ch_notbnext1                    ; trampoline
        ldy #6                  ; start inner (enemy) loop at slot 6
ch_eloop                        ; top of inner loop: iterate enemy/boss slots 6..10
        cpy #11                 ; all 5 enemy slots (6-10) checked for this bullet?
        bcc ch_notbnext2        ; Y < 11: still have enemy slots to check
        jmp ch_bnext            ; all enemy slots checked for this bullet: advance to next bullet
ch_notbnext2                    ; trampoline
        lda vsActive,y          ; is enemy slot Y active?
        bne ch_notenext1        ; enemy slot active: proceed to collision test
        jmp ch_enext            ; enemy slot empty: skip to next enemy slot
ch_notenext1                    ; trampoline
        lda vsState,y           ; load enemy state (0=alive/collidable, 1=exploding)
        beq ch_state0           ; state 0: alive and collidable, run hit test
        jmp ch_enext            ; enemy already exploding; already dying: cannot be hit again
ch_state0                       ; enemy is alive: compute bounding-box overlap
        ; --- 16-bit dX = enemyX - bulletX ---
        ; Sprite X is 9-bit (vsXhi:vsXlo). Compute signed 16-bit difference, negate if negative
        ; to obtain |dX|. If |dX| >= HITW the sprites miss horizontally.
        lda vsXlo,y             ; load enemy X lo byte for subtraction
        sec                     ; set carry before SBC (required for correct 16-bit borrow)
        sbc vsXlo,x             ; dX_lo = enemyXlo - bulletXlo
        sta chDlo               ; save dX lo byte to scratch variable
        lda vsXhi,y             ; load enemy X hi byte
        sbc vsXhi,x             ; dX_hi = enemyXhi - bulletXhi - borrow (full 16-bit subtract)
        sta chDhi               ; save dX hi byte; N flag set if result negative (enemy left of bullet)
        bpl ch_xpos             ; dX >= 0; N clear: enemy to the right of bullet, no negation needed
        ; negate 16-bit
        ; dX was negative (enemy left of bullet): two's-complement negate to obtain |dX|
        lda #0                  ; prepare to negate lo byte: 0 - chDlo
        sec                     ; set carry so SBC acts as proper two's-complement negate
        sbc chDlo               ; negate lo byte: sets borrow if chDlo was non-zero
        sta chDlo               ; store |dX| lo byte
        lda #0                  ; prepare to negate hi byte
        sbc chDhi               ; negate hi = 0 - chDhi - borrow; completes 16-bit two's-complement negate
        sta chDhi               ; store |dX| hi byte; chDhi:chDlo = |enemyX - bulletX|
ch_xpos                         ; |dX| is now unsigned in chDhi:chDlo
        lda chDhi               ; load |dX| high byte
        bne ch_enext            ; |dX| >= 256 -> no hit; hi != 0 means X separation >= 256 px (wide miss)
        lda chDlo               ; hi==0: |dX| fits in 8 bits, load lo for threshold compare
        cmp #HITW               ; compare |dX| against hit-box half-width constant
        bcs ch_enext            ; |dX| >= HITW -> no hit; sprites too far apart horizontally
        ; --- 8-bit |dY| = |enemyY - bulletY| ---
        ; Y is 8-bit (VIC-II sprite Y is 0-255): single-byte absolute difference is sufficient.
        lda vsY,y               ; load enemy sprite Y position (8-bit)
        sec                     ; set carry for 8-bit subtraction
        sbc vsY,x               ; dY = enemyY - bulletY (signed 8-bit result in A)
        bpl ch_ypos             ; result >= 0: dY already positive, no negation needed
        eor #$ff                ; flip all bits (one's complement; first step of two's-complement abs)
        clc                     ; clear carry before +1
        adc #1                  ; two's complement abs; +1 completes negation -> A = |dY|
ch_ypos                         ; |dY| now in A (always non-negative)
        cmp #HITH               ; compare |dY| against hit-box half-height constant
        bcs ch_enext            ; |dY| >= HITH -> no hit; sprites too far apart vertically
        ; --- HIT ---
        ; Both axes within bounds: |dX| < HITW and |dY| < HITH -> bounding boxes overlap -> collision
        lda bossState           ; boss on screen?
        beq ch_enemy            ; no: this is a regular enemy
        jsr boss_hit            ; damage by weak point; uses up the bullet
        jmp ch_bnext            ; next bullet
ch_enemy                        ; regular enemy hit
        jsr new_hit             ; does it die?
        bcc ch_kill             ; yes
        beq ch_enext            ; no, and the shot flies on
        lda #0                  ; no, but the shot
        beq ch_used             ; is used up (always)
ch_kill
        jsr kill_enemy_y        ; explode enemy Y + score
        lda vsExpand,x          ; beam?
        bne ch_enext            ; it survives: test the next enemy
ch_used sta vsActive,x          ; the shot is gone (A = 0)
        lda #255                ; off-screen Y
        sta vsY,x               ; park it (sorts last)
        jmp ch_bnext            ; this bullet consumed -> next bullet
ch_enext                        ; inner loop advance: try next enemy slot
        iny                     ; Y++ (slot 6->7->8->9->10)
        jmp ch_eloop            ; test this bullet against the next enemy slot
ch_bnext                        ; outer loop advance: try next bullet slot
        inx                     ; X++ (slot 0->1->2->3->4->5)
        jmp ch_bloop            ; test next bullet against all enemy slots
ch_done                         ; all bullet/enemy pair checks complete
        rts                     ; return to main_loop

; kill_enemy_y: Y = enemy slot. Explode + SFX, then combo_kill (points, pickup).
; Preserves X and Y.
kill_enemy_y                    ; entry: put enemy slot Y into exploding state and award score
        lda #1                  ; explosion state value = 1
        sta vsState,y           ; set enemy into exploding state (locks out collision and movement)
        lda #EXPLODE_FRAMES     ; load explosion animation duration constant
        sta vsExplodeTimer,y    ; start explosion countdown; slot freed when this reaches 0
        lda #EXPLODE_COLOR      ; load explosion color constant (bright flash, e.g. white)
        sta vsColor,y           ; switch enemy sprite to explosion color
        jsr ne_burn             ; a minelayer has two halves
        lda vsPattern,y         ; what was it?
        jsr ne_bang             ; its explosion
        jmp combo_kill          ; points and pickup
; =====================================================================
;  SCROLL STEP  (once per frame)
;  - always: build a slice of the back buffer
;  - fine_x 7..1: just decrement and set $D016
;  - fine_x 0:    flip buffers, reset fine to 7, reset build_row
; =====================================================================
scroll_step                         ; entry point: called once per frame from scroll_irq
        jsr build_back_slice        ; spread the heavy work every frame; rebuild ROWS_PER_FRAME rows of back buffer

        dec fine_x                  ; count down 7..0; underflow to $FF signals a full 8-pixel char-step
        bpl just_set_fine           ; result ≥ 0 (fine_x now 0..6): fine frame — return so split_irq ORs fine_x into $D016

        ; --- coarse frame: flip to freshly-built back buffer ----------
        ; fine_x decremented through 0 to $FF (N=1): 8 pixel-steps done = one full character-column scrolled
        jsr flip_buffers            ; swap D018 to point VIC-II at back buffer; toggle front_is_a flag
        jsr shift_color_ram         ; bring color RAM in line (sliced below*)
        jsr inject_color_column     ; paint fresh tile colors into the new rightmost color-RAM column
        jsr advance_map             ; step zp_map 25 bytes forward, wrap at map_end, refresh right-col cache

        lda #7                      ; restart fine-scroll: 8 pixel-steps per character column width
        sta fine_x                  ; reset countdown so next 8 frames produce fine_x 7..0 again
        lda #2                      ; rows 0-1 are the static HUD — never rebuilt by scroll engine
        sta build_row               ; reset back-buffer row cursor to row 2 for this char-step

just_set_fine                       ; branch target for fine-scroll frames (coarse path falls through above)
        rts                         ; return to split_irq, which ORs fine_x into $D016 bits 0-2

; =====================================================================
;  BUILD BACK SLICE
;  Build ROWS_PER_FRAME rows of the back buffer as:
;     back[row][0..38] = front[row][1..39]      (shift left one col)
;     back[row][39]    = map column tile for row (fresh right edge)
;  build_row tracks progress 0..24 across the char-step.
; =====================================================================
build_back_slice                    ; builds up to ROWS_PER_FRAME rows of the back buffer per call
        lda #ROWS_PER_FRAME         ; per-frame row budget (e.g. 4); limits CPU time spent here each frame
        sta rpf_left                ; store budget into down-counter
bbs_loop                            ; top of per-row build loop; runs up to ROWS_PER_FRAME times
        ldx build_row               ; X = next row to build (2..24, advancing across the 8-frame char-step)
        cpx #25                     ; have all 25 playfield rows been rebuilt for this char-step?
        bcs bbs_done                ; yes: exit early even if budget remains (no more work to do)

        ; zp_fsrc = front row base, zp_bdst = back row base
        jsr front_row_addr          ; set zp_fsrc -> front-buffer row X (reads front_is_a to pick BUF_A or BUF_B)
        jsr back_row_addr           ; set zp_bdst -> back-buffer row X (opposite buffer to front)

        ; back[0..38] = front[1..39]
        ldx #0                      ; copy-loop column index; runs 0..38 (39 columns)
bbs_col                             ; inner loop: shift one character-column left across 39 dest cells
        ldy bbs_srcidx,x            ; y = col+1 (1..39): source column in front buffer (one right of dest)
        lda (zp_fsrc),y             ; read front-buffer tile at [build_row, col+1]
        ldy bbs_dstidx,x            ; y = col (0..38): destination column in back buffer
        sta (zp_bdst),y             ; write tile into back buffer at [build_row, col] — one-column left shift
        inx                         ; advance column index
        cpx #39                     ; copied all 39 columns (produces dest cols 0..38)?
        bne bbs_col                 ; no: continue copy loop

        ; back[39] = cached right-edge tile for this row
        ldx build_row               ; restore row index (bbs_col loop overwrote X with value 39)
        lda map_rightcol_cache,x    ; fetch pre-cached new map tile for this row's right edge
        ldy #39                     ; rightmost character column index
        sta (zp_bdst),y             ; place new map tile at column 39 of the back buffer row

        inc build_row               ; advance row cursor so next call starts on the following row
        dec rpf_left                ; consume one unit of this frame's row budget
        bne bbs_loop                ; budget not exhausted: build another row this frame
bbs_done                            ; exit: either budget spent or all 25 rows rebuilt
        rts                         ; return to scroll_step

rpf_left !byte ROWS_PER_FRAME       ; per-frame row budget down-counter (re-initialized each call from constant)

; index tables for the column copy (avoids inx/iny juggling above)
bbs_srcidx !for c,0,38 { !byte c+1 }  ; 39 bytes: source offsets 1,2,...,39 — front col (dest+1)
bbs_dstidx !for c,0,38 { !byte c }    ; 39 bytes: dest offsets 0,1,...,38 — back col (shift target)

; =====================================================================
;  FLIP BUFFERS: point VIC at the back buffer, swap front/back flag
; =====================================================================
flip_buffers                        ; swap double-buffer: freshly-built back becomes the visible front
        lda front_is_a              ; non-zero = BUF_A currently visible; zero = BUF_B currently visible
        beq fb_make_a_front         ; BUF_B is front: swap to make BUF_A front
        ; A is front -> show B
        lda #D18_B                  ; D018 value: VIC screen -> BUF_B ($3800), charset stays at $2000
        sta VICMEM                  ; write $D018: VIC-II reads screen data from BUF_B on next raster
        lda #0                      ; clear flag: BUF_B is now front (visible); BUF_A is now back (rebuilding)
        sta front_is_a              ; update front-buffer flag
        rts                         ; return; VIC-II shows BUF_B from next frame
fb_make_a_front                     ; branch target: BUF_B was front, now make BUF_A front
        lda #D18_A                  ; D018 value: VIC screen -> BUF_A ($0400), charset at $2000
        sta VICMEM                  ; write $D018: VIC-II reads screen data from BUF_A on next raster
        lda #1                      ; set flag: BUF_A is now front (visible); BUF_B is now back (rebuilding)
        sta front_is_a              ; update front-buffer flag
        rts                         ; return; VIC-II shows BUF_A from next frame

; =====================================================================
;  ADDRESS HELPERS
;  front_row_addr: zp_fsrc = (front buffer) + row*40, row in X
;  back_row_addr:  zp_bdst = (back  buffer) + row*40, row in X
; =====================================================================
front_row_addr                      ; sets zp_fsrc to the row-X base address of whichever buffer is front
        lda front_is_a              ; check which buffer is front (non-zero = BUF_A, zero = BUF_B)
        bne fra_a                   ; non-zero: BUF_A is front, take A path
        ; front = B
        lda bufb_lo,x               ; BUF_B row X base address lo byte from pre-computed row table
        sta zp_fsrc                 ; store lo to ZP source pointer
        lda bufb_hi,x               ; BUF_B row X base address hi byte
        sta zp_fsrc+1               ; store hi; zp_fsrc now points at BUF_B row X
        rts                         ; return with zp_fsrc set to front-buffer (BUF_B) row X
fra_a                               ; branch target: BUF_A is the current front buffer
        lda bufa_lo,x               ; BUF_A row X base address lo byte from pre-computed row table
        sta zp_fsrc                 ; store lo to ZP source pointer
        lda bufa_hi,x               ; BUF_A row X base address hi byte
        sta zp_fsrc+1               ; store hi; zp_fsrc now points at BUF_A row X
        rts                         ; return with zp_fsrc set to front-buffer (BUF_A) row X

back_row_addr                       ; sets zp_bdst to the row-X base address of whichever buffer is back
        lda front_is_a              ; back is always the buffer opposite to front
        bne bra_back_is_b           ; non-zero: BUF_A is front, so back = BUF_B
        ; front = B -> back = A
        lda bufa_lo,x               ; BUF_A row X base lo byte (BUF_A is the hidden back buffer here)
        sta zp_bdst                 ; store lo to ZP dest pointer
        lda bufa_hi,x               ; BUF_A row X base hi byte
        sta zp_bdst+1               ; store hi; zp_bdst now points at BUF_A row X (back buffer)
        rts                         ; return with zp_bdst set to back-buffer (BUF_A) row X
bra_back_is_b                       ; branch target: BUF_A is front, so BUF_B is the hidden back buffer
        lda bufb_lo,x               ; BUF_B row X base lo byte
        sta zp_bdst                 ; store lo to ZP dest pointer
        lda bufb_hi,x               ; BUF_B row X base hi byte
        sta zp_bdst+1               ; store hi; zp_bdst now points at BUF_B row X (back buffer)
        rts                         ; return with zp_bdst set to back-buffer (BUF_B) row X

; =====================================================================
;  COLOR RAM SHIFT  (sliced)  -- not needed: colors are fixed per row, rock uses only BGCOL1/2
;  For now color is uniform per tile, so we don't truly need to shift;
;  we keep a stub that maintains a static colored floor/sky split.
; =====================================================================
shift_color_ram                     ; stub: color-RAM left-shift not yet implemented
        rts                         ; (stage 1.5: color handled statically)

inject_color_column                 ; stub: right-edge color-column injection not yet implemented
        rts                         ; returns immediately; color RAM stays as initialized by fill_front_from_map

; =====================================================================
;  MAP ADVANCE + RIGHT-COLUMN CACHE
;  We cache the 25 tiles of the column that will appear on the right edge
;  so build_back_slice can read them by row index cheaply.
; =====================================================================
advance_map                         ; step map pointer one column forward, wrap at map_end, refresh cache
        jsr terr_visible        ; the cached column just came on screen
        jsr tu_draw             ; wipe or turn a turret
        ; advance zp_map by 25 (one column), wrap at map_end
        clc                         ; clear carry for 16-bit pointer addition
        lda zp_map                  ; load map pointer lo byte
        adc #25                     ; advance 25 bytes = one full map column (25 tile entries, one per row)
        sta zp_map                  ; store updated lo byte
        lda zp_map+1                ; load map pointer hi byte
        adc #0                      ; propagate carry from lo-byte addition into hi byte
        sta zp_map+1                ; store updated hi byte; zp_map now points at the next map column
        lda zp_map+1                ; reload hi byte for boundary comparison
        cmp #>map_end               ; compare hi byte against map_end hi byte
        bcc am_cache                ; hi < map_end hi: still inside map data, no wrap needed
        bne am_wrap                 ; hi > map_end hi: past end of map, wrap unconditionally
        lda zp_map                  ; hi bytes equal: compare lo bytes to detect exact or over boundary
        cmp #<map_end               ; compare lo byte against map_end lo byte
        bcc am_cache                ; lo < map_end lo: still inside map, no wrap
am_wrap                             ; zp_map has reached or passed map_end: loop level map seamlessly
        lda #<map_data              ; lo byte of map_data start address
        sta zp_map                  ; reset map pointer lo to map start
        lda #>map_data              ; hi byte of map_data start address
        sta zp_map+1                ; reset map pointer hi; map loops back to column 0
am_cache                            ; zp_map is valid and in-range; cache its 25 tiles for right-edge use
        jsr cache_right_column      ; read 25 tiles from (zp_map) into map_rightcol_cache[0..24]
        rts                         ; return; zp_map -> next column, right-col cache is fresh

cache_right_column
        ldy #24                 ; 25 rows
crc_loop
        lda (zp_map),y          ; stars and ground
        sta map_rightcol_cache,y; into the cache
        dey                     ; next row
        bpl crc_loop            ; all rows
        jmp terr_column         ; rock over it (returns for us)

map_rightcol_cache                  ; 25-byte right-edge tile cache; one entry per playfield row
        !fill 25, 0                 ; initialized to zero; refreshed by cache_right_column each coarse step

; =====================================================================
;  INITIAL FILL: BUF_A from first 40 map columns; cache col 40
; =====================================================================
fill_front_from_map                 ; fills all 40 columns of BUF_A from map_data and populates color RAM
        jsr terr_reset          ; open sky: the first 40 columns have no rock
        lda #<map_data              ; lo byte of map_data base address
        sta zp_map                  ; set map pointer lo = start of map data (column 0)
        lda #>map_data              ; hi byte of map_data base address
        sta zp_map+1                ; set map pointer hi; zp_map -> map column 0

        lda #0                      ; outer loop starts at column 0
        sta ff_col                  ; reset column counter (outer loop: columns 0..39)
ff_col_loop                         ; outer loop: iterate over all 40 screen columns
        lda #0                      ; inner loop starts at row 0
        sta ff_row                  ; reset row counter (inner loop: rows 0..24)
ff_row_loop                         ; inner loop: fill one cell [ff_row, ff_col] of BUF_A and color RAM
        ldx ff_row                  ; load current row index for address table lookup
        lda bufa_lo,x               ; BUF_A row ff_row base address lo byte (pre-computed table)
        sta zp_dst                  ; store to destination pointer lo
        lda bufa_hi,x               ; BUF_A row ff_row base address hi byte
        sta zp_dst+1                ; store to destination pointer hi; zp_dst -> BUF_A row ff_row
        lda zp_dst                  ; reload pointer lo to add column offset
        clc                         ; clear carry before column offset addition
        adc ff_col                  ; add current column (0..39) to reach cell [ff_row, ff_col]
        sta zp_dst                  ; store updated lo byte
        bcc ff_nohi                 ; no carry: page boundary not crossed, hi byte unchanged
        inc zp_dst+1                ; carry: advance across 256-byte page boundary
ff_nohi                             ; zp_dst now points at BUF_A cell [ff_row, ff_col]
        ldy ff_row                  ; Y = row index within map column (25 bytes/column, indexed by row)
        lda (zp_map),y              ; load map tile for row ff_row from current column at zp_map
        ldy #0                      ; column offset already baked into zp_dst; use offset 0
        sta (zp_dst),y              ; write map tile into BUF_A at [ff_row, ff_col]

        ; color RAM: static sky/floor split
        ldx ff_row                  ; load row index for color-RAM address table lookup
        lda crow_lo,x               ; color-RAM row ff_row base address lo byte
        sta zp_dst                  ; reuse zp_dst for color-RAM pointer lo
        lda crow_hi,x               ; color-RAM row ff_row base address hi byte
        sta zp_dst+1                ; store color-RAM pointer hi; zp_dst -> color-RAM row ff_row
        lda zp_dst                  ; reload color-RAM pointer lo to add column offset
        clc                         ; clear carry before addition
        adc ff_col                  ; add column offset to reach color-RAM cell [ff_row, ff_col]
        sta zp_dst                  ; store updated lo byte
        bcc ff_cnohi                ; no carry: hi byte unchanged
        inc zp_dst+1                ; carry: advance across page boundary in color RAM space
ff_cnohi                            ; zp_dst now points at color-RAM cell [ff_row, ff_col]
        ldx ff_row                  ; reload row index (previous arithmetic may have clobbered X)
        lda floor_color_tbl,x       ; look up sky/floor split color for this row (table encodes split)
        ldy #0                      ; column offset already in zp_dst; use offset 0
        sta (zp_dst),y              ; write color attribute into color RAM at [ff_row, ff_col]

        inc ff_row                  ; advance row counter
        lda ff_row                  ; load updated row counter
        cmp #25                     ; processed all 25 rows of this column?
        bne ff_row_loop             ; no: continue inner loop

        clc                         ; clear carry for 16-bit map pointer advance
        lda zp_map                  ; load map pointer lo byte
        adc #25                     ; advance 25 bytes = one full map column
        sta zp_map                  ; store updated lo byte
        lda zp_map+1                ; load map pointer hi byte
        adc #0                      ; propagate carry from lo addition
        sta zp_map+1                ; store updated hi byte; zp_map -> next column

        inc ff_col                  ; advance column counter
        lda ff_col                  ; load updated column counter
        cmp #40                     ; filled all 40 screen columns?
        bne ff_col_loop             ; no: continue outer loop

        jsr cache_right_column      ; cache column 40 for first right edge
        rts                         ; BUF_A filled; color RAM initialized; scroll engine ready
ff_col !byte 0                      ; outer loop counter: column currently being filled (0..39)
ff_row !byte 0                      ; inner loop counter: row currently being filled (0..24)

; =====================================================================
;  COPY BUFFER A -> BUFFER B  (one-time at init so both start equal)
;  WARNING: zp_fsrc ($F7) and zp_bdst ($F5) are shared with the raster
;  IRQ. Caller MUST mask IRQs (sei before / cli after) — a past bug let
;  the IRQ fire mid-copy and corrupt these ZP pointers, trashing title
;  sprites stored at $3C00 inside BUF_B's memory page.
; =====================================================================
copy_a_to_b                         ; one-time init: clone BUF_A ($0400) into BUF_B ($3800)
        lda #<BUF_A                 ; lo byte of BUF_A = $00 (BUF_A base = $0400)
        sta zp_fsrc                 ; set source pointer lo; shared ZP — caller must hold sei
        lda #>BUF_A                 ; hi byte of BUF_A = $04
        sta zp_fsrc+1               ; set source pointer hi; zp_fsrc -> $0400
        lda #<BUF_B                 ; lo byte of BUF_B = $00 (BUF_B base = $3800)
        sta zp_bdst                 ; set dest pointer lo
        lda #>BUF_B                 ; hi byte of BUF_B = $38
        sta zp_bdst+1               ; set dest pointer hi; zp_bdst -> $3800
        ldx #4                      ; 4 pages covers 1000 bytes (+pad)
        ldy #0                      ; byte index within current 256-byte page
cab_loop                            ; page-copy loop: 4 outer iterations × 256 inner = 1024 bytes copied
        lda (zp_fsrc),y             ; read byte from BUF_A at page offset Y
        sta (zp_bdst),y             ; write same byte to BUF_B at same offset
        iny                         ; advance byte index within page
        bne cab_loop                ; inner loop: 256 bytes (Y wraps $FF->$00; bne catches that as exit)
        inc zp_fsrc+1               ; advance source pointer to next 256-byte page of BUF_A
        inc zp_bdst+1               ; advance dest pointer to next 256-byte page of BUF_B
        dex                         ; one fewer page remaining
        bne cab_loop                ; outer loop: copy all 4 pages (1024 bytes covers 1000-byte screen + pad)
        rts                         ; done: BUF_A ($0400-$07FF) cloned into BUF_B ($3800-$3BFF)

; =====================================================================
;  SPRITE INIT  (one-time)
;   sprite 0 = player ship (multicolor), sprites 1-7 = the multiplexer (multicolor)
;   pointers MUST be set in BOTH screen buffers.
; =====================================================================
SPENA   = $d015              ; sprite enable register: bit N = hw sprite N on/off
SPMC    = $d01c              ; sprite multicolor select: bit N = hw sprite N uses multicolor (3-color)
XXPAND  = $d01d              ; sprite X-expand: bit N = hw sprite N doubled horizontally
YXPAND  = $d017              ; sprite Y-expand: bit N = hw sprite N doubled vertically
SPBGPR  = $d01b              ; sprite-background priority: bit N set = sprite N behind background
SPMC0   = $d025              ; shared sprite multicolor 0 (bit-pair 01 color, all MCM sprites)
SPMC1   = $d026              ; shared sprite multicolor 1 (bit-pair 11 color, all MCM sprites)
SP0COL  = $d027              ; sprite 0 color register (bit-pair 10 in MCM; only color in hi-res)
SP1COL  = $d028              ; sprite 1 color register

PLAYER_PTR = 208             ; $3400 / 64
SHIELD_PTR = PLAYER_PTR+1    ; the ship with its shield
SPR_PICK   = pk_spread/64    ; 4 pickup shapes: spread, speed, shield, bonus
SPR_SIDE   = SPR_PICK+4      ; side shot of a spread
; shapes of the multiplexed sprites: blocks from spr_shot on, in this order
SPR_NOSE   = spr_nose/64       ; enemies of stages 4 and up
SPR_BARGE  = spr_barge/64      ; 2 frames
SPR_MINE   = spr_mine/64       ; 2 frames
SPR_SPLIT  = spr_split/64      ; 2 frames
SPR_HALF   = spr_half/64       ; upper, lower
SPR_GUARD  = spr_guard/64      ; 2 frames, 2 more without the shield
SPR_SHOT   = spr_shot/64
SPR_BEAM   = SPR_SHOT+1
SPR_EBUL   = SPR_SHOT+2
SPR_DART   = SPR_SHOT+3
SPR_DART2  = SPR_SHOT+4
SPR_WEAV   = SPR_SHOT+5
SPR_WEAV2  = SPR_SHOT+6
SPR_SPIN   = SPR_SHOT+7
SPR_SPIN2  = SPR_SHOT+8
SPR_SEEK   = SPR_SHOT+9
SPR_SEEK2  = SPR_SHOT+10
SPR_RAM    = SPR_SHOT+11
SPR_RAM2   = SPR_SHOT+12
SPR_EXP    = SPR_SHOT+13
SPR_EXP2   = SPR_SHOT+14
SPR_EXP3   = SPR_SHOT+15
SPR_BTOP   = SPR_SHOT+16
SPR_BRUP   = SPR_SHOT+17
SPR_BCORE  = SPR_SHOT+18
SPR_BCORE2 = SPR_SHOT+19
SPR_BRLO   = SPR_SHOT+20
SPR_BBOT   = SPR_SHOT+21

init_sprites                        ; one-time sprite hardware init; must run after BUF_A and BUF_B are set up
        ; --- sprite 0 (player) pointer in both buffers ---
        lda #PLAYER_PTR             ; 208 = $3400/64
        sta BUF_A+$3f8              ; set sprite-0 pointer in BUF_A sprite table ($07F8); player shape at $3400
        sta BUF_B+$3f8              ; same in BUF_B ($3BF8); BOTH buffers must agree so buffer flip keeps player visible
        ; --- sprites 1..7 start on a valid shape, both buffers ---
        lda #SPR_SHOT           ; any valid shape: the mux sets the real one
        ldx #1                      ; start at slot 1 (slot 0 is always the player ship)
ip_loop                             ; loop: write the shape pointer into sprite slots 1..7 in both buffers
        sta BUF_A+$3f8,x            ; set sprite-pointer byte in BUF_A table for hw sprite X ($07F9-$07FF)
        sta BUF_B+$3f8,x            ; same in BUF_B ($3BF9-$3BFF); must match BUF_A so flip is transparent
        inx                         ; next sprite slot
        cpx #8                      ; filled all 8 slots (0 done before loop; 1-7 done here)?
        bne ip_loop                 ; no: continue

        lda #%11111111              ; enable all 8 sprites
        sta SPENA                   ; $D015: all 8 hardware sprites active (player + 7 mux-able slots)
        lda #%11111111              ; all sprites multicolor
        sta SPMC                ; yellow and red are shared, the third color is per sprite
        ; --- no expansion, sprites in front of background ---
        lda #0                      ; zero = disabled for all expansion and priority registers
        sta XXPAND                  ; $D01D: no horizontal 2x expansion on any sprite
        sta YXPAND                  ; $D017: no vertical 2x expansion on any sprite
        sta SPBGPR                  ; $D01B: all sprites in front of background (priority=0)

        ; --- colors (terr_colors sets BGCOL1/2 again for each stage) ---
        lda #1               ; hull = white
        sta SP0COL                  ; $D027: player ship main color (bit-pair 10) = white (color 1)
        lda #7               ; shared MC0 = yellow (engine)
        sta SPMC0                   ; $D025: shared multicolor 0 (bit-pair 01) = yellow (7); engine glow
        lda #2               ; shared MC1 = red (cockpit)
        sta SPMC1                   ; $D026: shared multicolor 1 (bit-pair 11) = red (2); cockpit detail
        lda #7               ; sprite 1 default color (yellow)
        sta SP1COL                  ; $D028: hw sprite 1 (first mux slot) default color = yellow

        ; --- CIA1 data direction for keyboard scan (defensive) ---
        lda #$ff                    ; $FF = all bits output direction
        sta $dc02                   ; CIA1 port-A DDR ($DC02): drive all row lines as outputs (keyboard row select)
        lda #$00                    ; $00 = all bits input direction
        sta $dc03                   ; CIA1 port-B DDR ($DC03): read all column lines as inputs (key state)

        ; --- start position comes from player_x/player_y vars ---
        jsr write_player_sprite     ; push initial player_x/player_y values to VIC sprite-0 X/Y registers
        rts                         ; sprite hardware fully initialized; return

; =====================================================================
;  COLORS
; =====================================================================
set_colors                          ; set VIC-II multicolor background registers for scrolling playfield
        lda #6                      ; color 6 = blue (space/sky fill)
        sta BGCOL0                  ; $D021: background color 0 = blue (char bit-pair 00 = transparent bg)
        lda #14                     ; color 14 = light blue
        sta BGCOL1                  ; $D022: multicolor BG 1 = light blue (stars; char bit-pair 01) until a stage picks its own
        lda #11                     ; color 11 = dark gray
        sta BGCOL2                  ; $D023: multicolor BG 2 = dark gray (ground, rock; char bit-pair 10) until a stage picks its own
        rts                         ; return; background registers ready for scrolling playfield

; =====================================================================
;  CHARSET (tiles 0-3, digits, letters, HUD signs, rock)
; =====================================================================
build_charset                       ; construct custom charset at $2000 (tiles, digits, letters, uppercase)
        lda #<CHARSET               ; lo byte of charset RAM destination ($2000 lo = $00)
        sta zp_dst                  ; store to ZP dest pointer lo
        lda #>CHARSET               ; hi byte of charset RAM destination ($20)
        sta zp_dst+1                ; store to ZP dest pointer hi; zp_dst -> $2000 (CHARSET base)
        ldx #8                      ; 8 pages = 2048 bytes = 256 chars × 8 rows each
        ldy #0                      ; byte index within current 256-byte page
bc_clear                            ; zero all 2048 bytes of charset RAM before painting tiles
        lda #0                      ; zero = all pixels off = blank character row
        sta (zp_dst),y              ; clear this charset byte
        iny                         ; next byte within current page
        bne bc_clear                ; inner loop: clear 256 bytes of this page
        inc zp_dst+1                ; advance dest pointer to the next 256-byte charset page
        dex                         ; one fewer page remaining
        bne bc_clear                ; outer loop: zero all 8 pages (2048 bytes cleared)

; --- tile 1: sparse star/detail dot (screen code 1) ---
        lda #%00010000          ; one light pixel (BGCOL1)
        sta CHARSET + 1*8 + 3       ; tile 1, row 3 only: small 2-pixel dot near vertical center of char

        ldx #0                      ; row index for tile 2 fill loop (0..7)
bc_block                            ; loop: fill all 8 rows of tile 2 with solid pixels
; --- tile 2: solid block (platforms, floor, ceiling; screen code 2) ---
        lda #%11111111              ; all 8 pixels on = fully solid row
        sta CHARSET + 2*8, x        ; tile 2, row X = solid; after 8 iterations: filled solid rectangle
        inx                         ; next row
        cpx #8                      ; done all 8 rows of tile 2?
        bne bc_block                ; no: continue

; --- tile 3: dithered-top + solid-bottom terrain (screen code 3) ---
        lda #%10101010              ; alternating pixels: cols 0,2,4,6 lit = coarse checkerboard row
        sta CHARSET + 3*8 + 0       ; tile 3, row 0: rough dithered surface (ground texture top)
        sta CHARSET + 3*8 + 1       ; tile 3, row 1: rough dithered surface
        sta CHARSET + 3*8 + 2       ; tile 3, row 2: rough dithered surface
        sta CHARSET + 3*8 + 3       ; tile 3, row 3: rough dithered surface (4 rows of ground texture)
        lda #%11111111              ; all 8 pixels on = solid row
        sta CHARSET + 3*8 + 4       ; tile 3, row 4: solid ground body begins below dithered top
        sta CHARSET + 3*8 + 5       ; tile 3, row 5: solid
        sta CHARSET + 3*8 + 6       ; tile 3, row 6: solid
        sta CHARSET + 3*8 + 7       ; tile 3, row 7: solid bottom (tile = rough surface + solid base)

        ; --- digit glyphs 0-9 at screen codes 16..25 ---
        ldx #0                      ; byte index into digit_glyphs table (10 glyphs × 8 bytes = 80 bytes)
bc_dig                              ; loop: copy all 80 bytes of digit bitmap data into charset RAM
        lda digit_glyphs,x          ; load one pixel row from digit glyph table
        sta CHARSET + DIGIT_BASE*8, x ; write into charset starting at code DIGIT_BASE (16); fills codes 16-25
        inx                         ; next byte
        cpx #80                     ; copied all 80 bytes (10 digits × 8 rows)?
        bne bc_dig                  ; no: continue
        ; --- letter glyphs at screen codes 26.. (S c o r e h i p s l f t :) ---
        ldx #0                      ; byte index into letter_glyphs table (13 glyphs × 8 bytes = 104 bytes)
bc_let                              ; loop: copy all 104 bytes of lowercase/punctuation glyph data
        lda letter_glyphs,x         ; load one pixel row from letter glyph table
        sta CHARSET + 26*8, x       ; write into charset at code 26 onward (S=26 ... :=38)
        inx                         ; next byte
        cpx #104                    ; copied all 104 bytes (13 glyphs × 8 rows)?
        bne bc_let                  ; no: continue
        ; --- uppercase glyphs at codes 39..49 (A E F G I M O P R T V) ---
        ldx #0                      ; byte index into upper_glyphs table (96 bytes = 12 glyphs × 8 rows)
bc_upper                            ; loop: copy uppercase bitmap data for title-screen capitals
        lda upper_glyphs,x          ; load one pixel row from uppercase glyph table
        sta CHARSET + 39*8, x       ; write into charset at code 39 onward (title-screen letter set)
        inx                         ; next byte
        cpx #144                ; 18 glyphs of 8 bytes?
        bne bc_upper                ; no: continue
        jmp terr_tiles          ; rock tiles (returns for us)

; sid_init: master volume max, all gates off, clear sfx timers
sid_init                            ; one-time SID init: silence all voices and reset SFX engine state
        lda #$0f                    ; volume = 15 (maximum output level), no filter routing bits
        sta $d418               ; volume 15, no filter
        lda #0                      ; 0 = waveform disabled, gate bit clear = voice silenced
        sta $d404               ; V1 control (gate off)
        sta $d40b               ; V2 control
        sta $d412               ; V3 control
        sta sfxTimer+0              ; V1 SFX frame-countdown = 0 (idle, no effect playing)
        sta sfxTimer+1              ; V2 SFX frame-countdown = 0 (idle)
        sta sfxTimer+2              ; V3 SFX frame-countdown = 0 (idle)
        sta sfxNow              ; nothing playing
        rts                         ; SID silenced; SFX engine state cleared; return

; sound_voice: advance one voice (X = 0,1,2). Sweep freq, write SID, gate
; off when the timer expires. Uses $fd/$fe as the SID voice pointer.
sound_voice                         ; advance SFX voice X one frame: sweep frequency, decrement timer, gate off on expiry
        lda sfxTimer,x              ; load frame-countdown for voice X (0 = idle, no effect playing)
        bne sv_active               ; non-zero: effect in progress, advance it
        rts                     ; idle
sv_active                           ; voice X has an active effect; sweep its frequency register
        lda sidbase_lo,x            ; voice-block base offset: V1=$00, V2=$07, V3=$0E (register spacing)
        sta $fd                     ; ZP indirect ptr lo = voice-block base offset within SID page $D4xx
        lda #$d4                    ; SID register page is always $D4xx
        sta $fe                     ; ZP indirect ptr hi = $D4; ($fe:$fd) now addresses this voice's registers
        clc                         ; clear carry before signed 16-bit frequency sweep addition
        lda sfxFreqLo,x             ; current SID frequency lo byte for voice X (updated each frame)
        adc sfxSweepLo,x            ; add per-frame sweep delta lo byte (16-bit signed, lo half)
        sta sfxFreqLo,x             ; save updated frequency lo
        ldy #0                      ; register offset 0 = frequency lo within voice block
        sta ($fd),y             ; SID freq lo
        lda sfxFreqHi,x             ; current SID frequency hi byte for voice X
        adc sfxSweepHi,x            ; add sweep delta hi byte + carry from lo (completes signed 16-bit add)
        sta sfxFreqHi,x             ; save updated frequency hi
        ldy #1                      ; register offset 1 = frequency hi within voice block
        sta ($fd),y             ; SID freq hi
        dec sfxTimer,x              ; decrement frame countdown for this voice
        bne sv_ret                  ; countdown not yet zero: sweep done for this frame, return
        lda sfxRelease,x        ; timer hit 0 -> gate off (release)
        ldy #4                      ; register offset 4 = control register within voice block
        sta ($fd),y                 ; write gate-off control byte -> starts ADSR release phase (tail of sound)
sv_ret                              ; voice X advanced one frame; return
        rts                         ; return to caller (sound_update or direct call)

; sound_update: music tick + the single shared SFX voice (V3).
; (All SFX live on V3 since the music owns V1/V2 — see music block.)
sound_update                        ; called once per frame from main loop; runs music and SFX
        jsr music_tick              ; advance music engine one frame (drives V1 melody, V2 bass/drums)
        ldx #2                      ; voice index 2 = V3 (the sole SFX voice; all sfx_ routines target V3)
        jsr sound_voice         ; slide the pitch, count down
        jmp sfx_next            ; next step of the sound (returns for us)

; =====================================================================
;  SOUND EFFECTS, all on V3 (they steal it from the drums)
;  A sound is a list of steps (st* tables, after the stage code). sfPrio
;  decides who wins: a sound never cuts off a more important one, so the
;  alarm of a boss is not drowned by your own shots.
; =====================================================================
SF_FIRE      = 0                ; your shot
SF_READY     = 1                ; a charged beam is ready
SF_EXPLOSION = 2                ; something blows up
SF_CLINK     = 3                ; shot stopped by armor
SF_CORE      = 4                ; boss hurt
SF_LAUNCH    = 5                ; carrier sends a small ship
SF_BEAM      = 6                ; charged beam
SF_CRACK     = 7                ; splitter breaks: snap, then glass
SF_CLANG     = 8                ; shield breaks: two pitches in turn sound like metal
SF_MINE      = 9                ; minelayer drops a mine
SF_POP       = 10               ; mine shot
SF_CLUNK     = 11               ; minelayer hit
SF_WRECK     = 12               ; minelayer destroyed
SF_OPEN      = 13               ; vault opens: hiss
SF_SHUT      = 14               ; vault shut: thud
SF_PICKUP    = 15               ; pickup taken
SF_SHIELD    = 16               ; your shield is used up
SF_HIT       = 17               ; you lose a ship
SF_LIFE      = 18               ; extra ship
SF_BOSS      = 19               ; claw: rising growl
SF_KLAXON    = 20               ; vault arrives: two-tone horn
SF_SIREN     = 21               ; carrier arrives: up and down
SF_FINALE    = 22               ; boss destroyed
SF_ON      = $ff                ; stEnv: go on without a new attack

; sfx_play: start sound A, unless a more important one is playing. Keeps X, Y.
sfx_play
        stx sfxSaveX            ; keep
        sty sfxSaveY            ; both
        tay                     ; number of the sound
        lda sfPrio,y            ; how important?
        cmp sfxNow              ; less than what is playing?
        bcc sp_out              ; yes: not now
        sta sfxNow              ; this one has the voice
        ldx sfFirst,y           ; its first step
        jsr sfx_step            ; go
sp_out  ldx sfxSaveX            ; restore
        ldy sfxSaveY            ; both
        rts                     ; done

; sfx_next: every frame. When a step is over, start the next one.
sfx_next
        lda sfxTimer+2          ; still playing?
        bne sn_ret              ; yes
        lda sfxNow              ; any sound at all?
        beq sn_ret              ; no
        ldx sfxPos              ; its
        inx                     ; next step
        lda stLen,x             ; is there one?
        bne sfx_step            ; yes (returns for us)
        sta sfxNow              ; no: the voice is free (A = 0)
sn_ret  rts                     ; done

; sfx_step: start step X.
sfx_step
        stx sfxPos              ; remember
        lda stSwLo,x            ; slide,
        sta sfxSweepLo+2        ; low byte
        lda stSwHi,x            ; and
        sta sfxSweepHi+2        ; high byte
        lda #0                  ; pitch,
        sta sfxFreqLo+2         ; low byte
        sta $d40e               ; is 0
        lda stFreq,x            ; pitch,
        sta sfxFreqHi+2         ; high byte
        sta $d40f               ; to the chip
        lda stLen,x             ; frames
        sta sfxTimer+2          ; to play
        lda stEnv,x             ; a new attack?
        cmp #SF_ON              ; or
        beq ss_on               ; just go on
        sta $d413               ; V3 attack and decay
        lda #0                  ; no sustain,
        sta $d414               ; no release
        sta $d410               ; pulse width
        lda #8                  ; is
        sta $d411               ; one half
        lda stWave,x            ; gate off, so that
        sta $d412               ; the attack starts over
ss_on   ldy stEnv+1,x           ; does the next step go on from here?
        lda stWave,x            ; waveform
        cpy #SF_ON              ; then don't
        bne ss_rel              ; close the
        ora #1                  ; gate at the end
ss_rel  sta sfxRelease+2        ; for sound_voice
        ora #1                  ; gate on:
        sta $d412               ; start
        rts                     ; done

sfx_fire        lda #SF_FIRE
        jmp sfx_play
sfx_ready       lda #SF_READY
        jmp sfx_play
sfx_explosion   lda #SF_EXPLOSION
        jmp sfx_play
sfx_clink       lda #SF_CLINK
        jmp sfx_play
sfx_core        lda #SF_CORE
        jmp sfx_play
sfx_launch      lda #SF_LAUNCH
        jmp sfx_play
sfx_beam        lda #SF_BEAM
        jmp sfx_play
sfx_crack       lda #SF_CRACK
        jmp sfx_play
sfx_clang       lda #SF_CLANG
        jmp sfx_play
sfx_mine        lda #SF_MINE
        jmp sfx_play
sfx_pop         lda #SF_POP
        jmp sfx_play
sfx_clunk       lda #SF_CLUNK
        jmp sfx_play
sfx_wreck       lda #SF_WRECK
        jmp sfx_play
sfx_open        lda #SF_OPEN
        jmp sfx_play
sfx_shut        lda #SF_SHUT
        jmp sfx_play
sfx_pickup      lda #SF_PICKUP
        jmp sfx_play
sfx_shield      lda #SF_SHIELD
        jmp sfx_play
sfx_hit         lda #SF_HIT
        jmp sfx_play
sfx_life        lda #SF_LIFE
        jmp sfx_play
sfx_boss        lda #SF_BOSS
        jmp sfx_play
sfx_klaxon      lda #SF_KLAXON
        jmp sfx_play
sfx_siren       lda #SF_SIREN
        jmp sfx_play
sfx_finale      lda #SF_FINALE
        jmp sfx_play

sfxNow      !byte 0             ; priority of the sound that is playing, 0 = none
sfxPos      !byte 0             ; its step
sfxSaveX    !byte 0
sfxSaveY    !byte 0

; =====================================================================
;  ROW ADDRESS TABLES
; =====================================================================
bufa_lo  !for row,0,24 { !byte <(BUF_A + row*40) }   ; BUF_A row low-address bytes (25 rows)
bufa_hi  !for row,0,24 { !byte >(BUF_A + row*40) }   ; BUF_A row high-address bytes
bufb_lo  !for row,0,24 { !byte <(BUF_B + row*40) }   ; BUF_B row low-address bytes
bufb_hi  !for row,0,24 { !byte >(BUF_B + row*40) }   ; BUF_B row high-address bytes
crow_lo  !for row,0,24 { !byte <(COLORRAM + row*40) } ; color RAM row low-address bytes
crow_hi  !for row,0,24 { !byte >(COLORRAM + row*40) } ; color RAM row high-address bytes

; static color per row: glow of pods and lamps, yellow blocks, ground
floor_color_tbl                  ; per-row color RAM values (bit pair 11; 8 + color = multicolor)
        !for row,0,24 {          ; generate one color byte per screen row (25 rows)
            !if row >= 23 { !byte 8 } else {       ; row 23-24: orange-brown (ground floor)
                !if row = 22 { !byte 15 } else { !if row < 12 { !byte 10 } else { !byte 13 } }; glow of pods and lamps: red above, green below; 15 = yellow blocks
            }                    ; end floor-vs-sky color pick
        }                        ; end row loop

; Custom 8x8 hi-res digit glyphs (codes 16-25): each glyph is 8 rows of bit patterns,
; row 7 always $00 (blank descender line). Used by build_charset to populate the charset.
digit_glyphs                     ; 8x8 bitmaps for digits 0-9 (screen codes 16-25): HUD score, lives, score table
        !byte %00111100,%01100110,%01101110,%01110110,%01100110,%01100110,%00111100,%00000000  ; 0
        !byte %00011000,%00111000,%00011000,%00011000,%00011000,%00011000,%01111110,%00000000  ; 1
        !byte %00111100,%01100110,%00000110,%00001100,%00110000,%01100000,%01111110,%00000000  ; 2
        !byte %00111100,%01100110,%00000110,%00011100,%00000110,%01100110,%00111100,%00000000  ; 3
        !byte %00001100,%00011100,%00111100,%01101100,%01111110,%00001100,%00001100,%00000000  ; 4
        !byte %01111110,%01100000,%01111100,%00000110,%00000110,%01100110,%00111100,%00000000  ; 5
        !byte %00111100,%01100110,%01100000,%01111100,%01100110,%01100110,%00111100,%00000000  ; 6
        !byte %01111110,%01100110,%00001100,%00011000,%00011000,%00011000,%00011000,%00000000  ; 7
        !byte %00111100,%01100110,%01100110,%00111100,%01100110,%01100110,%00111100,%00000000  ; 8
        !byte %00111100,%01100110,%01100110,%00111110,%00000110,%01100110,%00111100,%00000000  ; 9

; letter glyphs at codes 26.. : S c o r e h i p s l f t  :
; Lowercase + punctuation for HUD labels (Score, Ships left:). 8 rows per glyph; row 0 blank for ascenders.
letter_glyphs                    ; 8x8 bitmaps for the HUD label letters (codes 26-38: S c o r e h i p s l f t :)
        !byte %00111100,%01100110,%01100000,%00111100,%00000110,%01100110,%00111100,%00000000  ; 26 S
        !byte %00000000,%00000000,%00111100,%01100000,%01100000,%01100000,%00111100,%00000000  ; 27 c
        !byte %00000000,%00000000,%00111100,%01100110,%01100110,%01100110,%00111100,%00000000  ; 28 o
        !byte %00000000,%00000000,%01101100,%01110000,%01100000,%01100000,%01100000,%00000000  ; 29 r
        !byte %00000000,%00000000,%00111100,%01100110,%01111110,%01100000,%00111100,%00000000  ; 30 e
        !byte %01100000,%01100000,%01111100,%01100110,%01100110,%01100110,%01100110,%00000000  ; 31 h
        !byte %00011000,%00000000,%00111000,%00011000,%00011000,%00011000,%00111100,%00000000  ; 32 i
        !byte %00000000,%00000000,%01111100,%01100110,%01111100,%01100000,%01100000,%00000000  ; 33 p
        !byte %00000000,%00000000,%00111110,%01100000,%00111100,%00000110,%01111100,%00000000  ; 34 s
        !byte %00111000,%00011000,%00011000,%00011000,%00011000,%00011000,%00111100,%00000000  ; 35 l
        !byte %00011100,%00110000,%01111100,%00110000,%00110000,%00110000,%00110000,%00000000  ; 36 f
        !byte %00110000,%00110000,%01111100,%00110000,%00110000,%00110110,%00011100,%00000000  ; 37 t
        !byte %00000000,%00011000,%00011000,%00000000,%00000000,%00011000,%00011000,%00000000  ; 38 :

; uppercase glyphs at codes 39.. : A E F G I M O P R T V
; Capitals for "PRESS FIRE TO START", "GAME OVER", "TOP SCORES" labels.
upper_glyphs                     ; 8x8 uppercase bitmaps, codes 39-50 (A E F G I M O P R T V + C for TOP SCORES)
        !byte %00111100,%01100110,%01100110,%01111110,%01100110,%01100110,%01100110,%00000000  ; 39 A
        !byte %01111110,%01100000,%01100000,%01111100,%01100000,%01100000,%01111110,%00000000  ; 40 E
        !byte %01111110,%01100000,%01100000,%01111100,%01100000,%01100000,%01100000,%00000000  ; 41 F
        !byte %00111100,%01100110,%01100000,%01101110,%01100110,%01100110,%00111100,%00000000  ; 42 G
        !byte %01111110,%00011000,%00011000,%00011000,%00011000,%00011000,%01111110,%00000000  ; 43 I
        !byte %01100011,%01110111,%01111111,%01101011,%01100011,%01100011,%01100011,%00000000  ; 44 M
        !byte %00111100,%01100110,%01100110,%01100110,%01100110,%01100110,%00111100,%00000000  ; 45 O
        !byte %01111100,%01100110,%01100110,%01111100,%01100000,%01100000,%01100000,%00000000  ; 46 P
        !byte %01111100,%01100110,%01100110,%01111100,%01101100,%01100110,%01100110,%00000000  ; 47 R
        !byte %01111110,%00011000,%00011000,%00011000,%00011000,%00011000,%00011000,%00000000  ; 48 T
        !byte %01100110,%01100110,%01100110,%01100110,%01100110,%00111100,%00011000,%00000000  ; 49 V
        !byte %00111100,%01100110,%01100000,%01100000,%01100000,%01100110,%00111100,%00000000  ; 50 C
        !byte %01111100,%01100110,%01100110,%01111100,%01100110,%01100110,%01111100,%00000000  ; 51 B
        !byte %00000000,%11111111,%11111111,%11111111,%11111111,%11111111,%11111111,%00000000  ; 52 health bar
        !byte %00000000,%01100110,%00111100,%00011000,%00111100,%01100110,%00000000,%00000000  ; 53 x (multiplier)
        !byte %00000110,%00011000,%01100000,%01111110,%01100000,%00011000,%00000110,%00000000  ; 54 spread icon
        !byte %00000000,%11001100,%01100110,%00110011,%01100110,%11001100,%00000000,%00000000  ; 55 speed icon
        !byte %01111110,%01111110,%01111110,%01111110,%00111100,%00011000,%00000000,%00000000  ; 56 shield icon

; HUD label strings (screen codes; space = code 0)
; Codes reference digit_glyphs (16-25), letter_glyphs (26-38), upper_glyphs (39-50).
label_score !byte 26,27,28,29,30,38,0              ; "Score: " — S,c,o,r,e,:,space
label_ships !byte 26,31,32,33,34,0,35,30,36,37,38,0  ; "Ships left: " — S,h,i,p,s,sp,l,e,f,t,:,sp
; screen codes; space = 0. S reuses existing code 26.
label_press    !byte 46,47,40,26,26,0,41,43,47,40,0,48,45,0,26,48,39,47,48,$ff  ; "PRESS FIRE TO START" ($ff terminator; interior 0=space)
label_gameover !byte 42,39,44,40,0,45,49,40,47,$ff                              ; "GAME OVER" ($ff terminator)
label_topscores !byte 48,45,46,0,26,50,45,47,40,26,$ff                        ; "TOP SCORES" ($ff terminator)
; BUF_A addresses of the 5 table entry rows (rows 10,12,14,16,18, col 15).
; BUF_B = same + $3400 (add $34 to the high byte); COLORRAM = same + $D400.
hs_row_lo !for i,0,4 { !byte <(BUF_A + (10+i*2)*40 + 15) }  ; low bytes of 5 hi-score row addrs
hs_row_hi !for i,0,4 { !byte >(BUF_A + (10+i*2)*40 + 15) }  ; high bytes of 5 hi-score row addrs
HS_HEAD_OFF = 8*40 + 15    ; heading "TOP SCORES" at row 8, col 15

; =====================================================================
;  MAP DATA (column-major, 25 bytes/column), same generator as stage 1
;  Relocated to $2800 (above charset) so it never overlaps BUF_B.
; =====================================================================
!if * > $1c80 { !error "main program runs into the variables" }
* = $2800                        ; map data sits above the runtime charset ($2000-$27FF), below the sprite art
map_data                         ; starfield map: 64 columns x 25 bytes each, column-major
        !for col, 0, 63 {       ; for each of the 64 map columns...
            !for r, 0, 21 {      ; rows 0-21: sparse stars from a (col,row) hash
                !if (((col*7 + r*13) & 31) = 0) { !byte 1 } else { !byte 0 }  ; deterministic sparse enemy tile
            }                    ; end star pick
            !if ((col & 7) = 0) { !byte 2 } else { !byte 0 }  ; every 8th col: structure tile 2
            !byte 3                     ; row 23: ground tile (always solid)
            !byte 3                     ; row 24: ground tile (always solid)
        }                        ; end column loop
map_end                          ; first byte past the map: advance_map wraps the scroll here

; =====================================================================
;  SPRITE SHAPES of the multiplexed sprites (22 blocks, $2e40-$33bf)
;  24x21 multicolor, drawn on the right:  . clear   y yellow (shared)
;  r red (shared)   # the sprite's own color
;  They fit here because the star map repeats every 32 columns anyway, so
;  64 columns are enough. Animated shapes keep their frames side by side.
; =====================================================================
* = $2e40
spr_shot    ; player shot
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$aa,$00   ; ....####....
        !byte $0f,$aa,$80   ; ..rr#####...
        !byte $00,$aa,$00   ; ....####....
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte 0
spr_beam    ; charge beam
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$0a,$a0   ; ......####..
        !byte $01,$6a,$a0   ; ...yy#####..
        !byte $35,$aa,$a8   ; .ryy#######.
        !byte $f5,$aa,$aa   ; rryy########
        !byte $35,$aa,$a8   ; .ryy#######.
        !byte $01,$6a,$a0   ; ...yy#####..
        !byte $00,$0a,$a0   ; ......####..
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte 0
spr_ebul    ; enemy bullet
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$28,$00   ; .....##.....
        !byte $00,$aa,$00   ; ....####....
        !byte $00,$96,$00   ; ....#yy#....
        !byte $00,$aa,$00   ; ....####....
        !byte $00,$28,$00   ; .....##.....
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte 0
spr_dart    ; straight: delta fighter, engine on
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$28   ; .........##.
        !byte $00,$02,$a8   ; .......####.
        !byte $00,$2a,$80   ; .....####...
        !byte $00,$aa,$00   ; ....####....
        !byte $0a,$a9,$40   ; ..#####yy...
        !byte $2a,$96,$a5   ; .####yy###yy
        !byte $a9,$56,$a5   ; ###yyyy###yy
        !byte $2a,$96,$a5   ; .####yy###yy
        !byte $0a,$a9,$40   ; ..#####yy...
        !byte $00,$aa,$00   ; ....####....
        !byte $00,$2a,$80   ; .....####...
        !byte $00,$02,$a8   ; .......####.
        !byte $00,$00,$28   ; .........##.
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte 0
spr_dart2   ; engine flicker
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$28   ; .........##.
        !byte $00,$02,$a8   ; .......####.
        !byte $00,$2a,$80   ; .....####...
        !byte $00,$aa,$00   ; ....####....
        !byte $0a,$a9,$40   ; ..#####yy...
        !byte $2a,$96,$ac   ; .####yy###r.
        !byte $a9,$56,$ac   ; ###yyyy###r.
        !byte $2a,$96,$ac   ; .####yy###r.
        !byte $0a,$a9,$40   ; ..#####yy...
        !byte $00,$aa,$00   ; ....####....
        !byte $00,$2a,$80   ; .....####...
        !byte $00,$02,$a8   ; .......####.
        !byte $00,$00,$28   ; .........##.
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte 0
spr_weav    ; sine: finned swimmer, fin up
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$a0,$00   ; ....##......
        !byte $02,$a0,$00   ; ...###......
        !byte $02,$a8,$00   ; ...####.....
        !byte $00,$aa,$00   ; ....####....
        !byte $0a,$aa,$a0   ; ..########..
        !byte $29,$6a,$a8   ; .##yy######.
        !byte $a5,$da,$ab   ; ##yyry#####r
        !byte $29,$6a,$a8   ; .##yy######.
        !byte $0a,$aa,$a0   ; ..########..
        !byte $03,$33,$00   ; ...r.r.r....
        !byte $0c,$30,$c0   ; ..r..r..r...
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte 0
spr_weav2   ; fin down
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $0c,$30,$c0   ; ..r..r..r...
        !byte $03,$33,$00   ; ...r.r.r....
        !byte $0a,$aa,$a0   ; ..########..
        !byte $29,$6a,$a8   ; .##yy######.
        !byte $a5,$da,$ab   ; ##yyry#####r
        !byte $29,$6a,$a8   ; .##yy######.
        !byte $0a,$aa,$a0   ; ..########..
        !byte $00,$aa,$00   ; ....####....
        !byte $02,$a8,$00   ; ...####.....
        !byte $02,$a0,$00   ; ...###......
        !byte $00,$a0,$00   ; ....##......
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte 0
spr_spin    ; zigzag: spinner, upright
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$28,$00   ; .....##.....
        !byte $00,$28,$00   ; .....##.....
        !byte $00,$28,$00   ; .....##.....
        !byte $00,$aa,$00   ; ....####....
        !byte $02,$96,$80   ; ...##yy##...
        !byte $2a,$7d,$a8   ; .###yrry###.
        !byte $aa,$7d,$aa   ; ####yrry####
        !byte $2a,$7d,$a8   ; .###yrry###.
        !byte $02,$96,$80   ; ...##yy##...
        !byte $00,$aa,$00   ; ....####....
        !byte $00,$28,$00   ; .....##.....
        !byte $00,$28,$00   ; .....##.....
        !byte $00,$28,$00   ; .....##.....
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte 0
spr_spin2   ; turned 45 degrees
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $20,$00,$08   ; .#........#.
        !byte $28,$00,$28   ; .##......##.
        !byte $0a,$00,$a0   ; ..##....##..
        !byte $02,$aa,$80   ; ...######...
        !byte $02,$96,$80   ; ...##yy##...
        !byte $02,$7d,$80   ; ...#yrry#...
        !byte $02,$7d,$80   ; ...#yrry#...
        !byte $02,$7d,$80   ; ...#yrry#...
        !byte $02,$96,$80   ; ...##yy##...
        !byte $02,$aa,$80   ; ...######...
        !byte $0a,$00,$a0   ; ..##....##..
        !byte $28,$00,$28   ; .##......##.
        !byte $20,$00,$08   ; .#........#.
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte 0
spr_seek    ; homing: hunting eye
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$aa,$00   ; ....####....
        !byte $0a,$aa,$a0   ; ..########..
        !byte $2a,$aa,$a8   ; .##########.
        !byte $29,$56,$a8   ; .##yyyy####.
        !byte $a5,$55,$aa   ; ##yyyyyy####
        !byte $a7,$d5,$aa   ; ##yrryyy####
        !byte $a7,$d5,$ab   ; ##yrryyy###r
        !byte $a7,$d5,$aa   ; ##yrryyy####
        !byte $a5,$55,$aa   ; ##yyyyyy####
        !byte $29,$56,$a8   ; .##yyyy####.
        !byte $2a,$aa,$a8   ; .##########.
        !byte $0a,$aa,$a0   ; ..########..
        !byte $00,$aa,$00   ; ....####....
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte 0
spr_seek2   ; pupil wide
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$aa,$00   ; ....####....
        !byte $0a,$aa,$a0   ; ..########..
        !byte $2a,$aa,$a8   ; .##########.
        !byte $29,$56,$a8   ; .##yyyy####.
        !byte $a5,$55,$aa   ; ##yyyyyy####
        !byte $af,$f5,$aa   ; ##rrrryy####
        !byte $af,$f5,$ab   ; ##rrrryy###r
        !byte $af,$f5,$aa   ; ##rrrryy####
        !byte $a5,$55,$aa   ; ##yyyyyy####
        !byte $29,$56,$a8   ; .##yyyy####.
        !byte $2a,$aa,$a8   ; .##########.
        !byte $0a,$aa,$a0   ; ..########..
        !byte $00,$aa,$00   ; ....####....
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte 0
spr_ram     ; charger: horned ram
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$a0   ; ........##..
        !byte $00,$02,$a0   ; .......###..
        !byte $00,$aa,$a0   ; ....######..
        !byte $0a,$aa,$a8   ; ..#########.
        !byte $0a,$a5,$a8   ; ..####yy###.
        !byte $1a,$9f,$6b   ; .y###yrry##r
        !byte $56,$9f,$6b   ; yyy##yrry##r
        !byte $55,$aa,$aa   ; yyyy########
        !byte $56,$9f,$6b   ; yyy##yrry##r
        !byte $1a,$9f,$6b   ; .y###yrry##r
        !byte $0a,$a5,$a8   ; ..####yy###.
        !byte $0a,$aa,$a8   ; ..#########.
        !byte $00,$aa,$a0   ; ....######..
        !byte $00,$02,$a0   ; .......###..
        !byte $00,$00,$a0   ; ........##..
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte 0
spr_ram2    ; engine flicker
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$a0   ; ........##..
        !byte $00,$02,$a0   ; .......###..
        !byte $00,$aa,$a0   ; ....######..
        !byte $0a,$aa,$a8   ; ..#########.
        !byte $0a,$a5,$a8   ; ..####yy###.
        !byte $1a,$9f,$69   ; .y###yrry##y
        !byte $56,$9f,$69   ; yyy##yrry##y
        !byte $55,$aa,$aa   ; yyyy########
        !byte $56,$9f,$69   ; yyy##yrry##y
        !byte $1a,$9f,$69   ; .y###yrry##y
        !byte $0a,$a5,$a8   ; ..####yy###.
        !byte $0a,$aa,$a8   ; ..#########.
        !byte $00,$aa,$a0   ; ....######..
        !byte $00,$02,$a0   ; .......###..
        !byte $00,$00,$a0   ; ........##..
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte 0
spr_exp     ; explosion: flash
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$10,$00   ; .....y......
        !byte $01,$28,$40   ; ...y.##.y...
        !byte $00,$aa,$00   ; ....####....
        !byte $02,$aa,$80   ; ...######...
        !byte $06,$aa,$90   ; ..y######y..
        !byte $02,$aa,$80   ; ...######...
        !byte $00,$aa,$00   ; ....####....
        !byte $01,$28,$40   ; ...y.##.y...
        !byte $00,$10,$00   ; .....y......
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte 0
spr_exp2    ; fireball
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$43,$00   ; ....y..r....
        !byte $0c,$14,$30   ; ..r..yy..r..
        !byte $01,$69,$40   ; ...yy##yy...
        !byte $11,$aa,$44   ; .y.y####y.y.
        !byte $06,$96,$90   ; ..y##yy##y..
        !byte $1a,$55,$a4   ; .y##yyyy##y.
        !byte $c9,$7d,$63   ; r.#yyrryy#.r
        !byte $69,$ff,$69   ; y##yrrrry##y
        !byte $c9,$7d,$63   ; r.#yyrryy#.r
        !byte $1a,$55,$a4   ; .y##yyyy##y.
        !byte $06,$96,$90   ; ..y##yy##y..
        !byte $11,$aa,$44   ; .y.y####y.y.
        !byte $01,$69,$40   ; ...yy##yy...
        !byte $0c,$14,$30   ; ..r..yy..r..
        !byte $00,$c1,$00   ; ....r..y....
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte 0
spr_exp3    ; sparks
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $0c,$00,$30   ; ..r......r..
        !byte $00,$10,$00   ; .....y......
        !byte $10,$c3,$04   ; .y..r..r..y.
        !byte $03,$00,$c0   ; ...r....r...
        !byte $c0,$14,$03   ; r....yy....r
        !byte $04,$00,$10   ; ..y......y..
        !byte $03,$00,$c0   ; ...r....r...
        !byte $10,$00,$04   ; .y........y.
        !byte $c3,$00,$c3   ; r..r....r..r
        !byte $10,$00,$04   ; .y........y.
        !byte $03,$00,$c0   ; ...r....r...
        !byte $04,$00,$10   ; ..y......y..
        !byte $c0,$14,$03   ; r....yy....r
        !byte $03,$00,$c0   ; ...r....r...
        !byte $10,$c3,$04   ; .y..r..r..y.
        !byte $00,$04,$00   ; ......y.....
        !byte $0c,$00,$30   ; ..r......r..
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte 0
spr_btop    ; six blocks for the boss of the stage: boss_load copies its shapes from bossArt
        !fill 6*64,0
!if * > $33c0 { !error "sprite shapes too long" }
* = $33c0

; ---- player movement state ----
keyrow4     !byte $ff        ; cached $DC01 for row $EF (I,J,K)
keyrow5     !byte $ff        ; cached $DC01 for row $DF (L)
keyrow7     !byte $ff        ; cached $DC01 for row $7F (space)
player_x    !byte 60         ; sprite 0 X, low 8 bits
player_x_hi !byte 0          ; sprite 0 X, bit 8 (0 or 1)
player_y    !byte 120        ; sprite 0 Y

; =====================================================================
;  SPRITE DATA  (VIC bank 0, 64-byte aligned)
;  Player ship from the side: 24x21, multicolor (more poses at $3f00).
;   bit-pairs: 00=transparent 01=SPMC0(yellow) 10=SP0COL(white) 11=SPMC1(red)
; =====================================================================
* = $3400                        ; sprite block 208 ($3400/64): the player ship bitmap
player_sprite; the ship, flying level (block 208)
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $f0,$00,$00   ; rr..........
        !byte $28,$00,$00   ; .##.........
        !byte $3a,$00,$00   ; .r##........
        !byte $0a,$8f,$c0   ; ..###.rrr...
        !byte $02,$a7,$f0   ; ...###yrrr..
        !byte $0e,$aa,$a8   ; ..r########.
        !byte $0e,$fe,$aa   ; ..r#rrr#####
        !byte $02,$aa,$a8   ; ...########.
        !byte $03,$ea,$00   ; ...rr###....
        !byte $0a,$80,$00   ; ..###.......
        !byte $3c,$00,$00   ; .rr.........
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte 0

ship_shield ; the same with its shield (block 209)
        !byte $00,$00,$00   ; ............
        !byte $0a,$aa,$80   ; ..#######...
        !byte $00,$00,$28   ; .........##.
        !byte $00,$00,$02   ; ...........#
        !byte $00,$00,$02   ; ...........#
        !byte $f0,$00,$02   ; rr.........#
        !byte $28,$00,$02   ; .##........#
        !byte $3a,$00,$02   ; .r##.......#
        !byte $0a,$8f,$c0   ; ..###.rrr...
        !byte $02,$a7,$f0   ; ...###yrrr..
        !byte $0e,$aa,$a8   ; ..r########.
        !byte $0e,$fe,$aa   ; ..r#rrr#####
        !byte $02,$aa,$a8   ; ...########.
        !byte $03,$ea,$02   ; ...rr###...#
        !byte $0a,$80,$02   ; ..###......#
        !byte $3c,$00,$02   ; .rr........#
        !byte $00,$00,$02   ; ...........#
        !byte $00,$00,$02   ; ...........#
        !byte $00,$00,$28   ; .........##.
        !byte $0a,$aa,$80   ; ..#######...
        !byte $00,$00,$00   ; ............
        !byte 0

; =====================================================================
;  VIRTUAL SPRITE TABLE + MUX STATE  (free space $3480-$37FF, below BUF_B $3800)
; =====================================================================
* = $1c80                       ; the graphics chip can't see $1000-$1fff here, the processor can
vsXlo    !fill NSLOTS,0       ; virtual sprite X low (9-bit X = vsXhi:vsXlo)
vsXhi    !fill NSLOTS,0       ; virtual sprite X bit8 (0/1)
vsY      !fill NSLOTS,255     ; virtual sprite Y (255 = parked/inactive sorts last)
vsColor  !fill NSLOTS,0       ; per-slot color (the one that is not shared)
vsActive !fill NSLOTS,0       ; 0=free, 1=live
vsVY     !fill NSLOTS,0       ; signed vertical velocity
vsPattern !fill NSLOTS,0       ; 0=straight 1=sine 2=zigzag
vsPhase   !fill NSLOTS,0       ; sine table index
vsState   !fill NSLOTS,0       ; 0=alive 1=exploding
vsExplodeTimer !fill NSLOTS,0  ; frames left in explosion
vsBaseY   !fill NSLOTS,0       ; sine vertical center
vsExpand !fill NSLOTS,0        ; 1 = piercing charge beam; 0 = normal
vsPtr    !fill NSLOTS,SPR_SHOT ; shape (sprite block number)
spawnTimer !byte 30                   ; frames until next enemy wave spawn
enemyFireTimer !byte 30               ; countdown to next enemy bullet shot
enemyFireIndex !byte 6                ; which virtual slot (6-10) fires next round-robin
ef_scan        !byte 0               ; enemy_fire scan cursor (wraps 6..10)
chDlo      !byte 0        ; check_hits scratch: dX low byte
chDhi      !byte 0        ; check_hits scratch: dX high byte
sineTable                        ; 64-entry signed sine (+/-16): enemy sine paths, boss bob, title letter bob
; 64-entry signed displacement table for sine-wave enemy movement; ±16 px amplitude.
; Used by update_enemies to oscillate vsBaseY via vsPhase index (advances each frame).
        !byte $00,$02,$03,$05,$06,$08,$09,$0a,$0b,$0c,$0d,$0e,$0f,$0f,$10,$10  ; Q1 ascent (0→+16)
        !byte $10,$10,$10,$0f,$0f,$0e,$0d,$0c,$0b,$0a,$09,$08,$06,$05,$03,$02  ; Q2 descent (+16→0)
        !byte $00,$fe,$fd,$fb,$fa,$f8,$f7,$f6,$f5,$f4,$f3,$f2,$f1,$f1,$f0,$f0  ; Q3 descent (0→-16)
        !byte $f0,$f0,$f0,$f1,$f1,$f2,$f3,$f4,$f5,$f6,$f7,$f8,$fa,$fb,$fd,$fe  ; Q4 ascent (-16→0)
sortIdx  !byte 0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15   ; slot order by Y (persists, re-sorted)
; schedule double buffer: buffer 0 = entries 0..15, buffer 1 = entries 16..31
; The mux IRQ reads the "front" bank while the main loop writes the "back" bank — no tear.
schY     !fill NSLOTS*2,0                   ; mux schedule: Y position per entry (both banks)
schXlo   !fill NSLOTS*2,0                   ; mux schedule: X low byte
schXhi   !fill NSLOTS*2,0                   ; mux schedule: X high bit (bit 8)
schColor !fill NSLOTS*2,0                   ; mux schedule: sprite color
schPtr   !fill NSLOTS*2,SPR_SHOT       ; per-schedule-entry shape (parallels schColor)
schCount !byte 0,0        ; [buffer] live count (index 0=bank0, 1=bank1)
schFront !byte 0          ; buffer the IRQ reads (0/1)
; multiplex IRQ state
muxIdx   !byte 0          ; current schedule array index (already buffer-offset)
muxEnd   !byte 0          ; stop index (base+count)
muxHW    !byte 1          ; next hardware sprite (1..7, round robin)
spArm    !byte 0          ; split_irq scratch: first mux arm line (schY-MUX_LEAD)
; bullet fire cooldown
fireCool !byte 0                      ; frames before player can fire again
prevSpace   !byte 0        ; 1 if Space was down last frame (edge detect)
chargeTimer !byte 0        ; frames Space held; >=CHARGE_THRESHOLD -> beam on release
; title screen vars
titlePhase  !byte 0        ; 0 = slide-in entrance, 1 = steady loop
slideIdx    !byte 7        ; letter currently sliding in (7=last E ... 0=A)
titleFrame  !byte 0        ; per-frame counter for title animations
logoShift   !byte 0        ; titleFrame>>2, precomputed each frame before tu_pos
logoCurX    !fill 8,0      ; current X per logo letter (for slide-in easing)
bulColor    !byte 0        ; scratch: color for spawn_player_bullet
bulExpand   !byte 0        ; scratch: 1 = beam, for spawn_player_bullet
; sort/build scratch
sortKey  !byte 0                      ; insertion-sort: current key Y being sifted
sortJ    !byte 0                      ; insertion-sort: inner loop index
tmpSlot  !byte 0                      ; insertion-sort: slot being moved
schBack  !byte 0                      ; build_schedule: back bank index (0/1)
schBackBase !byte 0                   ; build_schedule: base offset for back bank entries
bsBase   !byte 0                      ; build_schedule: copy of schBackBase during fill
bsTry    !byte 0          ; build_schedule scratch: entries left to look at
bsNth       !byte 0             ; scratch: bs_drop
bsHit       !byte 0
ss_x     !byte 1                      ; sort_sprites: outer-loop index (starts at 1, in-place)
; bit masks indexed by hardware sprite number 0..7
msbset   !byte $01,$02,$04,$08,$10,$20,$40,$80  ; OR mask to set sprite n's X MSB in $D010
msbclr   !byte $fe,$fd,$fb,$f7,$ef,$df,$bf,$7f  ; AND mask to clear sprite n's X MSB in $D010
; title logo tables
logoHomeX   !byte 104,124,144,164,184,204,224,244  ; home X per letter (A R E - T Y P E)
logoPtrs    !byte 240,241,242,243,244,245,246,242  ; sprite block numbers (A R E - T Y P E)
logoPalette !byte 1,7,8,2,4,3,5,14                ; rainbow cycle colors (Task 4)
cphW        !byte 0        ; cph_overlap: hit box half-width
cphH        !byte 0        ; cph_overlap: hit box half-height
playerState !byte 0        ; 0 alive, 1 exploding, 2 invulnerable
gameState   !byte GS_TITLE     ; GS_TITLE / GS_PLAY / GS_OVER / GS_SCORES
playerTimer !byte 0                   ; countdown: explosion or invuln duration (frames)
lives       !byte 3                   ; remaining lives (0 = game over)
flashTimer  !byte 0        ; border flash countdown (game over)
overTimer   !byte 0        ; GAME OVER display countdown (OVER_FRAMES -> 0)
; hi-score table: 5 entries × 3 BCD bytes each (lo,mid,hi order), rank 0 = highest.
; Sits safely below BUF_B ($3800); total 15 bytes.
hiScores    !fill 15,0     ; top-5 scores, 3-byte BCD each (lo,mid,hi), entry 0 = rank 1
newRank     !byte $ff      ; rank (0-4) the last run entered at; $ff = didn't place
hsEntry     !byte 0        ; draw_score_table: current entry 0..4
hsChar      !byte 0        ; hs_put scratch: char being written
hsHi        !byte 0        ; hs_put scratch: saved BUF_A page
hsColor     !byte HS_COLOR ; hs_put: color of the cell
attractTimer !byte 0       ; title screen: frames until logo and scores swap
siStop      !byte 0        ; score_insert scratch: byte offset of the insertion slot
score       !byte 0,0,0   ; 3-byte BCD, low byte first (6 digits)
bossState   !byte 0                   ; boss FSM state: 0=inactive, 1=enter, 2=fight, 3=dying
bossHP      !byte 0                   ; boss hit points remaining
bossXlo     !byte 0                   ; boss X position low byte
bossXhi     !byte 0                   ; boss X position high bit
bossY       !byte 0                   ; boss Y position (center piece)
bossYCenter !byte 0                   ; boss target Y for bobbing oscillation
bossPhase   !byte 0                   ; boss bobbing sine phase index
bossFireTimer !byte 0                 ; countdown to next boss bullet volley
bossFlash   !byte 0                   ; boss hit-flash frame counter
bossDeathTimer !byte 0                ; boss death animation countdown
sfxTimer    !fill 3,0          ; frames remaining per voice (0 = idle)
sfxFreqLo   !fill 3,0                 ; current SFX frequency low byte per voice
sfxFreqHi   !fill 3,0                 ; current SFX frequency high byte per voice
sfxSweepLo  !fill 3,0          ; signed 16-bit per-frame freq delta (low byte)
sfxSweepHi  !fill 3,0          ; signed 16-bit per-frame freq delta (high byte)
sfxRelease  !fill 3,0          ; control-reg value with gate cleared (note-off)
sidbase_lo  !byte $00,$07,$0e  ; SID voice base low bytes (high byte $d4); V1=$D400, V2=$D407, V3=$D40E
trTop       !fill 64,0         ; terrain ring: first free line per column (0 = no ceiling)
trBot       !fill 64,255       ; first solid line below it (255 = no floor)
trTur       !fill 64,0         ; turret in this column: 1, 2 ceiling (left, right half), 3, 4 floor
!if * > CHARSET { !error "variables run into the charset" }

* = $3480                       ; blocks 210-223: enemies of stages 4 and up
spr_nose    ; minelayer: front
        !byte $00,$00,$00   ; ............
        !byte $00,$0a,$ab   ; ......#####r
        !byte $00,$aa,$af   ; ....######rr
        !byte $03,$ea,$af   ; ...rr#####rr
        !byte $0f,$fa,$af   ; ..rrrr####rr
        !byte $3f,$ea,$95   ; .rrrr####yyy
        !byte $2f,$aa,$7a   ; .#rr####yr##
        !byte $aa,$aa,$6a   ; ########y###
        !byte $ae,$a9,$aa   ; ##r####y####
        !byte $ae,$a9,$aa   ; ##r####y####
        !byte $ae,$a9,$aa   ; ##r####y####
        !byte $ae,$a9,$ab   ; ##r####y###r
        !byte $af,$a9,$ad   ; ##rr###y##ry
        !byte $2b,$fd,$75   ; .##rrrryyryy
        !byte $2a,$a9,$b0   ; .######y#r..
        !byte $0a,$a9,$b1   ; ..#####y#r.y
        !byte $02,$a9,$b5   ; ...####y#ryy
        !byte $00,$a9,$b5   ; ....###y#ryy
        !byte $00,$29,$ba   ; .....##y#r##
        !byte $00,$03,$aa   ; .......r####
        !byte $00,$00,$00   ; ............
        !byte 0
spr_barge   ; minelayer: rear with the engines
        !byte $00,$00,$00   ; ............
        !byte $ea,$90,$00   ; r####y......
        !byte $aa,$da,$f4   ; ####ry##rry.
        !byte $aa,$da,$f5   ; ####ry##rryy
        !byte $aa,$da,$f5   ; ####ry##rryy
        !byte $55,$5a,$f5   ; yyyyyy##rryy
        !byte $aa,$ba,$f5   ; #####r##rryy
        !byte $aa,$bf,$f4   ; #####rrrrry.
        !byte $aa,$ae,$a0   ; ######r###..
        !byte $aa,$ae,$a0   ; ######r###..
        !byte $fa,$ae,$a0   ; rr####r###..
        !byte $5e,$ae,$fc   ; yyr###r#rrr.
        !byte $57,$ae,$f5   ; yyyr##r#rryy
        !byte $55,$ee,$f5   ; yyyyr#r#rryy
        !byte $00,$e6,$f5   ; ....r#y#rryy
        !byte $54,$e6,$f4   ; yyy.r#y#rry.
        !byte $55,$e6,$a0   ; yyyyr#y###..
        !byte $55,$e6,$80   ; yyyyr#y##...
        !byte $aa,$e6,$00   ; ####r#y#....
        !byte $aa,$a0,$00   ; ######......
        !byte $00,$00,$00   ; ............
        !byte 0
            ; engine flicker
        !byte $00,$00,$00   ; ............
        !byte $ea,$90,$00   ; r####y......
        !byte $aa,$da,$fc   ; ####ry##rrr.
        !byte $aa,$da,$f4   ; ####ry##rry.
        !byte $aa,$da,$f4   ; ####ry##rry.
        !byte $55,$5a,$f4   ; yyyyyy##rry.
        !byte $aa,$ba,$f4   ; #####r##rry.
        !byte $aa,$bf,$fc   ; #####rrrrrr.
        !byte $aa,$ae,$a0   ; ######r###..
        !byte $aa,$ae,$a0   ; ######r###..
        !byte $fa,$ae,$a0   ; rr####r###..
        !byte $5e,$ae,$fc   ; yyr###r#rrr.
        !byte $57,$ae,$f4   ; yyyr##r#rry.
        !byte $55,$ee,$f4   ; yyyyr#r#rry.
        !byte $00,$e6,$f4   ; ....r#y#rry.
        !byte $54,$e6,$fc   ; yyy.r#y#rrr.
        !byte $55,$e6,$a0   ; yyyyr#y###..
        !byte $55,$e6,$80   ; yyyyr#y##...
        !byte $aa,$e6,$00   ; ####r#y#....
        !byte $aa,$a0,$00   ; ######......
        !byte $00,$00,$00   ; ............
        !byte 0
spr_mine    ; its mine
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$20,$00   ; .....#......
        !byte $02,$22,$00   ; ...#.#.#....
        !byte $00,$a8,$00   ; ....###.....
        !byte $02,$aa,$00   ; ...#####....
        !byte $02,$ba,$00   ; ...##r##....
        !byte $0a,$fe,$80   ; ..##rrr##...
        !byte $0a,$fe,$80   ; ..##rrr##...
        !byte $0a,$fe,$80   ; ..##rrr##...
        !byte $02,$ba,$00   ; ...##r##....
        !byte $02,$aa,$00   ; ...#####....
        !byte $00,$a8,$00   ; ....###.....
        !byte $02,$22,$00   ; ...#.#.#....
        !byte $00,$20,$00   ; .....#......
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte 0
            ; light on
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$20,$00   ; .....#......
        !byte $02,$22,$00   ; ...#.#.#....
        !byte $00,$a8,$00   ; ....###.....
        !byte $02,$aa,$00   ; ...#####....
        !byte $02,$9a,$00   ; ...##y##....
        !byte $0a,$56,$80   ; ..##yyy##...
        !byte $0a,$56,$80   ; ..##yyy##...
        !byte $0a,$56,$80   ; ..##yyy##...
        !byte $02,$9a,$00   ; ...##y##....
        !byte $02,$aa,$00   ; ...#####....
        !byte $00,$a8,$00   ; ....###.....
        !byte $02,$22,$00   ; ...#.#.#....
        !byte $00,$20,$00   ; .....#......
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte 0
spr_split   ; splitter
        !byte $00,$20,$00   ; .....#......
        !byte $00,$88,$00   ; ....#.#.....
        !byte $02,$8a,$00   ; ...##.##....
        !byte $0a,$8a,$80   ; ..###.###...
        !byte $2a,$8a,$a0   ; .####.####..
        !byte $2a,$22,$a0   ; .###.#.###..
        !byte $20,$a8,$20   ; .#..###..#..
        !byte $28,$a8,$a0   ; .##.###.##..
        !byte $28,$a8,$94   ; .##.###.#yy.
        !byte $54,$54,$74   ; yyy.yyy.yry.
        !byte $75,$f5,$f5   ; yryyrryyrryy
        !byte $5f,$5f,$54   ; yyrryyrryyy.
        !byte $14,$a8,$a0   ; .yy.###.##..
        !byte $28,$a8,$a0   ; .##.###.##..
        !byte $20,$a8,$20   ; .#..###..#..
        !byte $2a,$22,$a0   ; .###.#.###..
        !byte $2a,$8a,$a0   ; .####.####..
        !byte $0a,$8a,$80   ; ..###.###...
        !byte $02,$8a,$00   ; ...##.##....
        !byte $00,$88,$00   ; ....#.#.....
        !byte $00,$20,$00   ; .....#......
        !byte 0
            ; the crack glows
        !byte $00,$20,$00   ; .....#......
        !byte $00,$88,$00   ; ....#.#.....
        !byte $02,$8a,$00   ; ...##.##....
        !byte $0a,$8a,$80   ; ..###.###...
        !byte $2a,$8a,$a0   ; .####.####..
        !byte $2a,$22,$a0   ; .###.#.###..
        !byte $20,$a8,$20   ; .#..###..#..
        !byte $28,$a8,$a0   ; .##.###.##..
        !byte $28,$a8,$bc   ; .##.###.#rr.
        !byte $fc,$fc,$dc   ; rrr.rrr.ryr.
        !byte $df,$5f,$5f   ; ryrryyrryyrr
        !byte $f5,$f5,$fc   ; rryyrryyrrr.
        !byte $3c,$a8,$a0   ; .rr.###.##..
        !byte $28,$a8,$a0   ; .##.###.##..
        !byte $20,$a8,$20   ; .#..###..#..
        !byte $2a,$22,$a0   ; .###.#.###..
        !byte $2a,$8a,$a0   ; .####.####..
        !byte $0a,$8a,$80   ; ..###.###...
        !byte $02,$8a,$00   ; ...##.##....
        !byte $00,$88,$00   ; ....#.#.....
        !byte $00,$20,$00   ; .....#......
        !byte 0
spr_half    ; splitter: upper half
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$20,$00   ; .....#......
        !byte $00,$88,$00   ; ....#.#.....
        !byte $02,$8a,$00   ; ...##.##....
        !byte $02,$8a,$00   ; ...##.##....
        !byte $0a,$8a,$80   ; ..###.###...
        !byte $2a,$8a,$a0   ; .####.####..
        !byte $2a,$22,$a0   ; .###.#.###..
        !byte $20,$a8,$20   ; .#..###..#..
        !byte $28,$a8,$a0   ; .##.###.##..
        !byte $28,$a8,$94   ; .##.###.#yy.
        !byte $54,$54,$74   ; yyy.yyy.yry.
        !byte $75,$f5,$f5   ; yryyrryyrryy
        !byte $5f,$5f,$54   ; yyrryyrryyy.
        !byte $05,$05,$00   ; ..yy..yy....
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte 0
            ; lower half
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $05,$05,$00   ; ..yy..yy....
        !byte $5f,$5f,$54   ; yyrryyrryyy.
        !byte $75,$f5,$f5   ; yryyrryyrryy
        !byte $54,$54,$74   ; yyy.yyy.yry.
        !byte $28,$a8,$94   ; .##.###.#yy.
        !byte $28,$a8,$a0   ; .##.###.##..
        !byte $20,$a8,$20   ; .#..###..#..
        !byte $2a,$22,$a0   ; .###.#.###..
        !byte $2a,$8a,$a0   ; .####.####..
        !byte $0a,$8a,$80   ; ..###.###...
        !byte $02,$8a,$00   ; ...##.##....
        !byte $02,$8a,$00   ; ...##.##....
        !byte $00,$88,$00   ; ....#.#.....
        !byte $00,$20,$00   ; .....#......
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte 0
spr_guard   ; shield guard
        !byte $05,$00,$00   ; ..yy........
        !byte $17,$40,$00   ; .yyry.......
        !byte $14,$40,$00   ; .yy.y.......
        !byte $14,$40,$00   ; .yy.y.......
        !byte $54,$40,$00   ; yyy.y.......
        !byte $5c,$70,$00   ; yyr.yr......
        !byte $fc,$7c,$00   ; rrr.yrr.....
        !byte $54,$4a,$a0   ; yyy.y.####..
        !byte $54,$7e,$ac   ; yyy.yrr###r.
        !byte $54,$7f,$ad   ; yyy.yrrr##ry
        !byte $54,$6a,$ac   ; yyy.y#####r.
        !byte $54,$6a,$af   ; yyy.y#####rr
        !byte $54,$6a,$ad   ; yyy.y#####ry
        !byte $54,$4a,$ac   ; yyy.y.####r.
        !byte $fc,$7c,$00   ; rrr.yrr.....
        !byte $5c,$70,$00   ; yyr.yr......
        !byte $54,$40,$00   ; yyy.y.......
        !byte $14,$40,$00   ; .yy.y.......
        !byte $14,$40,$00   ; .yy.y.......
        !byte $17,$40,$00   ; .yyry.......
        !byte $05,$00,$00   ; ..yy........
        !byte 0
            ; engine flicker
        !byte $05,$00,$00   ; ..yy........
        !byte $17,$40,$00   ; .yyry.......
        !byte $14,$40,$00   ; .yy.y.......
        !byte $14,$40,$00   ; .yy.y.......
        !byte $54,$40,$00   ; yyy.y.......
        !byte $5c,$70,$00   ; yyr.yr......
        !byte $fc,$7c,$00   ; rrr.yrr.....
        !byte $54,$4a,$a0   ; yyy.y.####..
        !byte $54,$7e,$ac   ; yyy.yrr###r.
        !byte $54,$7f,$ac   ; yyy.yrrr##r.
        !byte $54,$6a,$ac   ; yyy.y#####r.
        !byte $54,$6a,$af   ; yyy.y#####rr
        !byte $54,$6a,$ac   ; yyy.y#####r.
        !byte $54,$4a,$ac   ; yyy.y.####r.
        !byte $fc,$7c,$00   ; rrr.yrr.....
        !byte $5c,$70,$00   ; yyr.yr......
        !byte $54,$40,$00   ; yyy.y.......
        !byte $14,$40,$00   ; .yy.y.......
        !byte $14,$40,$00   ; .yy.y.......
        !byte $17,$40,$00   ; .yyry.......
        !byte $05,$00,$00   ; ..yy........
        !byte 0
            ; its shield is broken
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $04,$40,$00   ; ..y.y.......
        !byte $01,$40,$00   ; ...yy.......
        !byte $05,$70,$00   ; ..yyyr......
        !byte $01,$3c,$00   ; ...y.rr.....
        !byte $00,$0a,$a0   ; ......####..
        !byte $00,$3e,$ac   ; .....rr###r.
        !byte $00,$3f,$ad   ; .....rrr##ry
        !byte $00,$2a,$ac   ; .....#####r.
        !byte $00,$2a,$af   ; .....#####rr
        !byte $00,$2a,$ad   ; .....#####ry
        !byte $00,$0a,$ac   ; ......####r.
        !byte $01,$3c,$00   ; ...y.rr.....
        !byte $05,$70,$00   ; ..yyyr......
        !byte $01,$40,$00   ; ...yy.......
        !byte $04,$40,$00   ; ..y.y.......
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte 0
            ; engine flicker
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $04,$40,$00   ; ..y.y.......
        !byte $01,$40,$00   ; ...yy.......
        !byte $05,$70,$00   ; ..yyyr......
        !byte $01,$3c,$00   ; ...y.rr.....
        !byte $00,$0a,$a0   ; ......####..
        !byte $00,$3e,$ac   ; .....rr###r.
        !byte $00,$3f,$ac   ; .....rrr##r.
        !byte $00,$2a,$ac   ; .....#####r.
        !byte $00,$2a,$af   ; .....#####rr
        !byte $00,$2a,$ac   ; .....#####r.
        !byte $00,$0a,$ac   ; ......####r.
        !byte $01,$3c,$00   ; ...y.rr.....
        !byte $05,$70,$00   ; ..yyyr......
        !byte $01,$40,$00   ; ...yy.......
        !byte $04,$40,$00   ; ..y.y.......
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte 0
!if * > BUF_B { !error "sprite shapes run into BUF_B" }

; =====================================================================
;  TITLE LOGO LETTER SPRITES (hires, 16px wide, blocks 240-246 @ $3C00)
;  Baseline art; refine pixel shapes at the screenshot verify step.
; =====================================================================
* = $3c00                        ; sprite blocks 240-246: title logo letters (free bank-0 tail, no ROM shadow)
glyph_A     ; block 240 (21 rows × 3 + 1 pad = 64 bytes)
        !byte $00,$00,$00, $00,$00,$00, $00,$00,$00             ; rows  0- 2 blank (top margin)
        !byte $0f,$c0,$00, $1f,$e0,$00, $38,$1c,$00, $38,$1c,$00  ; rows  3- 6 apex+sides (A peak widens)
        !byte $3f,$fc,$00, $3f,$fc,$00, $38,$1c,$00, $38,$1c,$00  ; rows  7-10 crossbar+sides
        !byte $38,$1c,$00, $38,$1c,$00, $38,$1c,$00, $38,$1c,$00  ; rows 11-14 parallel sides descend
        !byte $38,$1c,$00, $38,$1c,$00, $00,$00,$00              ; rows 15-17 feet + blank
        !byte $00,$00,$00, $00,$00,$00, $00,$00,$00              ; rows 18-20 blank (bottom margin)
        !byte $00                                                 ; pad to 64 bytes
glyph_R     ; block 241 (21 rows × 3 + 1 pad = 64 bytes)
        !byte $00,$00,$00, $00,$00,$00, $00,$00,$00             ; rows  0- 2 blank
        !byte $3f,$fc,$00, $3f,$fc,$00, $38,$1c,$00, $38,$1c,$00  ; rows  3- 6 top bar + right serif
        !byte $38,$1c,$00, $3f,$fc,$00, $3f,$fc,$00, $38,$e0,$00  ; rows  7-10 mid crossbar, leg begins
        !byte $38,$70,$00, $38,$38,$00, $38,$1c,$00, $38,$1c,$00  ; rows 11-14 diagonal leg fans right
        !byte $38,$0e,$00, $38,$0e,$00, $00,$00,$00              ; rows 15-17 leg kicks right + blank
        !byte $00,$00,$00, $00,$00,$00, $00,$00,$00              ; rows 18-20 blank
        !byte $00                                                 ; pad to 64 bytes
glyph_E     ; block 242 (21 rows × 3 + 1 pad = 64 bytes)
; Note: block 242 also used for the second 'E' in "ARE" (logoPtrs index 7 = 242).
        !byte $00,$00,$00, $00,$00,$00, $00,$00,$00             ; rows  0- 2 blank
        !byte $3f,$fc,$00, $3f,$fc,$00, $38,$00,$00, $38,$00,$00  ; rows  3- 6 top bar + left stem
        !byte $3f,$fc,$00, $3f,$fc,$00, $38,$00,$00, $38,$00,$00  ; rows  7-10 mid bar + left stem
        !byte $38,$00,$00, $3f,$fc,$00, $3f,$fc,$00, $00,$00,$00  ; rows 11-14 left stem + bottom bar
        !byte $00,$00,$00, $00,$00,$00, $00,$00,$00              ; rows 15-17 blank
        !byte $00,$00,$00, $00,$00,$00, $00,$00,$00              ; rows 18-20 blank
        !byte $00                                                 ; pad to 64 bytes
glyph_dash  ; block 243 (21 rows × 3 + 1 pad = 64 bytes)
        !byte $00,$00,$00, $00,$00,$00, $00,$00,$00             ; rows  0- 2 blank
        !byte $00,$00,$00, $00,$00,$00, $00,$00,$00, $00,$00,$00  ; rows  3- 6 blank (above dash)
        !byte $0f,$f0,$00, $0f,$f0,$00, $00,$00,$00, $00,$00,$00  ; rows  7-10 dash stroke (centered)
        !byte $00,$00,$00, $00,$00,$00, $00,$00,$00, $00,$00,$00  ; rows 11-14 blank (below dash)
        !byte $00,$00,$00, $00,$00,$00, $00,$00,$00              ; rows 15-17 blank
        !byte $00,$00,$00, $00,$00,$00, $00,$00,$00              ; rows 18-20 blank
        !byte $00                                                 ; pad to 64 bytes
glyph_T     ; block 244 (21 rows × 3 + 1 pad = 64 bytes)
        !byte $00,$00,$00, $00,$00,$00, $00,$00,$00             ; rows  0- 2 blank
        !byte $3f,$fc,$00, $3f,$fc,$00, $03,$c0,$00, $03,$c0,$00  ; rows  3- 6 full-width top bar + stem
        !byte $03,$c0,$00, $03,$c0,$00, $03,$c0,$00, $03,$c0,$00  ; rows  7-10 stem descends
        !byte $03,$c0,$00, $03,$c0,$00, $03,$c0,$00, $00,$00,$00  ; rows 11-14 stem base + blank
        !byte $00,$00,$00, $00,$00,$00, $00,$00,$00              ; rows 15-17 blank
        !byte $00,$00,$00, $00,$00,$00, $00,$00,$00              ; rows 18-20 blank
        !byte $00                                                 ; pad to 64 bytes
glyph_Y     ; block 245 (21 rows × 3 + 1 pad = 64 bytes)
        !byte $00,$00,$00, $00,$00,$00, $00,$00,$00             ; rows  0- 2 blank
        !byte $38,$1c,$00, $38,$1c,$00, $1c,$38,$00, $0e,$70,$00  ; rows  3- 6 arms spread wide
        !byte $07,$e0,$00, $03,$c0,$00, $03,$c0,$00, $03,$c0,$00  ; rows  7-10 arms merge into stem
        !byte $03,$c0,$00, $03,$c0,$00, $03,$c0,$00, $00,$00,$00  ; rows 11-14 stem descends
        !byte $00,$00,$00, $00,$00,$00, $00,$00,$00              ; rows 15-17 blank
        !byte $00,$00,$00, $00,$00,$00, $00,$00,$00              ; rows 18-20 blank
        !byte $00                                                 ; pad to 64 bytes
glyph_P     ; block 246 (21 rows × 3 + 1 pad = 64 bytes)
        !byte $00,$00,$00, $00,$00,$00, $00,$00,$00             ; rows  0- 2 blank
        !byte $3f,$fc,$00, $3f,$fc,$00, $38,$1c,$00, $38,$1c,$00  ; rows  3- 6 top bar + right bump
        !byte $3f,$fc,$00, $3f,$fc,$00, $38,$00,$00, $38,$00,$00  ; rows  7-10 mid bar closes bump, stem
        !byte $38,$00,$00, $38,$00,$00, $38,$00,$00, $00,$00,$00  ; rows 11-14 left stem only
        !byte $00,$00,$00, $00,$00,$00, $00,$00,$00              ; rows 15-17 blank
        !byte $00,$00,$00, $00,$00,$00, $00,$00,$00              ; rows 18-20 blank
        !byte $00                                                 ; pad to 64 bytes

; =====================================================================
;  PICKUP SHAPES AND SIDE SHOT (blocks 247-251), after the title letters
; =====================================================================
pk_spread   ; pickup: spread shot
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $0a,$aa,$a0   ; ..########..
        !byte $28,$00,$28   ; .##......##.
        !byte $80,$00,$02   ; #..........#
        !byte $80,$01,$52   ; #......yyy.#
        !byte $80,$15,$02   ; #....yyy...#
        !byte $81,$50,$02   ; #..yyy.....#
        !byte $85,$55,$52   ; #.yyyyyyyy.#
        !byte $81,$50,$02   ; #..yyy.....#
        !byte $80,$15,$02   ; #....yyy...#
        !byte $80,$01,$52   ; #......yyy.#
        !byte $80,$00,$02   ; #..........#
        !byte $28,$00,$28   ; .##......##.
        !byte $0a,$aa,$a0   ; ..########..
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte 0
pk_speed    ; pickup: speed
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $0a,$aa,$a0   ; ..########..
        !byte $28,$00,$28   ; .##......##.
        !byte $80,$00,$02   ; #..........#
        !byte $85,$05,$02   ; #.yy..yy...#
        !byte $81,$41,$42   ; #..yy..yy..#
        !byte $80,$50,$52   ; #...yy..yy.#
        !byte $80,$50,$52   ; #...yy..yy.#
        !byte $81,$41,$42   ; #..yy..yy..#
        !byte $85,$05,$02   ; #.yy..yy...#
        !byte $80,$00,$02   ; #..........#
        !byte $80,$00,$02   ; #..........#
        !byte $28,$00,$28   ; .##......##.
        !byte $0a,$aa,$a0   ; ..########..
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte 0
pk_shield   ; pickup: shield
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $0a,$aa,$a0   ; ..########..
        !byte $28,$00,$28   ; .##......##.
        !byte $80,$00,$02   ; #..........#
        !byte $85,$55,$52   ; #.yyyyyyyy.#
        !byte $85,$55,$52   ; #.yyyyyyyy.#
        !byte $85,$55,$52   ; #.yyyyyyyy.#
        !byte $85,$55,$52   ; #.yyyyyyyy.#
        !byte $81,$55,$42   ; #..yyyyyy..#
        !byte $80,$55,$02   ; #...yyyy...#
        !byte $80,$14,$02   ; #....yy....#
        !byte $80,$00,$02   ; #..........#
        !byte $28,$00,$28   ; .##......##.
        !byte $0a,$aa,$a0   ; ..########..
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte 0
pk_bonus    ; pickup: bonus points
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $0a,$aa,$a0   ; ..########..
        !byte $28,$00,$28   ; .##......##.
        !byte $80,$00,$02   ; #..........#
        !byte $80,$14,$02   ; #....yy....#
        !byte $80,$14,$02   ; #....yy....#
        !byte $85,$55,$52   ; #.yyyyyyyy.#
        !byte $81,$55,$42   ; #..yyyyyy..#
        !byte $80,$55,$02   ; #...yyyy...#
        !byte $81,$55,$42   ; #..yyyyyy..#
        !byte $85,$00,$52   ; #.yy....yy.#
        !byte $80,$00,$02   ; #..........#
        !byte $28,$00,$28   ; .##......##.
        !byte $0a,$aa,$a0   ; ..########..
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte 0
spr_side    ; side shot of a spread
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$2a,$00   ; .....###....
        !byte $03,$aa,$00   ; ...r####....
        !byte $00,$2a,$00   ; .....###....
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte 0

; =====================================================================
;  BACKGROUND MUSIC  (ported from musical_score.asm — Dies Irae battle
;  remix; lead V1 pulse / bass V2 pulse / drums V3 noise+triangle)
;  Lives at $4000: outside VIC bank 0, so neither the <$2000 code
;  ceiling nor the <$3800 data ceiling is affected.
; =====================================================================
* = $3f00                       ; blocks 252-255: the ship climbing and diving
ship_up     ; climbing: you see the belly (block 252)
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $3c,$00,$00   ; .rr.........
        !byte $3a,$00,$00   ; .r##........
        !byte $0a,$8f,$00   ; ..###.rr....
        !byte $02,$a7,$f0   ; ...###yrrr..
        !byte $0e,$aa,$a8   ; ..r########.
        !byte $0e,$aa,$aa   ; ..r#########
        !byte $02,$ff,$f8   ; ...#rrrrrr#.
        !byte $02,$ab,$00   ; ...####r....
        !byte $0a,$a0,$00   ; ..####......
        !byte $3f,$00,$00   ; .rrr........
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte 0
ship_up_s   ; climbing, shield (block 253)
        !byte $00,$00,$00   ; ............
        !byte $0a,$aa,$80   ; ..#######...
        !byte $00,$00,$28   ; .........##.
        !byte $00,$00,$02   ; ...........#
        !byte $00,$00,$02   ; ...........#
        !byte $00,$00,$02   ; ...........#
        !byte $3c,$00,$02   ; .rr........#
        !byte $3a,$00,$02   ; .r##.......#
        !byte $0a,$8f,$00   ; ..###.rr....
        !byte $02,$a7,$f0   ; ...###yrrr..
        !byte $0e,$aa,$a8   ; ..r########.
        !byte $0e,$aa,$aa   ; ..r#########
        !byte $02,$ff,$f8   ; ...#rrrrrr#.
        !byte $02,$ab,$02   ; ...####r...#
        !byte $0a,$a0,$02   ; ..####.....#
        !byte $3f,$00,$02   ; .rrr.......#
        !byte $00,$00,$02   ; ...........#
        !byte $00,$00,$02   ; ...........#
        !byte $00,$00,$28   ; .........##.
        !byte $0a,$aa,$80   ; ..#######...
        !byte $00,$00,$00   ; ............
        !byte 0
ship_down   ; diving: you see the top (block 254)
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $fc,$00,$00   ; rrr.........
        !byte $2a,$00,$00   ; .###........
        !byte $3a,$80,$00   ; .r###.......
        !byte $0a,$af,$f0   ; ..####rrrr..
        !byte $02,$a7,$fc   ; ...###yrrrr.
        !byte $0e,$aa,$a8   ; ..r########.
        !byte $0e,$aa,$aa   ; ..r#########
        !byte $02,$aa,$00   ; ...#####....
        !byte $0a,$00,$00   ; ..##........
        !byte $3c,$00,$00   ; .rr.........
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte 0
ship_down_s ; diving, shield (block 255)
        !byte $00,$00,$00   ; ............
        !byte $0a,$aa,$80   ; ..#######...
        !byte $00,$00,$28   ; .........##.
        !byte $00,$00,$02   ; ...........#
        !byte $00,$00,$02   ; ...........#
        !byte $fc,$00,$02   ; rrr........#
        !byte $2a,$00,$02   ; .###.......#
        !byte $3a,$80,$02   ; .r###......#
        !byte $0a,$af,$f0   ; ..####rrrr..
        !byte $02,$a7,$fc   ; ...###yrrrr.
        !byte $0e,$aa,$a8   ; ..r########.
        !byte $0e,$aa,$aa   ; ..r#########
        !byte $02,$aa,$00   ; ...#####....
        !byte $0a,$00,$02   ; ..##.......#
        !byte $3c,$00,$02   ; .rr........#
        !byte $00,$00,$02   ; ...........#
        !byte $00,$00,$02   ; ...........#
        !byte $00,$00,$02   ; ...........#
        !byte $00,$00,$28   ; .........##.
        !byte $0a,$aa,$80   ; ..#######...
        !byte $00,$00,$00   ; ............
        !byte 0

* = $4000                        ; music block: OUTSIDE VIC bank 0, exempt from both memory ceilings

; music_init: stream pointers + the music-owned V1/V2 voice setup.
; Called once at boot after sid_init. Does NOT touch $d418 (sid_init owns it).
music_init                       ; one-time music setup: voice programs + stream pointers (boot, after sid_init)
        ; voice 1 (lead) pulse 50%, punchy-singing envelope
        lda #$00                 ; V1 pulse width lo = 0...
        sta $d402               ; V1 pulse width lo — lower byte of pulse width ($0800 = 50%)
        lda #$08                 ; ...hi = 8 -> 50% duty square for the lead
        sta $d403               ; V1 pulse width hi — upper byte: $08xx ≈ 50% duty cycle
        lda #$1a                 ; V1 AD: attack 1, decay 10 — punchy, singing lead envelope
        sta $d405               ; V1 AD: atk1 dec10 — fast attack, medium decay for punchy tone
        lda #$a8                 ; V1 SR: sustain 10, release 8
        sta $d406               ; V1 SR: sus10 rel8 — high sustain, medium release (singing hold)
        ; voice 2 (bass) pulse, plucky
        lda #$00                 ; V2 pulse width lo = 0...
        sta $d409               ; V2 pulse width lo — 50% duty cycle low byte
        lda #$08                 ; ...hi = 8 -> 50% duty for the bass
        sta $d40a               ; V2 pulse width hi — 50% duty cycle high byte
        lda #$0a                 ; V2 AD: attack 0, decay 10 — plucky bass envelope
        sta $d40c               ; V2 AD: atk0 dec10 — instant attack, medium decay (pluck snap)
        lda #$06                 ; V2 SR: sustain 0, release 6
        sta $d40d               ; V2 SR: sus0 rel6 — no sustain, medium release (staccato bass)
        ; stream pointers + countdowns (0 -> load on first tick)
        lda #<mus_lead_data      ; point the lead stream at its first (note,duration) pair
        sta mus_lead_ptr        ; lead stream pointer low — points to first (note,dur) pair
        lda #>mus_lead_data      ; (hi byte of the lead stream address)
        sta mus_lead_ptr+1      ; lead stream pointer high
        lda #<mus_bass_data      ; point the bass stream at its start
        sta mus_bass_ptr        ; bass stream pointer low
        lda #>mus_bass_data      ; (hi byte of the bass stream address)
        sta mus_bass_ptr+1      ; bass stream pointer high
        lda #<mus_drum_data      ; point the drum stream at its start
        sta mus_drum_ptr        ; drum stream pointer low
        lda #>mus_drum_data      ; (hi byte of the drum stream address)
        sta mus_drum_ptr+1      ; drum stream pointer high
        lda #0                   ; countdowns = 0 -> every voice loads its first note on the first tick
        sta mus_lead_cd         ; lead countdown = 0 so first tick immediately loads a note
        sta mus_bass_cd         ; bass countdown = 0 (same: load on first tick)
        sta mus_drum_cd         ; drum countdown = 0 (same)
        rts                      ; silent until the first music_tick fires the streams

; music_tick: advance all three voices one frame (50 Hz).
; Called from sound_update each game frame. Order: lead, bass, drums.
music_tick                       ; per-frame driver: advance all three voices (called from sound_update, 50 Hz)
        jsr mtick_lead          ; advance lead melody voice (V1 pulse)
        jsr mtick_bass          ; advance bass line voice (V2 pulse)
        jsr mtick_drums         ; advance drum voice (V3 noise/triangle, SFX-aware)
        rts                      ; one frame of music done

; ---- LEAD (voice 1, pulse) -----------------------------------------
; Each tick: decrement countdown; when zero, fetch next (note,dur) pair from stream.
; note=0 -> rest (gate off); nonzero -> index into mus_freqLo/Hi tables, gate on.
mtick_lead                       ; lead: (note,duration) stream player on SID voice 1
        lda mus_lead_cd         ; countdown to next note change (frames)
        bne mtl_dec             ; still counting: skip to decrement
        ldy #0                   ; read the stream's next byte: the note index
        lda (mus_lead_ptr),y    ; fetch note index from stream (byte 0 of pair)
        cmp #$ff                ; $ff = loop sentinel
        bne mtl_g              ; not sentinel: use value as-is
        lda #<mus_lead_data : sta mus_lead_ptr    ; rewind stream pointer low byte
        lda #>mus_lead_data : sta mus_lead_ptr+1  ; rewind stream pointer high byte
        ldy #0                   ; re-read byte 0 after wrapping back to the stream start ($ff = loop)
        lda (mus_lead_ptr),y    ; reload first note after rewind
mtl_g   sta mus_tmp             ; stash note index in scratch
        iny                      ; advance to the pair's second byte: duration in frames
        lda (mus_lead_ptr),y    ; fetch duration (byte 1 of pair) in frames
        sta mus_lead_cd         ; store as new countdown
        lda mus_lead_ptr : clc : adc #2 : sta mus_lead_ptr   ; advance ptr past this pair (low)
        bcc mtl_t : inc mus_lead_ptr+1                       ; carry -> bump high byte
mtl_t   lda mus_tmp             ; retrieve note index
        bne mtl_on              ; nonzero = pitched note
        lda #$40 : sta $d404    ; note 0 = rest: pulse waveform, gate off (silence V1)
        jmp mtl_dec             ; skip freq write, just decrement
mtl_on  tax                      ; note index -> X for the frequency table lookup
        lda mus_freqLo,x : sta $d400  ; V1 freq low byte from table (note X)
        lda mus_freqHi,x : sta $d401  ; V1 freq high byte from table
        lda #$40 : sta $d404          ; pulse + gate off: retrigger envelope from zero
        lda #$41 : sta $d404          ; pulse + gate on: start new note (ADSR fires)
mtl_dec dec mus_lead_cd         ; count down this note's remaining frames
        rts                      ; note started; the countdown holds it for its duration

; ---- BASS (voice 2, pulse) -----------------------------------------
; Identical structure to mtick_lead but drives V2 registers ($D407-$D40B).
mtick_bass                       ; bass: same (note,duration) stream player on SID voice 2
        lda mus_bass_cd         ; countdown for bass voice
        bne mtb_dec             ; still counting: decrement only
        ldy #0                   ; read the next note index
        lda (mus_bass_ptr),y    ; fetch note index from bass stream
        cmp #$ff                ; loop sentinel?
        bne mtb_g                ; not the $ff loop terminator -> play it
        lda #<mus_bass_data : sta mus_bass_ptr    ; rewind bass stream low byte
        lda #>mus_bass_data : sta mus_bass_ptr+1  ; rewind bass stream high byte
        ldy #0                   ; re-read after wrapping to the loop start
        lda (mus_bass_ptr),y    ; reload first note after rewind
mtb_g   sta mus_tmp             ; stash note index
        iny                      ; duration byte of the pair
        lda (mus_bass_ptr),y    ; fetch duration in frames
        sta mus_bass_cd         ; store as countdown
        lda mus_bass_ptr : clc : adc #2 : sta mus_bass_ptr   ; advance ptr (low)
        bcc mtb_t : inc mus_bass_ptr+1                       ; carry -> bump high byte
mtb_t   lda mus_tmp             ; retrieve note index
        bne mtb_on              ; nonzero = pitched note
        lda #$40 : sta $d40b    ; rest: V2 pulse + gate off
        jmp mtb_dec              ; rest: gate off only, no new note this step
mtb_on  tax                      ; note index -> X for the freq lookup
        lda mus_freqLo,x : sta $d407  ; V2 freq low byte (note X)
        lda mus_freqHi,x : sta $d408  ; V2 freq high byte
        lda #$40 : sta $d40b          ; V2 pulse + gate off (retrigger)
        lda #$41 : sta $d40b          ; V2 pulse + gate on
mtb_dec dec mus_bass_cd         ; decrement bass countdown
        rts                      ; bass note running

; ---- DRUMS (voice 3, noise/triangle) -------------------------------
; Structured differently: decrement first, load on zero. This means the
; duration byte is a "hold frames" count before the NEXT hit fires.
; SFX steal: if sfxTimer+2 is nonzero, a sound effect owns V3 — advance
; the stream pointer silently so the beat stays in time, but skip all
; V3 register writes so SFX is not interrupted.
mtick_drums                      ; drums: kick/snare/hat hits on SID voice 3 (shared with the SFX engine)
        lda mus_drum_cd         ; frames remaining on current drum entry
        beq mtd_load            ; countdown expired: fetch next entry
        dec mus_drum_cd         ; still counting: decrement and return
        rts                      ; mid-step: nothing to do this frame
mtd_load ldy #0                  ; countdown expired: read the next drum step
        lda (mus_drum_ptr),y    ; fetch hit type: 0=rest, 1=kick, 2=snare, 3=hat; $ff=loop
        cmp #$ff                ; loop sentinel?
        bne mtd_g                ; not the terminator -> use it
        lda #<mus_drum_data : sta mus_drum_ptr    ; rewind drum stream low byte
        lda #>mus_drum_data : sta mus_drum_ptr+1  ; rewind drum stream high byte
        ldy #0                   ; re-read after wrapping the drum pattern
        lda (mus_drum_ptr),y    ; reload first entry after rewind
mtd_g   sta mus_tmp             ; stash hit type
        iny                      ; duration byte
        lda (mus_drum_ptr),y    ; fetch duration (frames until next entry)
        sta mus_drum_cd         ; store countdown
        lda mus_drum_ptr : clc : adc #2 : sta mus_drum_ptr   ; advance ptr (low)
        bcc mtd_t : inc mus_drum_ptr+1                       ; carry -> bump high byte
mtd_t   lda mus_tmp             ; retrieve hit type
        bne mtd_hit                     ; nonzero -> a drum hit
        jmp mtd_dec                     ; 0 -> rest (let prev decay)
mtd_hit ; SFX steal: while an effect owns V3, advance silently (beat stays
        ; in time) but write no V3 registers; drums resume next hit after.
        lda sfxTimer+2          ; check if SFX engine is using V3 (nonzero = owned by SFX)
        beq mtd_free            ; zero = V3 is free for drums
        jmp mtd_dec              ; stolen: skip kick/snare/hat writes
mtd_free                         ; V3 free (no SFX live) -> actually play the hit
        lda mus_tmp              ; reload hit type (sfxTimer+2 check clobbered A)
        cmp #1                   ; hit type 1 = kick drum?
        bne mtd_sn               ; not a kick -> check snare
        ; kick: low triangle, fast decay
        lda #$06 : sta $d413    ; V3 AD: fast attack, short decay (thud envelope)
        lda #$00 : sta $d414    ; V3 SR: no sustain, instant release
        lda #$80 : sta $d40e    ; V3 freq lo = $0080 — very low triangle pitch (kick fundamental)
        lda #$04 : sta $d40f    ; V3 freq hi = $0480 — low bass thud frequency
        lda #$10 : sta $d412    ; V3 ctrl: triangle waveform, gate off (retrigger)
        lda #$11 : sta $d412    ; V3 ctrl: triangle waveform, gate on (kick fires)
        jmp mtd_dec              ; kick started
mtd_sn  cmp #2                  ; hit type 2 = snare?
        bne mtd_hat              ; not a snare -> hi-hat
        ; snare: mid noise
        lda #$06 : sta $d413    ; V3 AD: fast attack, short decay
        lda #$00 : sta $d414    ; V3 SR: no sustain, instant release
        lda #$00 : sta $d40e    ; V3 freq lo = $2000 — mid-range noise pitch
        lda #$20 : sta $d40f    ; V3 freq hi
        lda #$80 : sta $d412    ; V3 ctrl: noise waveform, gate off (retrigger)
        lda #$81 : sta $d412    ; V3 ctrl: noise waveform, gate on (snare fires)
        jmp mtd_dec              ; snare started
mtd_hat ; hi-hat: high noise, very fast decay
        lda #$02 : sta $d413    ; V3 AD: instant attack, very short decay (tick)
        lda #$00 : sta $d414    ; V3 SR: no sustain, instant release
        lda #$00 : sta $d40e    ; V3 freq lo = $7000 — high-pitched noise (hi-hat)
        lda #$70 : sta $d40f    ; V3 freq hi
        lda #$80 : sta $d412    ; V3 ctrl: noise, gate off (retrigger)
        lda #$81 : sta $d412    ; V3 ctrl: noise, gate on (hat fires)
mtd_dec dec mus_drum_cd         ; decrement drum countdown
        rts                      ; drum step done; the countdown times the gap to the next hit

; =====================================================================
;  MUSIC DATA (verbatim from musical_score.asm, labels mus_-prefixed)
; =====================================================================
; Frequency lookup tables: 50 entries (indices 1-49 used; index 0 = rest placeholder).
; Values are SID PAL frequency register words for notes across ~4 octaves.
mus_freqLo                       ; SID frequency lo bytes for note indices 0-49 (pairs with mus_freqHi)
         !byte 0,90,156,226,45,123,207,39,133,232,81,193,55,180,56,196,89,247,157,78,10,208,162,129,109,103,112,137,178,237,59,156,19,160,69,2,218,206,224,17,100,218,118,57,38,64,137,4,180,156  ; freq low bytes, index 0-49
mus_freqHi                       ; SID frequency hi bytes (together: the 16-bit SID frequency per note)
         !byte 0,4,4,4,5,5,5,6,6,6,7,7,8,8,9,9,10,10,11,12,13,13,14,15,16,17,18,19,20,21,23,24,26,27,29,31,32,34,36,39,41,43,46,49,52,55,58,62,65,69  ; freq high bytes, index 0-49

; --- streams: pairs of (value, duration-in-frames); $ff = loop ---
; Lead melody: Dies Irae theme on V1 pulse. Opens with ~6.4s of intro rests,
; then two full 8-note theme statements, an octave-up repeat (indexes 42-49),
; a return to the lower theme, and a descending run before a held final note.
mus_lead_data                    ; lead stream: (note,duration) pairs, $ff = loop — the Dies Irae theme sections
         !byte 0,80,0,80,0,80,0,40,34,10,35,10,37,10,39,10   ; intro rests (240 frames ~4.8s), then Dies Irae opening 4-note motif
         !byte 30,10,30,10,29,10,30,10,27,10,25,10,27,10,27,10  ; theme phrase A, quarter-ish notes at 10 frames each
         !byte 30,10,34,10,32,10,30,10,32,10,29,10,27,10,27,10  ; theme phrase B, descending answering line
         !byte 30,10,30,10,29,10,30,10,27,10,25,10,27,10,27,10  ; theme phrase A repeat
         !byte 30,10,34,10,32,10,30,10,32,10,29,10,27,10,27,10  ; theme phrase B repeat
         !byte 42,10,42,10,41,10,42,10,39,10,37,10,39,10,39,10  ; octave-up phrase A (indexes 39-42 = same intervals)
         !byte 42,10,46,10,44,10,42,10,44,10,41,10,39,10,39,10  ; octave-up phrase B
         !byte 42,10,42,10,41,10,42,10,39,10,37,10,39,10,39,10  ; octave-up phrase A repeat
         !byte 42,10,46,10,44,10,42,10,44,10,41,10,39,10,39,10  ; octave-up phrase B repeat
         !byte 30,10,30,10,29,10,30,10,27,10,25,10,27,10,27,10  ; return to lower register phrase A
         !byte 30,10,34,10,32,10,30,10,32,10,29,10,27,10,27,10  ; lower phrase B
         !byte 30,10,30,10,29,10,30,10,27,10,25,10,27,10,27,10  ; lower phrase A final statement
         !byte 39,5,37,5,35,5,34,5,32,5,30,5,29,5,27,5         ; descending run at half duration (5 frames = faster)
         !byte 27,40,255                                          ; final held note (40 frames ~0.8s), then loop

; Bass line: repeated single-note pedal tones underpinning the Dies Irae harmony.
; Four root-position pedal notes (indexes 15,13,11,10) each repeated 8× at 10 frames.
; Later adds octave-interval leaps (e.g. 15+12=27) for harmonic variation in final section.
mus_bass_data                    ; bass stream: driving 8th-note D-C-Bb-A line, galloping octaves in the climax
         !byte 15,10,15,10,15,10,15,10,15,10,15,10,15,10,15,10  ; pedal note 15 (root), 8× — first chord block
         !byte 13,10,13,10,13,10,13,10,13,10,13,10,13,10,13,10  ; pedal note 13 (minor VI), 8× — second chord
         !byte 11,10,11,10,11,10,11,10,11,10,11,10,11,10,11,10  ; pedal note 11 (IV), 8× — third chord
         !byte 10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10  ; pedal note 10 (III), 8× — fourth chord
         !byte 15,10,15,10,15,10,15,10,15,10,15,10,15,10,15,10  ; chord block 1 repeat
         !byte 13,10,13,10,13,10,13,10,13,10,13,10,13,10,13,10  ; chord block 2 repeat
         !byte 11,10,11,10,11,10,11,10,11,10,11,10,11,10,11,10  ; chord block 3 repeat
         !byte 10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10  ; chord block 4 repeat
         !byte 15,10,15,10,15,10,15,10,15,10,15,10,15,10,15,10  ; chord block 1 third pass
         !byte 13,10,13,10,13,10,13,10,13,10,13,10,13,10,13,10  ; chord block 2 third pass
         !byte 11,10,11,10,11,10,11,10,11,10,11,10,11,10,11,10  ; chord block 3 third pass
         !byte 10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10  ; chord block 4 third pass
         !byte 15,10,15,10,27,10,15,10,15,10,27,10,15,10,15,10  ; block 1 with octave leaps (note 27 = 15+12 = root+oct)
         !byte 13,10,13,10,25,10,13,10,13,10,25,10,13,10,13,10  ; block 2 with octave leaps (25 = 13+12)
         !byte 11,10,11,10,23,10,11,10,11,10,23,10,11,10,11,10  ; block 3 with octave leaps (23 = 11+12)
         !byte 10,10,10,10,22,10,10,10,10,10,22,10,10,10,10,10  ; block 4 with octave leaps (22 = 10+12)
         !byte 255                                                 ; loop sentinel

; Drum pattern: pairs (hit_type, dur=5). Type: 1=kick, 2=snare, 3=hat, 0=rest.
; Pattern per 8-entry row: K-R-H-R-S-R-K-R or K-R-H-R-S-R-K-H (last beat varies).
; Each entry = 5 frames at 50Hz -> 10 entries/second. Rows 1,3,5... end with hat fill.
; Last row before loop ends with four consecutive snares (fill / turnaround).
mus_drum_data                    ; drum stream: (hit,duration) pairs — 1=kick 2=snare 3=hat, $ff = loop
         !byte 1,5,0,5,3,5,0,5,2,5,0,5,1,5,0,5   ; bar 1:  K rest H rest S rest K rest
         !byte 1,5,0,5,3,5,0,5,2,5,0,5,1,5,3,5   ; bar 2:  K rest H rest S rest K hat (fill)
         !byte 1,5,0,5,3,5,0,5,2,5,0,5,1,5,0,5   ; bar 3:  K rest H rest S rest K rest
         !byte 1,5,0,5,3,5,0,5,2,5,0,5,1,5,3,5   ; bar 4:  K rest H rest S rest K hat
         !byte 1,5,0,5,3,5,0,5,2,5,0,5,1,5,0,5   ; bar 5:  K rest H rest S rest K rest
         !byte 1,5,0,5,3,5,0,5,2,5,0,5,1,5,3,5   ; bar 6:  K rest H rest S rest K hat
         !byte 1,5,0,5,3,5,0,5,2,5,0,5,1,5,0,5   ; bar 7:  K rest H rest S rest K rest
         !byte 1,5,0,5,3,5,0,5,2,5,0,5,1,5,3,5   ; bar 8:  K rest H rest S rest K hat
         !byte 1,5,0,5,3,5,0,5,2,5,0,5,1,5,0,5   ; bar 9:  K rest H rest S rest K rest
         !byte 1,5,0,5,3,5,0,5,2,5,0,5,1,5,3,5   ; bar 10: K rest H rest S rest K hat
         !byte 1,5,0,5,3,5,0,5,2,5,0,5,1,5,0,5   ; bar 11: K rest H rest S rest K rest
         !byte 1,5,0,5,3,5,0,5,2,5,0,5,1,5,3,5   ; bar 12: K rest H rest S rest K hat
         !byte 1,5,0,5,3,5,0,5,2,5,0,5,1,5,0,5   ; bar 13: K rest H rest S rest K rest
         !byte 1,5,0,5,3,5,0,5,2,5,0,5,1,5,3,5   ; bar 14: K rest H rest S rest K hat
         !byte 1,5,0,5,3,5,0,5,2,5,0,5,1,5,0,5   ; bar 15: K rest H rest S rest K rest
         !byte 1,5,0,5,3,5,0,5,2,5,2,5,2,5,2,5   ; bar 16: K rest H rest S S S S (snare fill / turnaround)
         !byte 1,5,0,5,3,5,0,5,2,5,0,5,1,5,0,5   ; bar 17: K rest H rest S rest K rest
         !byte 1,5,0,5,3,5,0,5,2,5,0,5,1,5,3,5   ; bar 18: K rest H rest S rest K hat
         !byte 1,5,0,5,3,5,0,5,2,5,0,5,1,5,0,5   ; bar 19: K rest H rest S rest K rest
         !byte 1,5,0,5,3,5,0,5,2,5,0,5,1,5,3,5   ; bar 20: K rest H rest S rest K hat
         !byte 1,5,0,5,3,5,0,5,2,5,0,5,1,5,0,5   ; bar 21: K rest H rest S rest K rest
         !byte 1,5,0,5,3,5,0,5,2,5,0,5,1,5,3,5   ; bar 22: K rest H rest S rest K hat
         !byte 1,5,0,5,3,5,0,5,2,5,0,5,1,5,0,5   ; bar 23: K rest H rest S rest K rest
         !byte 1,5,0,5,3,5,0,5,2,5,0,5,1,5,3,5   ; bar 24: K rest H rest S rest K hat
         !byte 1,5,0,5,3,5,0,5,2,5,0,5,1,5,0,5   ; bar 25: K rest H rest S rest K rest
         !byte 1,5,0,5,3,5,0,5,2,5,0,5,1,5,3,5   ; bar 26: K rest H rest S rest K hat
         !byte 1,5,0,5,3,5,0,5,2,5,0,5,1,5,0,5   ; bar 27: K rest H rest S rest K rest
         !byte 1,5,0,5,3,5,0,5,2,5,0,5,1,5,3,5   ; bar 28: K rest H rest S rest K hat
         !byte 1,5,0,5,3,5,0,5,2,5,0,5,1,5,0,5   ; bar 29: K rest H rest S rest K rest
         !byte 1,5,0,5,3,5,0,5,2,5,0,5,1,5,3,5   ; bar 30: K rest H rest S rest K hat
         !byte 1,5,0,5,3,5,0,5,2,5,0,5,1,5,0,5   ; bar 31: K rest H rest S rest K rest
         !byte 1,5,0,5,3,5,0,5,2,5,2,5,2,5,2,5   ; bar 32: K rest H rest S S S S (snare fill / loop point)
         !byte 255                                  ; loop sentinel — restart from bar 1

; =====================================================================
;  STAGES, FORMATIONS, AIMED FIRE & BOSS
;  Lives after the music (~$45d5): outside VIC bank 0, so it uses none
;  of the scarce space below the $2000 charset. Must end before the
;  splash data at $5800 (checked at the end of this block).
;
;  A STAGE is lvWaves formations, then the boss. Beating the boss starts
;  the next stage. Every difficulty knob is one row of the lv* tables
;  below, indexed by `level` (0..7; stage 9+ stays on the last column).
; =====================================================================
;                stage:  1   2   3   4   5   6   7   8+
lvSpeed     !byte   4,  4,  4,  5,  5,  6,  7,  8   ; enemy speed in HALF pixels/frame
lvGap       !byte 115,102, 90, 78, 68, 58, 50, 44   ; frames between formations
lvWaves     !byte   5,  6,  6,  7,  7,  8,  8,  9   ; formations before the boss
lvWaveLo    !byte   0,  1,  2,  4,  6,  8,  8,  8   ; first of the 8 waves this stage picks from
lvFire      !byte 205,190,160,132,106, 84, 68, 54   ; frames between enemy shots
lvTurret    !byte 255,250,235,212,186,160,136,116   ; frames between the shots of a turret
lvBulSpd    !byte   3,  3,  3,  3,  4,  4,  5,  5   ; enemy bullet speed (keep above enemy speed)
lvBossHP    !byte  10, 13, 17, 20, 23, 25, 27, 28   ; boss hit points (max 28 = full HUD bar)
lvBossRate  !byte  78, 69, 59, 51, 44, 38, 32, 28   ; frames between boss attacks
LV_MAX = 7

; --- formation shapes: 5 members each, Y offset and frames until the NEXT member ---
SH_LINE = 0                     ; one behind the other
SH_VEE  = 5                     ; arrowhead, tip first
SH_WALL = 10                    ; column of 4 with a gap in the middle
SH_DOWN = 15                    ; staircase, falling
SH_UP   = 20                    ; staircase, rising
SH_PINC = 25                    ; pairs, top and bottom
shDY        !byte   0,  0,  0,  0,  0               ; line
            !byte   0,-18, 18,-36, 36               ; vee
            !byte -60,-30, 30, 60,  0               ; wall
            !byte -44,-22,  0, 22, 44               ; stairs down
            !byte  44, 22,  0,-22,-44               ; stairs up
            !byte -50, 50,-50, 50,  0               ; pincer
shDelay     !byte  15, 15, 15, 15, 15
            !byte   9,  1,  9,  1,  1
            !byte   1,  1,  1,  1,  1
            !byte  10, 10, 10, 10, 10
            !byte  10, 10, 10, 10, 10
            !byte   1, 16,  1, 16,  1

; --- movement patterns and their colors ---
PAT_STRAIGHT = 0
PAT_SINE     = 1
PAT_ZIGZAG   = 2
PAT_HOMING   = 3                ; drifts toward the player's height
PAT_CHARGER  = 4                ; stops, blinks while lining up, then rushes
PAT_SPLIT    = 5                ; drifts toward you, breaks in two (this and the rest: stages 4+)
PAT_GUARD    = 6                ; straight, its shield takes one hit
PAT_HALF     = 7                ; half of a splitter. Of these four only the minelayer fires
PAT_BARGE    = 8                ; minelayer: rear half, the one that flies
PAT_NOSE     = 9                ; its front half
PAT_MINE     = 10
patColor    !byte 2,5,8,10,4    ; red, green, orange, light red, purple
            !byte 3,13,3,15,15,15 ; cyan, light green, cyan, light grey
patShape    !byte SPR_DART,SPR_WEAV,SPR_SPIN,SPR_SEEK,SPR_RAM ; each has 2 frames
            !byte SPR_SPLIT,SPR_GUARD,SPR_HALF,SPR_BARGE,SPR_NOSE,SPR_MINE

; --- the 16 waves (easy -> hard); a stage draws from 8 in a row ---
;                       0       1       2       3       4       5       6       7
wvShape     !byte SH_LINE,SH_VEE ,SH_LINE,SH_DOWN,SH_PINC,SH_LINE,SH_VEE ,SH_UP
            !byte SH_WALL,SH_PINC,SH_DOWN,SH_VEE ,SH_WALL,SH_PINC,SH_LINE,SH_UP
            !byte SH_LINE,SH_PINC,SH_VEE ,SH_WALL ; stages 4+: minelayer, splitters, shield guards (2)
wvCount     !byte 5,3,4,5,4,5,5,5
            !byte 4,4,3,5,4,4,5,5
            !byte 1,2,3,4
wvY         !byte 120,140,100,135,140,160,140,140
            !byte 140,140,120,140,140,140,120,140
            !byte 120,140,140,140
wvPattern   !byte PAT_SINE    ,PAT_STRAIGHT,PAT_STRAIGHT,PAT_STRAIGHT
            !byte PAT_STRAIGHT,PAT_ZIGZAG  ,PAT_STRAIGHT,PAT_SINE
            !byte PAT_STRAIGHT,PAT_HOMING  ,PAT_CHARGER ,PAT_SINE
            !byte PAT_ZIGZAG  ,PAT_CHARGER ,PAT_HOMING  ,PAT_ZIGZAG
            !byte PAT_BARGE   ,PAT_SPLIT   ,PAT_GUARD   ,PAT_GUARD

CHG_PAUSE   = 40                ; frames a charger blinks before rushing
CHG_SPEED   = 6                 ; charger rush speed (pixels/frame)
FIRE_MIN    = 96                ; an enemy closer than this (both ways) holds its fire
FIRE_BACK   = 64                ; the same for one that has passed the player
BACK_SPD    = 2                 ; bullet speed toward the right (they come from behind)
STAGE_FLASH = 100               ; frames the STAGE label blinks at a stage start
STAGE_COL   = 31                ; HUD column of "STAGE nn" (row 0)

; --- boss tuning ---
BOSS_HOME_LO = $1c              ; fighting X = 284 ($11c): the rear sprites fit on screen
CORE_HALF    = 9                ; a shot this close to the core's Y hits the weak point
BOSS_TELL    = 36               ; frames of warning blink before a charge
BOSS_DASH    = 5                ; charge speed (pixels/frame)
BOSS_DASH_X  = 44               ; charge ends here
BOSS_BACK    = 3                ; speed going home (pixels/frame)
BM_HOVER = 0
BM_TELL  = 1
BM_DASH  = 2
BM_BACK  = 3
BA_VOLLEY = 0                   ; three parallel shots
BA_AIMED  = 1                   ; one aimed shot
BA_FAN    = 2                   ; three aimed shots, spread
BA_CHARGE = 3                   ; ram the player
BA_LAUNCH = 4                   ; carrier: send a small ship
BA_PAIR   = 5                   ; two parallel shots, one to each side of the line to you
baShots     !byte 3,1,3,0,1,2   ; bullets each attack needs
baSeq       !byte BA_VOLLEY,BA_AIMED,BA_FAN,BA_AIMED,BA_VOLLEY,BA_AIMED,BA_CHARGE,BA_AIMED
            !byte BA_FAN,BA_CHARGE,BA_AIMED,BA_FAN,BA_CHARGE,BA_VOLLEY,BA_AIMED,BA_CHARGE ; enraged
            !byte BA_FAN,BA_AIMED,BA_PAIR,BA_AIMED,BA_FAN,BA_AIMED,BA_AIMED,BA_PAIR ; vault, jaws shut
            !byte BA_FAN,BA_AIMED,BA_FAN,BA_PAIR,BA_FAN,BA_AIMED,BA_FAN,BA_AIMED ; enraged
            !byte BA_LAUNCH,BA_LAUNCH,BA_AIMED,BA_PAIR,BA_LAUNCH,BA_LAUNCH,BA_AIMED,BA_AIMED ; carrier
            !byte BA_LAUNCH,BA_AIMED,BA_LAUNCH,BA_LAUNCH,BA_PAIR,BA_LAUNCH,BA_LAUNCH,BA_AIMED ; enraged
; a boss is 5 sprites (carrier: 4) that touch but never overlap (overlapping ones would
; shimmer, because the multiplexer keeps changing which is in front):
;     claw:                      vault (jaws shut):          carrier:
;     slot 6  claw | slot 7      slot 6  jaw | slot 7        slot 6 bow | slot 7 hull | slot 9 stern
;     slot 8  core |                         | slot 8 core           slot 8 core
;     slot 10 claw | slot 9      slot 10 jaw | slot 9
bossOffX    !byte 0,24,0,24,0, 0,24,24,24,0, 0,24,24,48,0
bossOffY    !byte 256-21,256-11,0,10,21, 256-11,256-21,0,21,10, 256-21,256-21,0,256-14,0 ; signed
bossShape   !byte SPR_BTOP,SPR_BRUP,SPR_BCORE,SPR_BRLO,SPR_BBOT
bkLast      !byte 4,9,14        ; per boss: its last entry in bossOffX and bossOffY
bkHomeLo    !byte BOSS_HOME_LO,$1c,$08 ; X where it stops and fights (284, 284, 264)
bkHomeHi    !byte 1,1,1
bkColor     !byte BOSS_COLOR,8,15 ; armor: purple, orange, light grey
bkLow       !byte 180,172,196   ; lowest center when it follows you
bkHP        !byte 0,1,2         ; hit points in quarters taken off (0..3)
baPiece     !byte 8,6,10, 6,10,8, 6,8,9 ; volley and pair: slots the shots leave from
fanLo       !byte $00,$40,$c0   ; fan spread added to the aim: 0, -0.75, +0.75 px/frame
fanHi       !byte $00,$ff,$00
bhDamage    !byte 0,1,1,3       ; shot/armor, shot/core, beam/armor, beam/core
bdOrder     !byte 6,10,7,9,8    ; dying: order the pieces blow up in (core last)

; --- state ---
level       !byte 0             ; difficulty column 0..LV_MAX
stageNum    !byte 1             ; stage shown in the HUD (BCD)
stageFlash  !byte 0             ; frames of STAGE label blink left
wavesLeft   !byte 0             ; formations still to come before the boss
waveId      !byte 0             ; current wave (index into wv*)
waveCount   !byte 0             ; members of the current wave still to spawn
waveMember  !byte 0             ; members already spawned
seSlot      !byte 0             ; scratch: free enemy slot
rngSeed     !byte 1             ; random number state, never 0
frameCnt    !byte 0             ; frame counter for half-pixel speeds
enemyStep   !byte 0             ; pixels enemies move this frame
ueStep      !byte 0             ; scratch for ue_left
aimBusy     !byte 0             ; an enemy has aimed in this frame (turrets then wait)
ef_who      !byte 0             ; scratch: enemy that is aiming
bossHalf    !byte 0             ; at or below this HP the boss is enraged
bossMove    !byte BM_HOVER      ; movement state while fighting
bossMoveT   !byte 0             ; warning countdown
bossAtk     !byte 0             ; position in the attack sequence
baType      !byte 0             ; scratch: attack being fired
baN         !byte 0             ; scratch: shots left in this attack
baFrom      !byte 0             ; scratch: slot of the aimed shot, 0 = none yet
baVX        !byte 0             ; its speed
baVXf       !byte 0
baVY        !byte 0
baVYf       !byte 0
bhDmg       !byte 0             ; scratch: damage of this hit
bdNext      !byte 0             ; dying: next piece to blow up
bdTick      !byte 0             ; dying: frames until it does
vsXf        !fill 15,0          ; X fraction (enemy bullets)
vsVX        !fill 15,0          ; X speed, whole part (signed)
vsVXf       !fill 15,0          ; and fraction
vsYf        !fill 15,0          ; Y fraction (enemy bullets)
vsVYf       !fill 15,0          ; Y velocity fraction (vsVY is the whole part)
aDxLo       !byte 0             ; aim scratch: distance
aDxHi       !byte 0
aDy         !byte 0
aSign       !byte 0             ; 1 = player is above
aNumLo      !byte 0
aNumHi      !byte 0
aFrac       !byte 0
aTmp        !byte 0
aNear       !byte 0             ; closest distance for a shot
aRight      !byte 0             ; 1 = player is to the right
aSwap       !byte 0             ; 1 = the Y distance is the longer one
aSlant      !byte 0             ; 1 = slanted shot, 3/4 speed
aMajLo      !byte 0             ; speed the long way
aMajHi      !byte 0
aMinHi      !byte 0             ; speed the short way (fraction in aFrac)

label_stage !byte 26,48,39,42,40,0      ; "STAGE "
label_boss  !byte 51,45,26,26           ; "BOSS"

; ---------------------------------------------------------------------
; stage_reset: first stage of a new run. stage_begin: set up `level`.
; ---------------------------------------------------------------------
stage_reset
        jsr run_reset           ; no powers, no combo, first extra ship to come
        lda #0                  ; back to the easiest difficulty column
        sta level               ; level = 0
        sta bossKind            ; the claw comes first (A = 0)
        sta frameCnt            ; restart the half-pixel frame counter
        lda #1                  ; BCD 01
        sta stageNum            ; the HUD counts stages from 1
        lda titleFrame          ; seed from how long the title was up
        eor $dc04               ; ...and the free-running CIA timer
        ora #1                  ; 0 would lock the generator
        sta rngSeed             ; seed is now guaranteed non-zero
stage_begin
        jsr ne_stage            ; which new enemies?
        lda #6                  ; six shapes
        sta bossLoad            ; to load for its boss
        jsr terr_stage          ; terrain script and rock colors
        lda #255                ; the first formation takes a while:
        sta comboTimer          ; a combo survives the stage change
        ldy level               ; Y = difficulty column
        lda lvWaves,y           ; formations in this stage
        sta wavesLeft           ; count them down in spawn_enemies
        lda lvGap,y             ; quiet time before the first one
        sta spawnTimer          ; prime the spawn countdown
        lda lvFire,y            ; this stage's enemy fire interval
        sta enemyFireTimer      ; prime the fire countdown
        lda #6                  ; slot 6 = first enemy slot
        sta enemyFireIndex      ; start the shooter scan there
        lda #0                  ; no formation in progress
        sta waveCount           ; nothing left to spawn from an old wave
        lda #STAGE_FLASH        ; announce the stage by blinking its label
        sta stageFlash          ; stage_hud counts this down
        ldx #5                  ; six characters: "STAGE "
sb_txt  lda label_stage,x       ; next label character
        sta BUF_A+STAGE_COL,x   ; HUD row 0, buffer A
        sta BUF_B+STAGE_COL,x   ; same cell, buffer B
        dex                     ; previous character
        bpl sb_txt              ; until all six are written
        lda stageNum            ; BCD stage number
        jsr dh_split            ; -> dhHi/dhLo digit codes
        lda dhHi                ; tens digit
        cmp #DIGIT_BASE         ; blank a leading zero
        bne sb_tens             ; non-zero tens: show it
        lda #0                  ; blank tile
sb_tens sta BUF_A+STAGE_COL+6   ; tens cell, buffer A
        sta BUF_B+STAGE_COL+6   ; tens cell, buffer B
        lda dhLo                ; ones digit
        sta BUF_A+STAGE_COL+7   ; ones cell, buffer A
        sta BUF_B+STAGE_COL+7   ; ones cell, buffer B
        rts                     ; stage is ready to run

; stage_hud: blink the STAGE label for STAGE_FLASH frames, end on white.
stage_hud
        lda stageFlash          ; still announcing?
        beq sh_ret              ; no: leave the color RAM alone
        dec stageFlash          ; one frame fewer
        lda stageFlash          ; use the countdown as the blink clock
        and #8                  ; toggles every 8 frames
        beq sh_white            ; low phase (and the final 0): white
        lda #7                  ; high phase: yellow
        bne sh_set              ; always taken
sh_white
        lda #HUD_COLOR          ; normal HUD white
sh_set  ldx #7                  ; eight cells: "STAGE nn"
sh_lp   sta COLORRAM+STAGE_COL,x ; recolor one cell
        dex                     ; previous cell
        bpl sh_lp               ; until all eight are done
sh_ret  rts                     ; done for this frame

; rng: 8-bit Galois LFSR (period 255). Returns A = rngSeed. Keeps X, Y.
rng     lda rngSeed             ; current state
        asl                     ; shift; the top bit falls into carry
        bcc rn_ok               ; top bit clear: plain shift
        eor #$1d                ; top bit set: apply the feedback taps
rn_ok   sta rngSeed             ; new state, never 0 if it was not 0
        rts                     ; A = random byte

; ---------------------------------------------------------------------
; spawn_enemies: send formations. A new one starts only when there are
; free slots for all of it, so clearing the screen brings it on sooner.
; ---------------------------------------------------------------------
spawn_enemies
        jsr rng                 ; step every frame: player timing changes the order
        lda bossState           ; boss on screen?
        bne se_off              ; yes: it owns slots 6..10
        dec spawnTimer          ; count down to the next event
        bne se_off              ; not yet
        lda waveCount           ; members left in the current formation?
        bne se_member           ; yes: send the next one
        lda wavesLeft           ; formations left in this stage?
        bne se_pick             ; yes: choose the next one
        lda #1                  ; none: boss_update takes over once the screen is clear
        sta spawnTimer          ; keep the timer from wrapping
se_off  rts                     ; nothing to do this frame
        ; --- pick a wave from this stage's 8, never the same twice in a row ---
se_pick jsr ne_pick             ; one of the new kinds?
        bcs se_new              ; yes: A = formation
        ldy level               ; difficulty column
        lda rngSeed             ; random byte
        and #7                  ; 0..7
        tax                     ; keep the raw pick
        clc                     ; clear carry for add
        adc lvWaveLo,y          ; offset into this stage's window
        cmp waveId              ; same as last time?
        bne se_new              ; no: use it
        txa                     ; raw pick again
        eor #1                  ; its neighbor, still inside the window
        clc                     ; clear carry for add
        adc lvWaveLo,y          ; offset into the window
se_new  sta waveId              ; this is the current wave
        tax                     ; index the wave tables
        lda wvCount,x           ; how many members
        sta waveCount           ; all still to spawn
        tay                     ; members
        lda waveTag             ; give this formation
        clc                     ; clear carry for add
        adc #1                  ; the next number
        and #7                  ; 0..7
        sta waveTag             ; its members will carry it
        tax                     ; index
        tya                     ; members
        sta waveAlive,x         ; all still to be shot down
        lda #0                  ; first member
        sta waveMember          ; none spawned yet
se_member
        ; --- count free enemy slots (Y), remember one (seSlot) ---
        ldy #0                  ; free slots found
        ldx #10                 ; last enemy slot
se_cnt  lda vsActive,x          ; slot in use?
        bne se_used             ; yes: skip it
        iny                     ; one more free slot
        stx seSlot              ; ends as the lowest free slot
        jmp se_dex              ; next slot
se_used lda vsPattern,x         ; a crystal
        cmp #PAT_SPLIT          ; needs a slot
        bne se_dex              ; for its
        dey                     ; other half
se_dex  dex                     ; next slot
        cpx #6                  ; still an enemy slot?
        bcs se_cnt              ; yes: keep counting
        cpy #0                  ; any free?
        beq se_wait             ; no
        bmi se_wait             ; all are spoken for
        lda waveMember          ; formation already under way?
        bne se_spawn            ; yes: one free slot is enough
        jsr ne_room             ; first member: is there room for everyone?
        bcc se_wait             ; no
se_spawn
        ldx seSlot              ; X = slot for the new enemy
        ldy waveId              ; Y = current wave
        lda wvPattern,y         ; its movement pattern
        sta vsPattern,x         ; give it to the enemy
        tay                     ; pattern also picks the color
        lda patColor,y          ; color of that pattern
        sta vsColor,x           ; so you can read a threat at a glance
        ldy waveId              ; back to the wave
        lda wvShape,y           ; first table row of its shape
        clc                     ; clear carry for add
        adc waveMember          ; plus the member number
        tay                     ; index into shDY / shDelay
        lda shDelay,y           ; pause before the next member
        sta spawnTimer          ; count it down
        lda shDY,y              ; this member's Y offset (signed)
        ldy waveId              ; back to the wave
        clc                     ; clear carry for signed add
        adc wvY,y               ; plus the formation's center height
        sta vsY,x               ; enemy Y
        sta vsBaseY,x           ; center line for the sine pattern
        lda #$54                ; X = 340 ($154), low byte
        sta vsXlo,x             ; just past the right edge
        lda #1                  ; X high byte; also "on" and +1
        sta vsXhi,x             ; 340 needs the ninth bit
        sta vsVY,x              ; zigzag starts downward
        sta vsActive,x          ; slot is live
        lda #0                  ; clear the per-enemy state
        sta vsPhase,x           ; sine phase / charger stage
        sta vsState,x           ; 0 = alive
        lda waveTag             ; formation number
        sta vsWave-6,x          ; so a kill counts for the right one
        jsr ne_spawn            ; the new kinds need a bit more
        jsr terr_fit            ; not inside the rock
        inc waveMember          ; one more spawned
        dec waveCount           ; one fewer to go
        bne se_ret              ; formation continues after shDelay frames
        dec wavesLeft           ; that was the last member: wave sent
        jsr terr_waves          ; time to level the terrain out?
        ldy level               ; Y = difficulty column
        lda lvGap,y             ; quiet time between formations
        sta spawnTimer          ; replaces the member delay
        rts                     ; done
se_wait lda #1                  ; look again next frame
        sta spawnTimer          ; (dec brings it to 0)
se_ret  rts                     ; done

; ---------------------------------------------------------------------
; update_enemies: slots 6..10. Exploding -> count down & despawn.
; Alive -> move left at the stage's speed, then steer by pattern.
; ---------------------------------------------------------------------
update_enemies
        lda bossState           ; boss on screen?
        beq ue_go               ; no: move the enemies
        rts                     ; yes: slots 6..10 are boss pieces
ue_go
        ; step = (lvSpeed + odd/even frame) / 2 -> speeds in half pixels
        inc frameCnt            ; next frame
        lda frameCnt            ; its lowest bit...
        and #1                  ; ...is 0, 1, 0, 1...
        ldy level               ; Y = difficulty column
        clc                     ; clear carry for add
        adc lvSpeed,y           ; half pixels, rounded up every other frame
        lsr                     ; whole pixels for this frame
        sta enemyStep           ; shared by every enemy
        ldx #6                  ; first enemy slot
ue_loop
        lda vsActive,x          ; slot in use?
        bne ue_used             ; yes
        jmp ue_next             ; no: skip it
ue_used
        lda vsState,x           ; 0 = alive
        beq ue_alive            ; alive: move it
        dec vsExplodeTimer,x    ; exploding: count down
        bne ue_burn             ; still burning
        jsr ue_despawn          ; burnt out: free the slot
        jmp ue_next             ; next enemy
ue_burn lda vsExplodeTimer,x    ; frames left
        jsr blast_shape         ; picks the explosion frame
        sta vsPtr,x             ; show it
        jmp ue_next             ; next enemy
ue_alive
        ldy vsPattern,x         ; how does it fly?
        cpy #PAT_SPLIT          ; one of the new ones?
        bcc ue_old              ; no
        jmp new_enemy           ; (goes on at ue_next or ue_skip)
ue_old  lda frameCnt            ; two frames, 8 screen frames each
        lsr                     ; /2
        lsr                     ; /4
        lsr                     ; /8: next frame every 8 frames
        and #1                  ; frame 0 or 1
        clc                     ; clear carry for add
        adc patShape,y          ; first shape of this type
        sta vsPtr,x             ; show it
        tya                     ; how does it move?
        cmp #PAT_CHARGER        ; chargers control their own X
        beq ue_charger          ; handled separately
        lda enemyStep           ; everyone else drifts left
        jsr ue_left             ; move; carry set = left the screen
        bcs ue_next             ; gone: nothing to steer
        lda vsPattern,x         ; steer by pattern
        beq ue_next             ; 0 = straight -> no vertical
        cmp #PAT_SINE           ; wave motion?
        beq ue_sine             ; yes
        cmp #PAT_HOMING         ; seeking the player?
        beq ue_homing           ; yes
        ; --- zigzag (Y += vsVY, bounce between 70 and 210) ---
        lda vsY,x               ; current height
        clc                     ; clear carry for signed add
        adc vsVY,x              ; +1 or -1
        sta vsY,x               ; new height
        cmp #70                 ; above the playfield top?
        bcs ue_zz_top           ; no
        lda #70                 ; clamp to the top
        sta vsY,x               ; store it
        jsr ue_negVY            ; and head down
        jmp ue_next             ; next enemy
ue_zz_top
        cmp #211                ; below the lowest line?
        bcc ue_next             ; no: done
        lda #210                ; clamp to the bottom
        sta vsY,x               ; store it
        jsr ue_negVY            ; and head up
        jmp ue_next             ; next enemy
ue_sine
        ; phase = (phase+1)&63; Y = vsBaseY + sineTable[phase]
        lda vsPhase,x           ; current phase
        clc                     ; clear carry for add
        adc #1                  ; advance one step
        and #63                 ; 64-entry cycle
        sta vsPhase,x           ; store it
        tay                     ; index the sine table
        lda sineTable,y         ; signed offset -16..+16
        clc                     ; clear carry for signed add
        adc vsBaseY,x           ; around the formation's line
        sta vsY,x               ; new height
        jmp ue_next             ; next enemy
ue_homing
        jsr ue_seek             ; one pixel toward the player's height
ue_next
        jsr terr_steer          ; fly around the rock
ue_skip
        inx                     ; next slot
        cpx #11                 ; past the last enemy slot?
        bcs ue_end              ; yes
        jmp ue_loop             ; no: continue
ue_end  rts                     ; all enemies updated

; charger: vsPhase 0 = flying in, 1..CHG_PAUSE = lining up, $ff = rushing
ue_charger
        lda vsPhase,x           ; which part of the attack?
        beq uc_in               ; 0: still flying in
        bmi uc_rush             ; $ff: rushing
        dec vsPhase,x           ; lining up: count down
        beq uc_go               ; time is up: rush
        jsr ue_seek             ; follow the player's height
        lda vsPhase,x           ; blink clock
        and #4                  ; toggles every 4 frames
        beq uc_dim              ; low phase: normal color
        lda #1                  ; high phase: white warning
        bne uc_col              ; always taken
uc_dim  lda patColor+PAT_CHARGER ; its normal color
uc_col  sta vsColor,x           ; set the blink color
        jmp ue_next             ; next enemy
uc_go   lda #$ff                ; rushing from now on
        sta vsPhase,x           ; store the new stage
        lda patColor+PAT_CHARGER ; stop blinking
        sta vsColor,x           ; normal color
        jmp ue_next             ; next enemy
uc_in   lda enemyStep           ; normal enemy speed
        jsr ue_left             ; fly in
        lda vsXhi,x             ; X below 256?
        beq uc_stop             ; yes: far enough
        lda vsXlo,x             ; X low byte
        cmp #$18                ; reached X = 280?
        bcs ue_next             ; not yet
uc_stop lda #CHG_PAUSE          ; stop here and line up
        sta vsPhase,x           ; starts the countdown
        bne ue_next             ; always taken
uc_rush lda #CHG_SPEED          ; much faster than the others
        jsr ue_left             ; rush; despawns at the left edge
        jmp ue_next             ; next enemy

; ue_left: move enemy X left by A pixels. C set = left the screen (despawned).
ue_left sta ueStep              ; pixels to move
        lda vsXlo,x             ; X low byte
        sec                     ; set carry for subtract
        sbc ueStep              ; move left
        sta vsXlo,x             ; store it
        bcs ul_edge             ; no borrow: high byte unchanged
        dec vsXhi,x             ; borrow from the high byte
        bmi ul_gone             ; went below 0: off screen
ul_edge lda vsXhi,x             ; X 256 or more?
        bne ul_ok               ; then it is on screen
        lda vsXlo,x             ; X low byte
        cmp #8                  ; fully behind the left border?
        bcs ul_ok               ; no
ul_gone jsr ue_despawn          ; free the slot
        sec                     ; tell the caller it is gone
        rts                     ; done
ul_ok   clc                     ; still flying
        rts                     ; done

; blast_shape: A = frames left (1..12) -> A = explosion shape. Keeps X, Y.
blast_shape
        sec                     ; set carry for subtract
        sbc #1                  ; 0..11
        lsr                     ; /2
        lsr                     ; /4: 2, 1, 0 as time runs out
        eor #$ff                ; negate...
        sec                     ; ...by adding 1 with the carry
        adc #SPR_EXP+2          ; so the shapes play first to last
        rts                     ; A = shape

; ue_seek: move sprite X one pixel toward the player's height.
ue_seek lda vsY,x               ; its height
        cmp player_y            ; against the player's
        beq us_ret              ; already level
        bcc us_down             ; it is above the player
        dec vsY,x               ; below: move up
        rts                     ; done
us_down inc vsY,x               ; above: move down
us_ret  rts                     ; done

; despawn sprite in X: inactive + park Y off-screen
ue_despawn
        lda #0                  ; inactive
        sta vsActive,x          ; free the slot
        lda #255                ; off-screen Y
        sta vsY,x               ; sorts last
        rts                     ; done

; negate vsVY[x] (zigzag bounce)
ue_negVY
        lda #0                  ; 0 minus the velocity
        sec                     ; set carry for subtract
        sbc vsVY,x              ; flips its sign
        sta vsVY,x              ; store it
        rts                     ; done

; ---------------------------------------------------------------------
; enemy_fire: every lvFire frames the next enemy fires at the player, also
; one that has already passed. Too close (FIRE_MIN, FIRE_BACK): no shot.
; ---------------------------------------------------------------------
enemy_fire
        lda #0                  ; nobody has aimed
        sta aimBusy             ; in this frame yet
        lda bossState           ; boss on screen?
        bne ef_ret              ; it has its own attacks
        dec enemyFireTimer      ; time for a shot?
        bne ef_ret              ; not yet
        ldy level               ; difficulty column
        lda lvFire,y            ; frames until the next one
        sta enemyFireTimer      ; restart
        jsr eb_alloc            ; X = free bullet slot
        bcs ef_ret              ; none
        ldy enemyFireIndex      ; next enemy in turn
        lda #5                  ; look at
        sta ef_scan             ; all five
ef_find cpy #11                 ; past the last?
        bcc ef_yok              ; no
        ldy #6                  ; back to the first
ef_yok  lda vsActive,y          ; there?
        beq ef_skip             ; no
        lda vsState,y           ; exploding?
        bne ef_skip             ; yes
        lda vsPattern,y         ; halves and mines
        cmp #PAT_BARGE          ; do not fire,
        beq ef_gun              ; a minelayer
        cmp #PAT_HALF           ; does,
        bcs ef_skip             ; from its rear half
ef_gun
        lda vsXhi,y             ; right half of the screen?
        bne ef_aim              ; yes
        lda vsXlo,y             ; behind the
        cmp #24                 ; left border?
        bcc ef_skip             ; yes: that would be unfair
ef_aim  sty ef_who              ; aiming needs Y
        jsr eb_spawn            ; bullet at the enemy
        jsr aim_dist            ; how far is the player?
        bcc ef_fire             ; far enough
        jsr ue_despawn          ; too close: take it back
        ldy ef_who              ; and try the next enemy
ef_skip iny                     ; next enemy
        dec ef_scan             ; all five?
        bne ef_find             ; no
ef_ret  rts                     ; done
ef_fire ldy ef_who              ; this one fired
        iny                     ; the next one
        sty enemyFireIndex      ; is first in line
        jmp aim_go              ; at the player (returns for us)

; eb_alloc: X = first free enemy-bullet slot (11..14), C set = none free.
eb_alloc
        ldx #11                 ; first bullet slot
ea_lp   lda vsActive,x          ; in use?
        beq ea_ok               ; no: take it
        inx                     ; next
        cpx #15                 ; past the last?
        bcc ea_lp               ; no
        rts                     ; C set from cpx
ea_ok   clc                     ; found
        rts                     ; done

; eb_spawn: start bullet X at sprite Y's position. aim_shot gives it its speed.
eb_spawn
        lda vsXlo,y             ; X low
        sta vsXlo,x             ; same place
        lda vsXhi,y             ; X high
        sta vsXhi,x             ; same place
        lda vsY,y               ; Y
        sta vsY,x               ; same place
        lda #EBULLET_COLOR      ; cyan
        sta vsColor,x           ; color
        lda #SPR_EBUL           ; shape
        sta vsPtr,x             ; pointer
        lda #1                  ; live
        sta vsActive,x          ; on screen
        lda #0                  ; start on whole pixels
        sta vsXf,x              ; X
        sta vsYf,x              ; Y
        sta vsState,x           ; and not burning
        rts                     ; done

; ---------------------------------------------------------------------
; aim_shot: send bullet X straight at the place where the player is now, in
; any direction. The longer distance (X or Y) gets the full speed of the stage,
; the shorter one its share; a slanted shot is slowed to 3/4, or it would be
; faster than a straight one. Speeds are whole.fraction (8.8). Keeps X.
; aim_dist: only the distances; C set = too close, both ways.
; ---------------------------------------------------------------------
aim_shot
        jsr aim_dist            ; distances
        jmp aim_go              ; and speeds
aim_dist
        ldy #0                  ; 0 = the player is to the left
        lda vsXlo,x             ; bullet
        sec                     ; set carry for subtract
        sbc player_x            ; minus player
        sta aDxLo               ; low byte
        lda vsXhi,x             ; high byte
        sbc player_x_hi         ; with borrow
        sta aDxHi               ; store
        bpl ad_x                ; left it is
        iny                     ; to the right
        lda #0                  ; make it positive
        sec                     ; set carry for subtract
        sbc aDxLo               ; low byte
        sta aDxLo               ; store
        lda #0                  ; high byte
        sbc aDxHi               ; with borrow
        sta aDxHi               ; store
ad_x    sty aRight              ; keep
        ldy #0                  ; 0 = the player is below
        lda player_y            ; player
        sec                     ; set carry for subtract
        sbc vsY,x               ; minus bullet
        bcs ad_y                ; below it is
        eor #$ff                ; make it positive
        adc #1                  ; (carry is clear here)
        iny                     ; above
ad_y    sta aDy                 ; vertical distance
        sty aSign               ; keep
        ldy #FIRE_MIN           ; ahead of the player: this far at least
        lda aRight              ; already past?
        beq ad_min              ; no
        ldy #FIRE_BACK          ; there is less room behind
ad_min  sty aNear               ; keep
        lda aDxHi               ; far away?
        bne ad_far              ; yes
        lda aDxLo               ; X distance
        cmp aNear               ; near?
        bcs ad_far              ; no
        lda aDy                 ; Y distance
        cmp aNear               ; near as well?
        bcs ad_far              ; no
        sec                     ; too close
        rts                     ; done
ad_far  clc                     ; far enough
        rts                     ; done

aim_go  inc aimBusy             ; one aimed shot per frame is enough
        ; --- longer distance into aDx, shorter one into aDy ---
        ldy #0                  ; 0 = X is longer
        lda aDxHi               ; 256 or more?
        bne ag_maj              ; yes: surely
        lda aDxLo               ; compare
        cmp aDy                 ; both
        bcs ag_min              ; X is longer
        ldy aDy                 ; swap them
        sta aDy                 ; X is the short one
        sty aDxLo               ; Y the long one
        ldy #1                  ; 1 = Y is longer
ag_min  lda aDxLo               ; never divide
        cmp #32                 ; by less than 32
        bcs ag_maj              ; fine
        lda #32                 ; use 32
        sta aDxLo               ; instead
ag_maj  sty aSwap               ; keep
        ; --- slanted? (shorter one at least half of the longer) ---
        ldy #0                  ; assume not
        lda aDy                 ; short one
        asl                     ; doubled
        sta aTmp                ; low byte
        lda #0                  ; high byte
        rol                     ; from carry
        cmp aDxHi               ; compare high bytes
        bcc ag_flat             ; less than the long one
        bne ag_dia              ; more
        lda aTmp                ; low bytes
        cmp aDxLo               ; decide
        bcc ag_flat             ; less
ag_dia  iny                     ; slanted
ag_flat sty aSlant              ; keep
        ; --- short distance * speed ---
        ldy level               ; difficulty column
        lda aimSpd              ; a small ship?
        bne ag_spd              ; it has its own speed
        lda aRight              ; from behind?
        beq ag_fast             ; no
        lda #BACK_SPD           ; those are slow: there is little room
        bne ag_spd              ; always
ag_fast lda lvBulSpd,y          ; bullet speed
ag_spd
        sta aMajHi              ; the long way at full speed
        tay                     ; count
        lda #0                  ; clear
        sta aMajLo              ; no fraction
        sta aNumLo              ; product low
        sta aNumHi              ; product high
as_mul  lda aNumLo              ; add it
        clc                     ; clear carry for add
        adc aDy                 ; once more
        sta aNumLo              ; low byte
        bcc as_mnc              ; no carry
        inc aNumHi              ; carry
as_mnc  dey                     ; speed times
        bne as_mul              ; go on
        ; --- divided by the long distance: whole part (at most the speed) ---
as_int  jsr as_sub              ; Y = 0 from the loop above
        bcc as_frac             ; does not fit any more
        iny                     ; one more
        bne as_int              ; always
        ; --- fraction: 8 rounds of shift-and-subtract ---
as_frac lda #1                  ; marker bit: falls out after 8 shifts
        sta aFrac               ; result
as_bit  asl aNumLo              ; remainder
        rol aNumHi              ; times 2
        jsr as_sub              ; does it fit?
        rol aFrac               ; next bit of the result
        bcc as_bit              ; until the marker falls out
        sty aMinHi              ; whole part of the short way
        ldy aSlant              ; slanted?
        beq as_put              ; no
        ; --- three quarters of both ---
        lda aMajHi              ; long way, whole speed
        lsr                     ; quarter of it:
        ror aMajLo              ; (aMajLo was 0)
        lsr                     ; shift
        ror aMajLo              ; twice
        sta aTmp                ; whole part of the quarter
        lda #0                  ; full fraction
        sec                     ; set carry for subtract
        sbc aMajLo              ; minus the quarter
        sta aMajLo              ; fraction
        lda aMajHi              ; whole part
        sbc aTmp                ; minus the quarter
        sta aMajHi              ; store
        lda aFrac               ; short way
        sta aNumLo              ; copy
        lda aMinHi              ; whole part
        lsr                     ; quarter of it
        ror aNumLo              ; shift
        lsr                     ; twice
        ror aNumLo              ; into the fraction
        sta aTmp                ; whole part of the quarter
        lda aFrac               ; fraction
        sec                     ; set carry for subtract
        sbc aNumLo              ; minus the quarter
        sta aFrac               ; store
        lda aMinHi              ; whole part
        sbc aTmp                ; minus the quarter
        sta aMinHi              ; store
        ; --- hand them out ---
as_put  lda aSwap               ; Y the long way?
        bne as_ylong            ; yes
        lda aMajLo              ; X gets
        sta vsVXf,x             ; the
        lda aMajHi              ; full
        sta vsVX,x              ; speed
        lda aFrac               ; Y
        sta vsVYf,x             ; its
        lda aMinHi              ; share
        sta vsVY,x              ; of it
        jmp as_sign             ; signs
as_ylong
        lda aMajLo              ; Y gets
        sta vsVYf,x             ; the
        lda aMajHi              ; full
        sta vsVY,x              ; speed
        lda aFrac               ; X
        sta vsVXf,x             ; its
        lda aMinHi              ; share
        sta vsVX,x              ; of it
as_sign lda aSign               ; player above?
        beq as_x                ; no
        lda #0                  ; upward
        sec                     ; set carry for subtract
        sbc vsVYf,x             ; negative
        sta vsVYf,x             ; fraction
        lda #0                  ; and
        sbc vsVY,x              ; whole
        sta vsVY,x              ; part
as_x    lda aRight              ; player to the right?
        bne as_ret              ; yes
        lda #0                  ; to the left
        sec                     ; set carry for subtract
        sbc vsVXf,x             ; negative
        sta vsVXf,x             ; fraction
        lda #0                  ; and
        sbc vsVX,x              ; whole
        sta vsVX,x              ; part
as_ret  rts                     ; done

; as_sub: if aNum >= aDx, subtract it. C set = it fitted.
as_sub  lda aNumLo              ; low bytes
        sec                     ; set carry for subtract
        sbc aDxLo               ; subtract
        sta aTmp                ; keep
        lda aNumHi              ; high bytes
        sbc aDxHi               ; with borrow
        bcc ab_no               ; does not fit
        sta aNumHi              ; new remainder
        lda aTmp                ; low byte
        sta aNumLo              ; store
ab_no   rts                     ; done

; ---------------------------------------------------------------------
; update_enemy_bullets: slots 11..14 fly on at their own speed (vsVX, vsVY);
; they end at any edge of the playfield.
; ---------------------------------------------------------------------
update_enemy_bullets
        ldx #11                 ; first bullet
ueb_loop
        lda vsActive,x          ; live?
        beq ueb_next            ; no
        lda vsXf,x              ; X fraction
        clc                     ; clear carry for add
        adc vsVXf,x             ; plus speed
        sta vsXf,x              ; store
        lda vsXlo,x             ; X low
        adc vsVX,x              ; plus whole part
        sta vsXlo,x             ; store
        ldy #0                  ; sign of the speed (carry must survive)
        lda vsVX,x              ; to the right?
        bpl ueb_x               ; yes
        dey                     ; to the left: $ff
ueb_x   tya                     ; sign
        adc vsXhi,x             ; X high
        sta vsXhi,x             ; store
        bmi ueb_kill            ; past the left edge
        beq ueb_l               ; left part
        lda vsXlo,x             ; right part:
        cmp #$58                ; X 344 = behind the right border
        bcs ueb_kill            ; gone
        bcc ueb_vert            ; always
ueb_l   lda vsXlo,x             ; left edge
        cmp #8                  ; reached?
        bcc ueb_kill            ; gone
ueb_vert
        lda vsYf,x              ; Y fraction
        clc                     ; clear carry for add
        adc vsVYf,x             ; plus speed
        sta vsYf,x              ; store
        lda vsY,x               ; Y
        adc vsVY,x              ; plus whole part
        sta vsY,x               ; store
        cmp #68                 ; into the HUD?
        bcc ueb_kill            ; gone
        cmp #238                ; into the ground?
        bcc ueb_next            ; no
ueb_kill
        jsr ue_despawn          ; free the slot
ueb_next
        inx                     ; next bullet
        cpx #15                 ; past the last?
        bcc ueb_loop            ; no
        rts                     ; done

; =====================================================================
;  BOSS: up to five pieces in slots 6..10. Only the CORE
;  takes full damage; the armor stops shots. Below half HP it is enraged:
;  it attacks harder. This is the claw and what all bosses share; the vault and
;  the carrier have their own movement further down (BOSSES 2 AND 3).
; =====================================================================

; boss_update: state machine, called each frame from main_loop.
boss_update
        lda bossState           ; which state?
        bne bu_active           ; boss is here
        ; inactive: comes in when every wave is sent and the screen is clear
        lda bossLoad            ; shapes to load?
        beq bu_wait             ; no
        jmp boss_load           ; one per frame (returns for us)
bu_wait
        lda wavesLeft           ; formations to come...
        ora waveCount           ; ...or members still to spawn?
        bne bu_ret              ; yes: not yet
        ldx #10                 ; check all enemy slots
bu_clr  lda vsActive,x          ; still someone there?
        bne bu_ret              ; yes: wait
        dex                     ; next slot
        cpx #6                  ; all five checked?
        bcs bu_clr              ; no
        lda trClear             ; rock still on screen?
        cmp #TERR_OPEN          ; all columns flat?
        bcc bu_ret              ; the boss needs open sky
        jmp warn_start          ; announce it (returns for us)
bu_ret  rts                     ; done
bu_active
        cmp #BS_FIGHT           ; fighting?
        beq bu_fight            ; yes
        cmp #BS_ENTER           ; still flying in?
        beq bu_enter            ; yes
        cmp #BS_CLEAR           ; STAGE CLEAR?
        bne bu_boom             ; no
        jmp stage_clear         ; yes (returns for us)
bu_boom cmp #BS_WARN            ; WARNING?
        bne bu_bang             ; no
        jmp boss_warn           ; yes (returns for us)
bu_bang jmp bu_dying            ; BS_DYING
bu_enter
        ldy bossKind            ; which boss?
        lda bossXlo             ; slide left
        sec                     ; set carry for subtract
        sbc #BOSS_ENTER_SPEED   ; two pixels
        sta bossXlo             ; low byte
        bcs bu_nb               ; no borrow
        dec bossXhi             ; high byte
bu_nb   cmp bkHomeLo,y          ; at its fighting position?
        bne bu_place            ; not yet
        lda bossXhi             ; high byte
        cmp bkHomeHi,y          ; as well?
        bne bu_place            ; not yet
        lda #BS_FIGHT           ; yes: start the fight
        sta bossState           ; shots count from now on
bu_place
        jmp boss_place_pieces   ; draw it (returns for us)
bu_fight
        lda bossFlash           ; still flashing from a hit?
        beq bf_move             ; no
        dec bossFlash           ; one frame fewer
bf_move ldx bossKind            ; which boss?
        beq bf_claw             ; the claw
        dex                     ; the vault?
        bne bf_carr             ; no
        jmp vault               ; (returns for us)
bf_carr jmp carrier             ; (returns for us)
bf_claw ldx bossMove            ; what is it doing?
        beq bf_hover            ; BM_HOVER
        dex                     ; BM_TELL?
        beq bf_tell             ; yes
        dex                     ; BM_DASH?
        beq bf_dash             ; yes
        ; --- going home ---
        lda bossXlo             ; X low byte
        clc                     ; clear carry for add
        adc #BOSS_BACK          ; move right
        sta bossXlo             ; store it
        lda bossXhi             ; X high byte
        adc #0                  ; plus the carry
        sta bossXhi             ; store it
        beq bu_place            ; still left of 256
        lda bossXlo             ; X low byte
        cmp #BOSS_HOME_LO       ; back at 300?
        bcc bu_place            ; not yet
        lda #BOSS_HOME_LO       ; exactly home
        sta bossXlo             ; store it
        lda #BM_HOVER           ; fight on
        sta bossMove            ; back to hovering
        ldy level               ; Y = difficulty column
        lda lvBossRate,y        ; normal pause
        sta bossFireTimer       ; before the next attack
        bne bu_place            ; always taken
bf_tell dec bossMoveT           ; warning time left
        bne bu_place            ; keep blinking
        inc bossMove            ; BM_TELL -> BM_DASH
        bne bu_place            ; always taken
bf_dash lda bossXlo             ; X low byte
        sec                     ; set carry for subtract
        sbc #BOSS_DASH          ; charge left
        sta bossXlo             ; store it
        bcs bf_dlim             ; no borrow
        dec bossXhi             ; borrow from the high byte
bf_dlim lda bossXhi             ; still right of 256?
        bne bu_place            ; yes: keep going
        lda bossXlo             ; X low byte
        cmp #BOSS_DASH_X        ; far enough?
        bcs bu_place            ; not yet
        inc bossMove            ; BM_DASH -> BM_BACK
        bne bu_place            ; always taken
bf_hover
        jsr boss_bob            ; float up and down
        jsr boss_attack         ; maybe start an attack
        jmp boss_place_pieces   ; draw it (returns for us)

; boss_raging: C set = enraged (HP at or below half). Keeps X, Y.
boss_raging
        lda bossHalf            ; the threshold
        cmp bossHP              ; C set if half >= HP
        rts                     ; answer is in the carry

; boss_bob: Y = center + sine. Enraged: the center follows the player.
boss_bob
        ldy bossKind            ; which boss?
        cpy #1                  ; the vault
        beq bb_foll             ; always follows
        jsr boss_raging         ; enraged?
        bcc bb_sine             ; no: hold the center
bb_foll
        lda bossPhase           ; phase as a frame counter
        lsr                     ; every other frame
        bcs bb_sine             ; skip this one
        lda bossYCenter         ; center height
        cmp player_y            ; against the player's
        beq bb_sine             ; level already
        bcs bb_up               ; boss is below the player
        cmp bkLow,y             ; pieces must stay above the ground
        bcs bb_sine             ; low enough
        inc bossYCenter         ; follow downward
        bne bb_sine             ; always taken
bb_up   cmp #111                ; ...and below the HUD
        bcc bb_sine             ; high enough
        dec bossYCenter         ; follow upward
bb_sine inc bossPhase           ; next step of the bob
        lda bossPhase           ; reload it
        and #63                 ; 64-entry cycle
        sta bossPhase           ; store it
        tay                     ; index the sine table
        lda sineTable,y         ; signed offset -16..+16
        clc                     ; clear carry for signed add
        adc bossYCenter         ; around the center
        sta bossY               ; new height
        rts                     ; done

; boss_attack: every lvBossRate frames start the next attack in baSeq.
; If too few bullet slots are free, wait and retry.
boss_attack
        lda #0                  ; nobody has aimed yet
        sta baFrom              ; in this attack
        dec bossFireTimer       ; count down
        bne ba_ret              ; not yet
        jsr boss_raging         ; C set = enraged
        lda bossAtk             ; position in the sequence
        and #7                  ; eight attacks, then repeat
        bcc ba_calm             ; (carry still from boss_raging)
        ora #8                  ; enraged: second row
ba_calm sta aTmp                ; keep
        lda bossKind            ; 16 entries
        asl                     ; per boss
        asl                     ; times 4
        asl                     ; times 8
        asl                     ; times 16
        ora aTmp                ; plus the position
        tay                     ; index the sequence
        lda baSeq,y             ; which attack?
        cmp #BA_CHARGE          ; ram the player?
        bne ba_fire             ; no
        jmp ba_charge           ; yes
ba_fire
        cmp #BA_LAUNCH          ; a small ship?
        bne ba_guns             ; no
        jmp ba_launch           ; yes (returns for us)
ba_guns sta baType              ; remember the type
        tay                     ; index the shot counts
        lda baShots,y           ; bullets it needs
        sta baN                 ; count them down later
        ; --- enough free bullet slots? ---
        ldy #0                  ; free slots found
        ldx #14                 ; last enemy-bullet slot
ba_cnt  lda vsActive,x          ; in use?
        bne ba_cn               ; yes
        iny                     ; one more free
ba_cn   dex                     ; next slot
        cpx #11                 ; all four checked?
        bcs ba_cnt              ; no
        cpy baN                 ; enough?
        bcs ba_shoot            ; yes
        lda #2                  ; no: try again in two frames
        sta bossFireTimer       ; short wait
ba_ret  rts                     ; done
ba_shoot
        jsr eb_alloc            ; X = free slot (counted above)
        ldy #8                  ; all shots are aimed from the core
        jsr eb_spawn            ; bullet there
        ldy baFrom              ; first shot of this attack?
        bne ba_copy             ; no
        jsr aim_shot            ; yes: at the player
        stx baFrom              ; the others copy its speed
        lda vsVX,x              ; keep it before the
        sta baVX                ; spread changes it
        lda vsVXf,x             ; X fraction
        sta baVXf               ; keep
        lda vsVY,x              ; Y
        sta baVY                ; keep
        lda vsVYf,x             ; Y fraction
        sta baVYf               ; keep
ba_copy lda baVX                ; same direction
        sta vsVX,x              ; X
        lda baVXf               ; fraction
        sta vsVXf,x             ; X
        lda baVY                ; and
        sta vsVY,x              ; Y
        lda baVYf               ; fraction
        sta vsVYf,x             ; Y
        dec baN                 ; one shot less to go
        ldy baN                 ; number of this one
        lda baType              ; volley?
        beq ba_vol              ; yes
        cmp #BA_PAIR            ; pair?
        beq ba_vol              ; the same with two
        lda aSwap               ; fan: across the line of fire
        bne ba_fanx             ; steep shot: spread sideways
        lda vsVYf,x             ; Y speed
        clc                     ; clear carry for add
        adc fanLo,y             ; plus spread
        sta vsVYf,x             ; fraction
        lda vsVY,x              ; whole part
        adc fanHi,y             ; with carry
        sta vsVY,x              ; store
        jmp ba_more             ; next shot
ba_fanx lda vsVXf,x             ; X speed
        clc                     ; clear carry for add
        adc fanLo,y             ; plus spread
        sta vsVXf,x             ; fraction
        lda vsVX,x              ; whole part
        adc fanHi,y             ; with carry
        sta vsVX,x              ; store
        jmp ba_more             ; next shot
ba_vol  tya                     ; volley: parallel shots,
        clc                     ; each from its own piece
        adc bossKind            ; three entries
        adc bossKind            ; per
        adc bossKind            ; boss
        tay                     ; index
        lda baPiece,y           ; slot of the piece
        tay                     ; for the copies
        lda vsXlo,y             ; X
        sta vsXlo,x             ; low byte
        lda vsXhi,y             ; high byte
        sta vsXhi,x             ; X
        lda vsY,y               ; Y
        sta vsY,x               ; store
ba_more lda baN                 ; more shots?
        beq ba_done             ; no
        jmp ba_shoot            ; next one
ba_done inc bossAtk             ; next attack in the sequence
        ldy level               ; Y = difficulty column
        lda lvBossRate,y        ; pause between attacks
        sta bossFireTimer       ; restart the countdown
        rts                     ; done
ba_charge
        lda #BM_TELL            ; blink first
        sta bossMove            ; stop hovering
        lda #BOSS_TELL          ; fair warning
        sta bossMoveT           ; count it down
        jsr sfx_boss            ; and the alarm sound
        jmp ba_done             ; move the sequence on

; boss_place_pieces: write slots 6..10 from the anchor plus bossOffX
; and bossOffY. White = just hit, yellow blink = about to charge.
boss_place_pieces
        ldy bossKind            ; which boss?
        lda bkColor,y           ; calm armor
        sta aTmp                ; armor color
        jsr boss_raging         ; enraged?
        bcc bp_tell             ; no
        lda #2                  ; red armor
        sta aTmp                ; shows the second phase
bp_tell lda bossMove            ; warning of a charge?
        cmp #BM_TELL            ; yes?
        bne bp_go               ; no
        lda bossMoveT           ; blink clock
        and #4                  ; toggles every 4 frames
        beq bp_go               ; low phase: normal color
        lda #7                  ; high phase: yellow
        sta aTmp                ; warning color
bp_go   ldy bossKind            ; which boss?
        lda bkLast,y            ; its offsets
        tay                     ; Y runs along with X
        ldx #4                  ; piece 4..0
bp_loop lda bossXlo             ; anchor X low byte
        clc                     ; clear carry for add
        adc bossOffX,y          ; where the piece belongs
        sta vsXlo+6,x           ; this piece's X
        lda bossXhi             ; anchor X high byte
        adc #0                  ; plus the carry
        sta vsXhi+6,x           ; this piece's X, ninth bit
        lda bossShape,x         ; its shape
        sta vsPtr+6,x           ; show it
        lda bossY               ; anchor height
        clc                     ; clear carry for signed add
        adc bossOffY,y          ; signed Y offset
        sta vsY+6,x             ; this piece's height
        lda bossFlash           ; just hit?
        beq bp_norm             ; no
        lda #1                  ; white
        bne bp_col              ; always taken
bp_norm lda aTmp                ; armor color
        cpx #2                  ; middle piece?
        bne bp_col              ; no
        lda #CORE_COLOR         ; the weak point stands out
bp_col  sta vsColor+6,x         ; set the color
        lda #1                  ; live
        sta vsActive+6,x        ; keep the slot claimed
        lda #0                  ; not exploding
        sta vsState+6,x         ; can hit and be hit
        dey                     ; its offsets
        dex                     ; next piece
        bpl bp_loop             ; until all five are done
        lda vsY+6               ; upper jaw of the vault
        sec                     ; set carry for subtract
        sbc bossGap             ; (0 for the others)
        sta vsY+6               ; further up
        lda vsY+10              ; lower jaw
        clc                     ; clear carry for add
        adc bossGap             ; as far
        sta vsY+10              ; down
        lda bossKind            ; the carrier
        cmp #2                  ; has only one core shape
        beq bp_four             ; and four pieces
        lda bossPhase           ; the core pulses:
        and #8                  ; every 8 frames of the bob
        beq bp_ret              ; frame 1 is already set
        inc vsPtr+8             ; frame 2 follows it in memory
bp_ret  rts                     ; done
bp_four lda #0                  ; slot 10 is not used
        sta vsActive+10         ; free
        lda #255                ; off the screen
        sta vsY+10              ; sorts last
        rts                     ; done

; boss_hit: player bullet X touched the boss. The bullet is always used
; up, beams too, so one beam can hit only once. Keeps X.
boss_hit
        sty bhSlot              ; piece that was hit
        lda vsY,x               ; bullet height
        sec                     ; set carry for subtract
        sbc bossY               ; distance from the core
        bcs bh_abs              ; not negative
        eor #$ff                ; negate
        adc #1                  ; (carry is clear here)
bh_abs  ldy #0                  ; damage table row: shot on armor
        cmp #CORE_HALF          ; at the height of the core?
        bcs bh_arm              ; no
        lda bhSlot              ; and really the core,
        cmp #8                  ; not a jaw in front of it?
        bne bh_arm              ; armor
        iny                     ; +1: core
bh_arm  lda vsExpand,x          ; a beam?
        beq bh_look             ; no
        iny                     ; +2: beam
        iny                     ; (second step)
bh_look lda bhDamage,y          ; damage for this combination
        sta bhDmg               ; keep it
        lda #0                  ; use up the bullet
        sta vsActive,x          ; free its slot
        sta vsExpand,x          ; no longer a beam
        lda #255                ; off-screen Y
        sta vsY,x               ; sorts last
        lda bossState           ; can it be hurt?
        cmp #BS_FIGHT           ; only while fighting
        bne bh_ret              ; still flying in
        lda bhDmg               ; any damage?
        bne bh_hurt             ; yes
        jmp sfx_clink           ; no: metallic tick (returns for us)
bh_hurt lda #BOSS_FLASH_FRAMES  ; flash white
        sta bossFlash           ; for a few frames
        lda bossHP              ; hit points
        sec                     ; set carry for subtract
        sbc bhDmg               ; minus the damage
        beq bh_dead             ; exactly 0
        bcc bh_dead             ; or below
        sta bossHP              ; still alive
        jsr sfx_core            ; crunch
        jmp boss_bar            ; shorten the HUD bar (returns for us)
bh_dead lda #0                  ; no hit points left
        sta bossHP              ; bar will be empty
        sta bdNext              ; first piece blows up first
        lda #BS_DYING           ; start the explosion
        sta bossState           ; no more attacks
        lda #BOSS_DEATH_FRAMES  ; how long it takes
        sta bossDeathTimer      ; count it down
        lda #11                 ; frames per piece
        sta bdTick              ; first bang
        ldy #4                  ; all five pieces
bh_ex   lda #1                  ; exploding = harmless
        sta vsState+6,y         ; no longer hits or gets hit
        dey                     ; next piece
        bpl bh_ex               ; until done
        lda #0                  ; its bullets vanish with it
        sta vsActive+11         ; slot 11
        sta vsActive+12         ; slot 12
        sta vsActive+13         ; slot 13
        sta vsActive+14         ; slot 14
        lda #255                ; park them
        sta vsY+11              ; slot 11
        sta vsY+12              ; slot 12
        sta vsY+13              ; slot 13
        sta vsY+14              ; slot 14
        jsr sfx_explosion       ; first boom
        jmp boss_bar            ; empty the HUD bar (returns for us)
bh_ret  rts                     ; done

; boss_spawn: initialise an entering boss
boss_spawn
        lda #BS_ENTER           ; flying in
        sta bossState           ; claims slots 6..10
        ldy level               ; Y = difficulty column
        lda lvBossHP,y          ; this stage's hit points
        sta aTmp                ; keep
        lsr                     ; a quarter
        lsr                     ; of them
        sta bossHalf            ; (scratch)
        ldy bossKind            ; which boss?
        ldx bkHP,y              ; quarters to take off
        lda aTmp                ; hit points
bs_hp   dex                     ; one more?
        bmi bs_hpok             ; no
        sec                     ; set carry for subtract
        sbc bossHalf            ; a quarter less
        bne bs_hp               ; always
bs_hpok sta bossHP              ; full health
        lsr                     ; half of it
        sta bossHalf            ; rage threshold
        ldy level               ; difficulty column
        lda lvBossRate,y        ; pause before the first attack
        sta bossFireTimer       ; start the countdown
        lda #$54                ; X = 340 (hi=1, lo=$54)
        sta bossXlo             ; low byte
        lda #1                  ; high byte
        sta bossXhi             ; past the right edge
        lda #130                ; middle of the playfield
        sta bossY               ; height
        sta bossYCenter         ; center of the bob
        lda #0                  ; clear the rest
        sta bossPhase           ; bob starts at the center
        sta bossFlash           ; not flashing
        sta bossGap             ; jaws shut
        sta aimSpd              ; normal aiming
        sta bossMove            ; BM_HOVER
        sta bossAtk             ; first attack in the sequence
        lda #VAULT_SHUT         ; vault: time until
        sta bossMoveT           ; it opens
        lda #1                  ; carrier:
        sta crDir               ; down first
        ldx #3                  ; four letters
bs_txt  lda label_boss,x        ; "BOSS"
        sta BUF_A+60,x          ; HUD row 1, col 20
        sta BUF_B+60,x          ; same cell, buffer B
        dex                     ; previous letter
        bpl bs_txt              ; until done
        jsr boss_bar            ; full HUD bar
        jmp boss_place_pieces   ; draw it (returns for us)

; boss_bar: HUD row 1, cols 25-38: one red block per 2 HP.
boss_bar
        lda bossHP              ; hit points
        clc                     ; clear carry for add
        adc #1                  ; round up: 1 HP still shows
        lsr                     ; blocks to draw
        sta aTmp                ; keep the count
        ldy #0                  ; first cell
bbr_lp  lda #2                  ; red
        sta COLORRAM+65,y       ; color this cell
        lda #52                 ; bar tile
        cpy aTmp                ; still inside the bar?
        bcc bbr_put             ; yes: draw it
        lda #0                  ; no: blank tile
bbr_put sta BUF_A+65,y          ; buffer A
        sta BUF_B+65,y          ; buffer B
        iny                     ; next cell
        cpy #14                 ; all 14 done?
        bcc bbr_lp              ; no
        rts                     ; done

; bu_dying: pieces flicker and blow up one by one, then the next stage.
bu_dying
        dec bossDeathTimer      ; count down
        beq bd_done             ; explosion is over
        lda bossDeathTimer      ; flicker clock
        ldx #1                  ; white...
        and #2                  ; toggles every 2 frames
        beq bd_col              ; ...or
        ldx #7                  ; yellow
bd_col  txa                     ; chosen color
        ldx #4                  ; all five pieces
bd_clp  sta vsColor+6,x         ; recolor one
        dex                     ; next piece
        bpl bd_clp              ; until done
        dec bdTick              ; time for the next bang?
        beq bd_bang             ; yes
        ldy bdNext              ; the next piece to go
        cpy #5                  ; all gone already?
        bcs bd_ret              ; yes: just wait for the end
        ldx bdOrder,y           ; its slot
        lda bdTick              ; frames it has left (1..10)
        jsr blast_shape         ; it is burning already
        sta vsPtr,x             ; show the explosion
bd_ret  rts                     ; done
bd_bang
        lda #11                 ; frames per piece
        sta bdTick              ; restart
        ldy bdNext              ; which piece
        ldx bdOrder,y           ; its slot
        jsr ue_despawn          ; gone
        inc bdNext              ; next one
        lda #FX_BANG            ; a small shake
        sta fxTimer             ; fx_irq does it
        jmp sfx_explosion       ; bang (returns for us)
bd_done
        jsr sfx_finale          ; long rumble
        lda #0                  ; no tens
        ldy #BOSS_BONUS         ; hundreds
        jsr add_score           ; times the multiplier
        jmp clear_start         ; STAGE CLEAR (returns for us)

; stage_next: STAGE CLEAR is over (from stage_clear).
stage_next
        php                     ; save the interrupt flag
        sei                     ; an IRQ must not run in decimal mode
        sed                     ; decimal mode
        lda stageNum            ; stage number
        cmp #$99                ; two digits is all we show
        beq bd_max              ; stay at 99
        clc                     ; clear carry for add
        adc #1                  ; next stage
        sta stageNum            ; store it
bd_max  plp                     ; binary mode and interrupts back
        lda level               ; difficulty column
        cmp #LV_MAX             ; already the hardest?
        bcs bd_next             ; yes: stay there
        inc level               ; no: one step up
bd_next jsr boss_next           ; another boss next time
        jmp stage_begin         ; on to the next stage (returns for us)

; =====================================================================
;  BOSS WARNING
;  The way is clear for the boss: WARNING flies in from the right, blinks in
;  the color of this boss and leaves to the left. Then the boss comes. Same
;  letters as STAGE CLEAR (cl_char), painted into the blocks of the title
;  letters. Slots 6-10, free because no enemy is left.
; =====================================================================
WA_HOLD     = 64                ; frames it stands still
WA_CHARS    = 7                 ; letters to paint

; warn_start: instead of an immediate boss_spawn.
warn_start
        lda #BS_WARN            ; no more enemies
        sta bossState           ; boss_warn takes over
        jsr boss_alarm          ; each boss has its own
        ldx #15                 ; two letters
ws_ch   lda waGlyphs,x          ; that only this word needs
        sta CHARSET+CL_L*8,x    ; into the character set
        dex                     ; next byte
        bpl ws_ch               ; until done
        ldx #6                  ; seven rows
        lda #$aa                ; all in the
ws_row  sta clRow,x             ; sprite's own color
        dex                     ; next row
        bpl ws_row              ; until done
        lda #WA_HOLD            ; how long it stays
        sta clHold              ; count down
        lda #CL_FAR             ; far outside
        sta clDist              ; comes closer
        ldx #0                  ; nothing
        stx clStep              ; painted yet
        txa                     ; empty blocks
ws_wipe sta CL_WORD3,x          ; four of them
        sta CL_WORD3+64,x       ; and the fifth
        inx                     ; next byte
        bne ws_wipe             ; until done
        rts                     ; done

; boss_warn: one frame of it (from boss_update).
boss_warn
        ldx clStep              ; still painting?
        cpx #WA_CHARS           ; one letter per frame
        bcs wa_fly              ; no: move
        inc clStep              ; next one
        txa                     ; its number
        adc #CL_CHARS+1         ; behind those of STAGE CLEAR (carry is clear)
        tax                     ; cl_char wants one more
        jmp cl_char             ; paint it (returns for us)
wa_fly  jsr cl_move             ; new distance
        bcc wa_put              ; still there
        jmp boss_spawn          ; gone: bring in the boss (returns for us)
wa_put  ldx #4                  ; five sprites
wa_lp   lda clHold              ; leaving?
        beq wa_left             ; yes
        lda waX,x               ; its place
        clc                     ; clear carry for add
        adc clDist              ; to the right of it
        sta vsXlo+6,x           ; X
        lda #0                  ; ninth bit
        rol                     ; is the carry
        bpl wa_hi               ; always
wa_left lda waX,x               ; its place
        sec                     ; set carry for subtract
        sbc clDist              ; to the left of it
        bcs wa_l                ; still on the screen
        lda #0                  ; behind the border
wa_l    sta vsXlo+6,x           ; X
        lda #0                  ; left part of the screen
wa_hi   sta vsXhi+6,x           ; X, ninth bit
        lda #WA_Y               ; height
        sta vsY+6,x             ; stays the same
        txa                     ; 0..4
        clc                     ; clear carry for add
        adc #CL_WORD3/64        ; its block
        sta vsPtr+6,x           ; shape
        lda #1                  ; harmless,
        sta vsState+6,x         ; shots go through
        sta vsActive+6,x        ; visible
        ldy bossKind            ; which boss?
        lda clHold              ; blink clock
        and #8                  ; toggles every 8 frames
        beq wa_col              ; its color
        ldy #3                  ; or white
wa_col  lda waColor,y           ; look it up
        sta vsColor+6,x         ; store
        dex                     ; next sprite
        bpl wa_lp               ; until done
        rts                     ; done
WA_Y        = 112               ; height of the word

; ---------------------------------------------------------------------
; Sound effects: priority, first step, and the steps (see sfx_play)
; ---------------------------------------------------------------------
sfPrio      !byte 1,1,2,2,2,2,2,2,2,2,2,2,2,2,2,3,3,4,4,4,4,4,4 ; in the order of the SF_ numbers
sfFirst     !byte 0,2,5,7,9,11,13,16,22,34,37,40,43,46,48,51,53,55,57,59,61,66,71 ; first step
; one entry per step, and one more with 0 frames to end each sound
; waveform: $10 triangle, $20 sawtooth, $40 pulse, $80 noise
stWave      !byte $20,$00   ; fire
            !byte $10,$10,$00   ; ready
            !byte $80,$00   ; explosion
            !byte $10,$00   ; clink
            !byte $80,$00   ; core
            !byte $80,$00   ; launch
            !byte $20,$20,$00   ; beam
            !byte $80,$10,$10,$10,$10,$00   ; crack
            !byte $80,$40,$40,$40,$40,$40,$40,$40,$40,$40,$40,$00   ; clang
            !byte $10,$10,$00   ; mine
            !byte $80,$80,$00   ; pop
            !byte $80,$40,$00   ; clunk
            !byte $80,$80,$00   ; wreck
            !byte $80,$00   ; open
            !byte $80,$40,$00   ; shut
            !byte $20,$00   ; pickup
            !byte $10,$00   ; shield
            !byte $40,$00   ; hit
            !byte $20,$00   ; life
            !byte $40,$00   ; boss
            !byte $40,$40,$40,$40,$00   ; klaxon
            !byte $20,$20,$20,$20,$00   ; siren
            !byte $80,$80,$80,$00   ; finale
; frames
stLen       !byte $06,$00   ; fire
            !byte $03,$04,$00   ; ready
            !byte $10,$00   ; explosion
            !byte $03,$00   ; clink
            !byte $07,$00   ; core
            !byte $0a,$00   ; launch
            !byte $04,$0c,$00   ; beam
            !byte $02,$03,$03,$03,$04,$00   ; crack
            !byte $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$00   ; clang
            !byte $04,$05,$00   ; mine
            !byte $02,$07,$00   ; pop
            !byte $01,$05,$00   ; clunk
            !byte $07,$12,$00   ; wreck
            !byte $10,$00   ; open
            !byte $02,$07,$00   ; shut
            !byte $0a,$00   ; pickup
            !byte $09,$00   ; shield
            !byte $14,$00   ; hit
            !byte $18,$00   ; life
            !byte $1e,$00   ; boss
            !byte $09,$09,$09,$09,$00   ; klaxon
            !byte $0a,$0a,$0a,$0a,$00   ; siren
            !byte $08,$0a,$1a,$00   ; finale
; start pitch, high byte
stFreq      !byte $28,$00   ; fire
            !byte $40,$60,$00   ; ready
            !byte $18,$00   ; explosion
            !byte $60,$00   ; clink
            !byte $30,$00   ; core
            !byte $10,$00   ; launch
            !byte $60,$44,$00   ; beam
            !byte $70,$b4,$86,$d4,$9c,$00   ; crack
            !byte $60,$3a,$57,$3a,$57,$3a,$57,$3a,$57,$3a,$57,$00   ; clang
            !byte $1c,$0e,$00   ; mine
            !byte $60,$24,$00   ; pop
            !byte $20,$0c,$00   ; clunk
            !byte $2c,$14,$00   ; wreck
            !byte $05,$00   ; open
            !byte $0c,$05,$00   ; shut
            !byte $14,$00   ; pickup
            !byte $50,$00   ; shield
            !byte $0a,$00   ; hit
            !byte $10,$00   ; life
            !byte $04,$00   ; boss
            !byte $0b,$08,$0b,$08,$00   ; klaxon
            !byte $09,$0e,$09,$0e,$00   ; siren
            !byte $30,$1a,$0e,$00   ; finale
; slide per frame, low and high byte
stSwLo      !byte $00,$00   ; fire
            !byte $00,$00,$00   ; ready
            !byte $00,$00   ; explosion
            !byte $00,$00   ; clink
            !byte $00,$00   ; core
            !byte $00,$00   ; launch
            !byte $00,$00,$00   ; beam
            !byte $00,$00,$00,$00,$00,$00   ; crack
            !byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00   ; clang
            !byte $00,$80,$00   ; mine
            !byte $00,$00,$00   ; pop
            !byte $00,$00,$00   ; clunk
            !byte $00,$40,$00   ; wreck
            !byte $00,$00   ; open
            !byte $00,$c0,$00   ; shut
            !byte $00,$00   ; pickup
            !byte $00,$00   ; shield
            !byte $c0,$00   ; hit
            !byte $00,$00   ; life
            !byte $30,$00   ; boss
            !byte $00,$00,$00,$00,$00   ; klaxon
            !byte $90,$70,$90,$70,$00   ; siren
            !byte $00,$00,$a0,$00   ; finale
stSwHi      !byte $fd,$00   ; fire
            !byte $00,$00,$00   ; ready
            !byte $ff,$00   ; explosion
            !byte $00,$00   ; clink
            !byte $fa,$00   ; core
            !byte $03,$00   ; launch
            !byte $f9,$fb,$00   ; beam
            !byte $00,$fe,$fe,$fe,$fe,$00   ; crack
            !byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00   ; clang
            !byte $fd,$02,$00   ; mine
            !byte $00,$fc,$00   ; pop
            !byte $00,$ff,$00   ; clunk
            !byte $fc,$ff,$00   ; wreck
            !byte $01,$00   ; open
            !byte $00,$ff,$00   ; shut
            !byte $04,$00   ; pickup
            !byte $f8,$00   ; shield
            !byte $ff,$00   ; hit
            !byte $02,$00   ; life
            !byte $00,$00   ; boss
            !byte $00,$00,$00,$00,$00   ; klaxon
            !byte $00,$ff,$00,$ff,$00   ; siren
            !byte $fc,$ff,$ff,$00   ; finale
; attack and decay. SF_ON = no new attack, the note goes on
stEnv       !byte $09,$00   ; fire
            !byte $08,$ff,$00   ; ready
            !byte $0a,$00   ; explosion
            !byte $08,$00   ; clink
            !byte $08,$00   ; core
            !byte $08,$00   ; launch
            !byte $0a,$ff,$00   ; beam
            !byte $08,$0a,$ff,$ff,$ff,$00   ; crack
            !byte $0a,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$00   ; clang
            !byte $08,$ff,$00   ; mine
            !byte $09,$ff,$00   ; pop
            !byte $09,$ff,$00   ; clunk
            !byte $0a,$0b,$00   ; wreck
            !byte $0b,$00   ; open
            !byte $09,$ff,$00   ; shut
            !byte $08,$00   ; pickup
            !byte $08,$00   ; shield
            !byte $0a,$00   ; hit
            !byte $08,$00   ; life
            !byte $08,$00   ; boss
            !byte $0a,$0a,$0a,$0a,$00   ; klaxon
            !byte $0b,$ff,$0b,$ff,$00   ; siren
            !byte $0a,$0b,$0c,$00   ; finale

; =====================================================================
;  COMBO, PICKUPS, EXTRA SHIPS
;  Combo: every COMBO_STEP kills raise the score multiplier by one (up to
;  COMBO_MAX). COMBO_TIME frames without a kill, or losing a ship, ends it.
;  Pickups: shooting down a whole formation drops one, in this order:
;  spread shot, speed, shield, bonus points. One you already have turns into
;  bonus points. It uses its own sprite slot (PICKUP_SLOT).
; =====================================================================
COMBO_STEP  = 4                 ; kills per step of the multiplier
COMBO_MAX   = 5                 ; highest multiplier
COMBO_TIME  = 150               ; frames (3 s) until the combo ends
COMBO_WARN  = 50                ; it blinks for the last second
LIFE_FIRST  = $01               ; first extra ship at 10,000 points (BCD ten thousands)
LIFE_STEP   = $02               ; then every 20,000 more (BCD ten thousands)
LIFE_FLASH  = 80                ; frames the ship count blinks
BOSS_BONUS  = $10               ; 1,000 points x multiplier (BCD hundreds)
PICK_BONUS  = $02               ; 200 points x multiplier (BCD hundreds)
SPREAD_VY   = 2                 ; side shots: pixels up or down per frame
SPREAD_LIFE = 18                ; side shots: range in frames
SHIP_SLOW   = 2                 ; ship speed (pixels/frame)
SHIP_FAST   = 3                 ; ...with the speed pickup
SHIELD_GRACE = 75               ; frames you can't be hit after the shield breaks
PICK_HITW   = 18                ; pickups are easy to catch
PICK_HITH   = 16
PICK_COLOR  = 14                ; light blue, blinks white: no enemy looks like that
PK_SPEED    = 1                 ; pickup types: 0 spread, 1 speed, 2 shield, 3 bonus
PK_BONUS    = 3
CH_X        = 53                ; HUD characters: "x", then the three power icons
CH_ICON     = 54

; --- state (pwSpread, pwSpeed, pwShield must stay in this order) ---
pwSpread    !byte 0             ; 1 = you have it
pwSpeed     !byte 0
pwShield    !byte 0
shipSpeed   !byte SHIP_SLOW     ; pixels/frame
comboMult   !byte 1             ; score multiplier 1..COMBO_MAX
comboNeed   !byte COMBO_STEP    ; kills until it goes up
comboTimer  !byte 0             ; frames until the combo ends
nextLife    !byte LIFE_FIRST    ; score for the next extra ship (BCD ten thousands)
lifeFlash   !byte 0             ; frames the ship count still blinks
pkType      !byte 0             ; type of the pickup on screen
pkNext      !byte 0             ; type of the next one
pkPend      !byte 0             ; height of a pickup waiting for its turn, 0 = none
pkTick      !byte 0             ; blink clock
waveTag     !byte 0             ; number (0..7) of the formation being sent
waveAlive   !fill 9,0           ; per formation: members not shot down yet (8: mines)
vsWave      !fill 5,0           ; enemy slots 6..10: which formation it belongs to
ptLo        !byte 0             ; scratch: points to add
ptHi        !byte 0
ckX         !byte 0             ; scratch: caller's X and Y
ckY         !byte 0
spVY        !byte 0             ; scratch: side shot direction
spAlt       !byte SPREAD_VY     ; direction of the last single side shot
spOld       !byte 0             ; scratch: take_side
spSlot      !byte 0

; run_reset: new run. power_loss: ship lost, powers and combo are gone.
run_reset
        lda #LIFE_FIRST         ; first extra ship
        sta nextLife            ; ten thousands
        lda #0                  ; zero for the rest
        sta lifeFlash           ; no blinking
        sta pkPend              ; nothing waiting
        ldx #PICKUP_SLOT        ; a pickup left over from the last run
        jsr ue_despawn          ; goes away
power_loss
        lda #0                  ; zero = not owned
        sta pwSpread            ; single shot
        sta pwSpeed             ; normal speed
        sta pwShield            ; no shield
        sta pkNext              ; next pickup is a spread shot again
        lda #SHIP_SLOW          ; normal speed
        sta shipSpeed           ; pixels per frame
combo_reset
        lda #1                  ; x1
        sta comboMult           ; multiplier
        lda #COMBO_STEP         ; full count to go
        sta comboNeed           ; until x2
        rts                     ; done

; ---------------------------------------------------------------------
; combo_kill: end of kill_enemy_y, Y = enemy slot. Raises the combo, adds
; the points and drops a pickup if this was the last of its formation.
; Enemies that ram you or fly past don't count. Keeps X and Y.
; ---------------------------------------------------------------------
combo_kill
        stx ckX                 ; check_hits needs both back
        sty ckY                 ; enemy slot
        jsr ck_count            ; combo
        lda #SCORE_PER_KILL     ; points
        ldy #0                  ; no hundreds
        jsr add_score           ; times the multiplier
        ldy ckY                 ; enemy slot
        ldx vsWave-6,y          ; its formation
        dec waveAlive,x         ; one less to go
        bne ck_ret              ; not the last one
        lda vsActive+PICKUP_SLOT; is a pickup still on screen?
        bne ck_wait             ; yes: this one has to wait
        lda vsXlo,y             ; drop it where the enemy was
        sta vsXlo+PICKUP_SLOT   ; X low
        lda vsXhi,y             ; X bit 8
        sta vsXhi+PICKUP_SLOT   ; X high
        lda vsY,y               ; height
        jsr pick_put            ; choose the type and show it
        jmp ck_ret              ; done
ck_wait lda vsY,y               ; remember the height (never 0)
        sta pkPend              ; pickup_update sends it later
ck_ret  ldx ckX                 ; restore X
        ldy ckY                 ; restore Y
        rts                     ; back to check_hits

; ck_count: one more kill for the combo. Keeps X, Y.
ck_count
        lda #COMBO_TIME         ; restart
        sta comboTimer          ; the clock
        lda comboMult           ; multiplier
        cmp #COMBO_MAX          ; at the top?
        bcs cc_ret              ; yes
        dec comboNeed           ; one kill less to go
        bne cc_ret              ; not yet
        lda #COMBO_STEP         ; next step
        sta comboNeed           ; needs this many
        inc comboMult           ; one up
cc_ret  rts                     ; done

; add_score: add A (BCD tens) and Y (BCD hundreds) x the multiplier. Stops at
; 999999. Interrupts are off for one addition at a time: they must not run in
; decimal mode, and the sprite multiplexer can't wait for all five.
add_score
        sta ptLo                ; low pair of digits
        sty ptHi                ; middle pair
        ldx comboMult           ; how many times
ps_lp   php                     ; save flags
        sei                     ; no interrupts
        sed                     ; decimal mode
        clc                     ; clear carry for add
        lda score               ; low pair
        adc ptLo                ; add
        sta score               ; store
        lda score+1             ; middle pair
        adc ptHi                ; add with carry
        sta score+1             ; store
        lda score+2             ; high pair
        adc #0                  ; carry only
        bcc ps_ok               ; no overflow
        lda #$99                ; past 999999:
        sta score               ; hold it there
        sta score+1             ; all nines
ps_ok   sta score+2             ; store the high pair
        plp                     ; decimal off, interrupts as before
        dex                     ; once more?
        bne ps_lp               ; until done
        rts                     ; done

; ---------------------------------------------------------------------
; pick_put: show the next pickup at height A; its X is already set.
; ---------------------------------------------------------------------
pick_put
        cmp #74                 ; above the ship's reach?
        bcs pp_low              ; no
        lda #74                 ; highest
pp_low  cmp #222                ; below it?
        bcc pp_y                ; no
        lda #221                ; lowest
pp_y    sta vsY+PICKUP_SLOT     ; height
        lda pkNext              ; this one's type
        tax                     ; keep it in X
        clc                     ; clear carry for add
        adc #1                  ; the one after it
        and #3                  ; 4 types, round and round
        sta pkNext              ; for next time
        cpx #PK_BONUS           ; bonus points?
        beq pp_type             ; yes
        lda pwSpread,x          ; do you have this power already?
        beq pp_type             ; no: offer it
        ldx #PK_BONUS           ; yes: points instead
pp_type stx pkType              ; remember the type
        txa                     ; type
        clc                     ; clear carry for add
        adc #SPR_PICK           ; first pickup shape
        sta vsPtr+PICKUP_SLOT   ; shape
        lda #PICK_COLOR         ; ring color
        sta vsColor+PICKUP_SLOT ; set it
        lda #1                  ; live
        sta vsActive+PICKUP_SLOT; on screen
        ldx #PICKUP_SLOT        ; not inside the rock
        jmp terr_fit            ; (returns for us)

; pickup_update: drift left with the stars, blink, and be collected.
pickup_update
        inc pkTick              ; blink clock
        lda vsActive+PICKUP_SLOT; one on screen?
        beq pk_none             ; no: maybe one is waiting
        lda vsXlo+PICKUP_SLOT   ; X low byte
        bne pk_left             ; no borrow
        lda vsXhi+PICKUP_SLOT   ; at X = 0?
        beq pk_off              ; yes: gone
        dec vsXhi+PICKUP_SLOT   ; borrow
pk_left dec vsXlo+PICKUP_SLOT   ; one pixel left
        lda vsXhi+PICKUP_SLOT   ; right part of the screen?
        bne pk_on               ; yes
        lda vsXlo+PICKUP_SLOT   ; near the left edge?
        cmp #8                  ; same limit as the enemies
        bcs pk_on               ; no
pk_off  ldx #PICKUP_SLOT        ; missed it
        jmp ue_despawn          ; remove it (returns for us)
pk_on   ldx #PICKUP_SLOT        ; one that came in from the right edge
        jsr terr_steer          ; may still have to get clear of the rock
        ldy #PICK_COLOR         ; ring color
        lda pkTick              ; blink clock
        and #8                  ; every 8 frames
        beq pk_col              ; normal
        ldy #1                  ; white
pk_col  sty vsColor+PICKUP_SLOT ; set it
        lda playerState         ; is the ship
        cmp #PS_EXPLODE         ; blowing up?
        beq pk_ret              ; then it can't collect
        lda #PICK_HITW          ; generous box
        sta cphW                ; width
        lda #PICK_HITH          ; height too
        sta cphH                ; for cph_overlap
        ldx #PICKUP_SLOT        ; the pickup
        jsr cph_overlap         ; touching the ship?
        bcc pk_ret              ; no
        jsr ue_despawn          ; collected: remove the sprite
        ldx pkType              ; what is it?
        cpx #PK_BONUS           ; points?
        beq pk_pts              ; yes
        lda #1                  ; owned
        sta pwSpread,x          ; switch the power on
        cpx #PK_SPEED           ; speed?
        bne pk_ship             ; no
        lda #SHIP_FAST          ; faster
        sta shipSpeed           ; from the next frame on
pk_ship jsr ship_shape          ; the shield shows on the ship
        jmp sfx_pickup          ; sound (returns for us)
pk_pts  lda #0                  ; no tens
        ldy #PICK_BONUS         ; hundreds
        jsr add_score           ; times the multiplier
        jmp sfx_pickup          ; sound (returns for us)
pk_none lda pkPend              ; one waiting?
        beq pk_ret              ; no
        ldx bossState           ; boss on screen?
        bne pk_ret              ; then it waits for the next stage
        stx pkPend              ; X = 0: not waiting any more
        ldx #$54                ; it comes in from the right:
        stx vsXlo+PICKUP_SLOT   ; X = 340
        ldx #1                  ; bit 8
        stx vsXhi+PICKUP_SLOT   ; set
        jmp pick_put            ; A = height (returns for us)
pk_ret  rts                     ; done

; shield_break: from player_hit. The shield takes the hit; you keep the ship,
; your powers and the combo, and can't be hit for a moment.
shield_break
        lda #0                  ; used up
        sta pwShield            ; no shield
        lda #PS_INVULN          ; blink like after a respawn
        sta playerState         ; can't be hit
        lda #SHIELD_GRACE       ; long enough to get clear of a boss
        sta playerTimer         ; countdown
        jsr ship_shape          ; plain ship again
        jmp sfx_shield          ; falling whistle (returns for us)

; spread_shots: after a normal shot, add two that fan out. The straight shot
; always comes first. Slots that are free or hold older side shots will do;
; with just one of them (fast tapping) a single side shot flies, up and down
; in turn.
spread_shots
        lda pwSpread            ; have it?
        beq sps_ret             ; no
        ldy #0                  ; count usable shot slots
        ldx #5                  ; slots 5..0
sps_cnt lda vsActive,x          ; in use?
        beq sps_use             ; no: usable
        lda vsVY,x              ; an older side shot?
        beq sps_nx              ; no: a straight shot or beam stays
sps_use iny                     ; one more usable
sps_nx  dex                     ; next slot
        bpl sps_cnt             ; all six
        cpy #2                  ; enough for the pair?
        bcs sps_two             ; yes
        tya                     ; one?
        beq sps_ret             ; not even that
        lda spAlt               ; direction of the last single one
        eor #SPREAD_VY xor (256-SPREAD_VY); the other way
        sta spAlt               ; remember
        jmp sps_one             ; fire it (returns for us)
sps_two
        lda #256-SPREAD_VY      ; upward
        jsr sps_one             ; first
        lda #SPREAD_VY          ; downward
sps_one sta spVY                ; remember the direction
        jsr spawn_player_bullet ; a plain shot; X = its slot
        lda spVY                ; direction
        sta vsVY,x              ; update_bullets moves it
        lda #SPR_SIDE           ; its own, smaller shape:
        sta vsPtr,x             ; build_schedule hides these first
        lda #SPREAD_LIFE        ; short range
        sta vsExplodeTimer,x    ; frames to live
sps_ret rts                     ; done

; take_side: from spawn_player_bullet when all six slots are in use. The side
; shot with the least time left gives up its slot, so a spread never costs you
; a straight shot or a beam.
take_side
        lda #$ff                ; none found yet
        sta spOld               ; least time left so far
        ldx #5                  ; slots 5..0
ts_lp   lda vsVY,x              ; side shot?
        beq ts_nx               ; no
        lda vsExplodeTimer,x    ; its time left
        cmp spOld               ; less than the best so far?
        bcs ts_nx               ; no
        sta spOld               ; new best
        stx spSlot              ; and its slot
ts_nx   dex                     ; next slot
        bpl ts_lp               ; all six
        lda spOld               ; found one?
        bmi ts_ret              ; $ff: no, so no new shot
        ldx spSlot              ; this slot
        jmp spb_do              ; put the new shot there (returns for us)
ts_ret  rts                     ; done

; ---------------------------------------------------------------------
; combo_hud: once per frame: combo countdown, extra ships, and the HUD
; cells for both (row 0: cols 14-15 multiplier, 17, 19 and 21 powers).
; ---------------------------------------------------------------------
combo_hud
        lda bossState           ; boss on screen?
        bne cb_life             ; nothing to shoot down: the clock stands still
        lda comboTimer          ; running?
        beq cb_life             ; no
        dec comboTimer          ; one frame less
        bne cb_life             ; still going
        jsr combo_reset         ; too slow: back to x1
        ; --- extra ship? ---
cb_life lda score+2             ; ten thousands
        cmp nextLife            ; reached the goal?
        bcc cb_flash            ; not yet
        php                     ; save flags
        sei                     ; no interrupts in decimal mode
        sed                     ; decimal mode
        lda nextLife            ; next goal
        clc                     ; clear carry for add
        adc #LIFE_STEP          ; further up
        bcc cb_goal             ; still a possible score
        lda #$ff                ; past 999999: never again
cb_goal sta nextLife            ; store
        plp                     ; decimal off, interrupts as before
        lda lives               ; ships left
        cmp #9                  ; the HUD has one digit
        bcs cb_flash            ; full
        inc lives               ; one more
        lda #LIFE_FLASH         ; make it noticeable
        sta lifeFlash           ; blink the number
        jsr sfx_life            ; and play a sound
cb_flash
        lda lifeFlash           ; blinking?
        beq cb_mult             ; no
        dec lifeFlash           ; count down
        ldy #HUD_COLOR          ; white
        lda lifeFlash           ; ends on 0 = white
        and #8                  ; every 8 frames
        beq cb_lcol             ; white
        ldy #5                  ; green
cb_lcol sty COLORRAM+52         ; ship count
        ; --- multiplier ---
cb_mult ldx #0                  ; blank
        ldy #0                  ; blank
        lda comboMult           ; multiplier
        cmp #2                  ; x1 is not shown
        bcc cb_mput             ; blank
        lda bossState           ; clock standing still?
        bne cb_mshow            ; then no blinking
        lda comboTimer          ; time left
        cmp #COMBO_WARN         ; running out?
        bcs cb_mshow            ; no
        and #4                  ; blink fast
        beq cb_mput             ; off
cb_mshow
        ldx #CH_X               ; "x"
        lda comboMult           ; number
        clc                     ; clear carry for add
        adc #DIGIT_BASE         ; digit character
        tay                     ; into Y
cb_mput stx BUF_A+14            ; both buffers
        stx BUF_B+14            ; "x"
        sty BUF_A+15            ; both buffers
        sty BUF_B+15            ; digit
        lda #7                  ; yellow (HUD text colors must be 0-7)
        sta COLORRAM+14         ; "x"
        sta COLORRAM+15         ; digit
        ; --- powers ---
        ldx #2                  ; shield, speed, spread
cb_pw   txa                     ; which one
        asl                     ; every second column
        tay                     ; as index
        lda pwSpread,x          ; owned?
        beq cb_pput             ; no: A = 0 = blank
        txa                     ; which one
        clc                     ; clear carry for add
        adc #CH_ICON            ; its icon
cb_pput sta BUF_A+17,y          ; both buffers
        sta BUF_B+17,y          ; icon
        lda #3                  ; cyan
        sta COLORRAM+17,y       ; icon color
        dex                     ; next
        bpl cb_pw               ; all three
        rts                     ; done


!if * > $5800 { !error "stage code runs into the splash data at $5800" }

; =====================================================================
;  BOOT SPLASH DATA (VIC bank 1) — aretype.kla, Koala format:
;  2-byte load address, 8000B bitmap, 1000B screen, 1000B colram, 1B bg.
;  Regenerate with: npx retropixels -c yuv -r 16 -d bayer8x8 \
;                       -o aretype.kla aretype.png
;  Screen RAM must be $0400-aligned and the bitmap $2000-aligned inside
;  the bank; $4000 holds the music, so the bitmap takes $6000.
; =====================================================================
* = $5800                       ; color-RAM table: copied to $d800 by show_splash
splash_colram   !binary "aretype.kla",1000,9002   ; 1000 bytes, one low-nibble color per 4x8 cell
* = $5c00                       ; bitmap screen RAM ($0400-aligned slot 7 of bank 1)
splash_screen   !binary "aretype.kla",1000,8002   ; two colors per cell: hi nibble = bit-pair 01, lo = 10
* = $6000                       ; bitmap ($2000-aligned second half of bank 1)
splash_bitmap   !binary "aretype.kla",8000,2      ; 8000 bytes: 40x25 cells x 8 rows of bit-pairs
splash_bg       !binary "aretype.kla",1,10002     ; Koala background byte -> $d021 (bit-pair 00)


* = $8000
; =====================================================================
;  TERRAIN: rock on the ceiling and the ground, with a gap to fly through
;  Each stage has a script of (columns, ceiling height, floor height). Every
;  new map column moves both heights one step toward the script's values, so
;  slopes are always 45 degrees. terr_column draws the column into the cache of
;  the scroller; its limits go into the ring trTop/trBot, and everything that
;  can hit rock asks that ring (tr_at), never the screen.
;  Rock uses the two shared background colors; color RAM (fixed per row) only
;  gives the glow of pods and lamps: red in the upper half, green in the lower.
; =====================================================================
TILE_ROCK   = 57                ; boulders: 7 shapes of 4 rows x 6 columns each
ROCK_CFLAT  = 24                ; shapes (added to the tile): ceiling edge,
ROCK_CDOWN  = 48                ; getting thicker,
ROCK_CUP    = 72                ; getting thinner;
ROCK_FFLAT  = 96                ; floor edge,
ROCK_FUP    = 120               ; rising,
ROCK_FDOWN  = 144               ; falling
TILE_MBODY  = TILE_ROCK+168     ; machine: frame, vent, pipe, lamps, frame
TILE_MLOW   = TILE_MBODY+5      ; its lower end: frame, plate, joint, frame
TILE_MUP    = TILE_MLOW+4       ; its upper end
TILE_PODC   = TILE_MUP+4        ; pod on the ceiling, 3 x 2 tiles
TILE_PODF   = TILE_PODC+6       ; pod on the floor
ROCK_TILES  = 193               ; all of them
TERR_TOP    = 65                ; row 2 starts at line 67; the rough edge gets 2 lines of mercy
TERR_BOT    = 237               ; row 22 ends at line 235; the same mercy
TERR_LAST   = 2                 ; terrain ends when this many formations are left
TERR_STEP   = 6                 ; enemies dodge at most this many pixels/frame
TERR_OPEN   = 40                ; this many flat columns in a row: nothing on screen

; --- per stage: script start and rock colors (light edge, dark body) ---
tsStart     !byte tsS1-tsData,tsS2-tsData,tsS3-tsData,tsS4-tsData,tsS5-tsData,tsS6-tsData,tsS7-tsData,tsS8-tsData
lvRockHi    !byte  12,  5, 14, 15, 10,  8,  3, 10   ; grey, green, light blue, light grey, light red...
lvRockLo    !byte   9, 11,  6, 11,  2,  9,  6,  4   ; brown, dark grey, blue, dark grey, red...

; --- scripts: columns, ceiling*16+floor (in rows). 0,x = go on at x. ---
; Free height is 21 - ceiling - floor rows; keep it at 9 or more. Give a height
; change at least as many columns as steps, or the slope never gets there.
; MACH / PODS: the step carries a machine or a pod on both sides. It needs 10
; columns or more, and the heights of the step before it (already reached).
MACH    = 128
PODS    = 64
TURR    = 32                    ; add it to one of these: turrets on the ceiling and the floor
tsData
tsS1        !byte  6,$00        ; stage 1: like the picture: low boulders
tsL1        !byte 4,$12, 4,$24, 3,$13, 3,$23, PODS+10,$23, 3,$15
            !byte 4,$12, 3,$22, MACH+TURR+10,$22, 4,$21, 4,$14
            !byte 0,tsL1-tsData
tsS2        !byte  6,$00        ; stage 2
tsL2        !byte 4,$22, 4,$31, 4,$14, 3,$23, PODS+TURR+10,$23, 4,$14
            !byte 5,$32, 3,$22, MACH+TURR+10,$22, 4,$14, 5,$41
            !byte 0,tsL2-tsData
tsS3        !byte  4,$00        ; stage 3
tsL3        !byte 4,$32, 4,$15, 5,$51, 4,$33, MACH+TURR+10,$33, 5,$25
            !byte 4,$34, PODS+TURR+10,$34, 4,$52, 6,$16, 3,$34
            !byte 0,tsL3-tsData
tsS4        !byte  4,$00        ; stage 4
tsL4        !byte 4,$44, 5,$71, 5,$45, PODS+TURR+10,$45, 5,$17, 5,$44
            !byte MACH+TURR+10,$44, 4,$62, 5,$26, 3,$54, 4,$36
            !byte 0,tsL4-tsData
tsS5        !byte  4,$00        ; stage 5
tsL5        !byte 4,$55, 5,$72, 5,$46, MACH+TURR+10,$46, 5,$28, 5,$55
            !byte PODS+TURR+10,$55, 4,$73, 5,$37, 3,$55, 4,$64
            !byte 0,tsL5-tsData
tsS6        !byte  4,$00        ; stage 6
tsL6        !byte 4,$55, 4,$73, 5,$46, PODS+TURR+10,$46, 5,$28, 5,$55
            !byte MACH+TURR+10,$55, 5,$72, 4,$64, 5,$37, 3,$46
            !byte 0,tsL6-tsData
tsS7        !byte  4,$00        ; stage 7
tsL7        !byte 4,$56, 5,$82, 5,$55, MACH+TURR+10,$55, 5,$28, 5,$46
            !byte PODS+TURR+10,$46, 4,$73, 5,$38, 4,$65, 4,$47
            !byte 0,tsL7-tsData
tsS8        !byte  4,$00        ; stage 8
tsL8        !byte 4,$66, 5,$92, 6,$56, PODS+TURR+10,$56, 5,$29, 5,$56
            !byte MACH+TURR+10,$56, 4,$74, 5,$39, 4,$66, 4,$84
            !byte 0,tsL8-tsData
tsTitle     !byte  1,$01        ; title screen: only a floor, at most 3 rows (the ship
tsLT        !byte 4,$03, 3,$01, 4,$03,PODS+10,$03, 3,$01 ; and the score table are above it)
            !byte 4,$02, 3,$00, 4,$03,MACH+10,$03, 3,$01
            !byte 0,tsLT-tsData
!if * - tsData > 255 { !error "terrain scripts too long" }

; what stands in each of the 10 columns: 0 rock, 1-8 machine, 9-11 pod
trKind      !byte 0,1,2,3,4,2,3,2,8,0           ; machine
            !byte 0,0,0,9,10,11,0,0,0,0         ; pod
mcBody      !byte 0,TILE_MBODY,TILE_MBODY+1,TILE_MBODY+2,TILE_MBODY+3,0,0,0,TILE_MBODY+4,0,0,0 ; 0 = not a machine
mcLow       !byte 0,TILE_MLOW,TILE_MLOW+1,TILE_MLOW+2,TILE_MLOW+1,0,0,0,TILE_MLOW+3
mcUp        !byte 0,TILE_MUP,TILE_MUP+1,TILE_MUP+2,TILE_MUP+1,0,0,0,TILE_MUP+3

rowTile     !for row, 0, 24 { !byte TILE_ROCK+(row&3)*6 } ; boulders repeat every 4 rows

; 193 tiles, 4x8 double-wide pixels: 00 sky or crack, 01 light, 10 body, 11 glow
rock_glyphs
        !byte $05,$16,$59,$66,$5a,$6a,$aa,$aa  ; body row 0 col 0
        !byte $80,$60,$a1,$a1,$a1,$86,$89,$86  ; body row 0 col 1
        !byte $01,$52,$52,$60,$a8,$a8,$aa,$aa  ; body row 0 col 2
        !byte $aa,$aa,$aa,$aa,$aa,$aa,$2a,$2a  ; body row 0 col 3
        !byte $a2,$a0,$a0,$a0,$a8,$a0,$80,$01  ; body row 0 col 4
        !byte $82,$80,$00,$01,$01,$51,$50,$54  ; body row 0 col 5
        !byte $2a,$2a,$88,$80,$81,$85,$85,$85  ; body row 1 col 0
        !byte $8a,$2a,$2a,$0a,$40,$54,$5a,$6a  ; body row 1 col 1
        !byte $aa,$aa,$aa,$aa,$aa,$0a,$00,$a0  ; body row 1 col 2
        !byte $0a,$8a,$80,$a0,$80,$04,$85,$15  ; body row 1 col 3
        !byte $85,$15,$05,$05,$01,$01,$41,$42  ; body row 1 col 4
        !byte $54,$56,$59,$66,$5a,$6a,$aa,$aa  ; body row 1 col 5
        !byte $81,$02,$14,$14,$15,$16,$09,$46  ; body row 2 col 0
        !byte $aa,$aa,$aa,$2a,$2a,$40,$a1,$a2  ; body row 2 col 1
        !byte $a8,$aa,$aa,$a0,$00,$00,$9a,$6a  ; body row 2 col 2
        !byte $15,$16,$59,$66,$5a,$2a,$2a,$2a  ; body row 2 col 3
        !byte $92,$62,$a2,$a8,$a0,$a0,$a0,$a2  ; body row 2 col 4
        !byte $aa,$aa,$aa,$aa,$a0,$00,$90,$62  ; body row 2 col 5
        !byte $8a,$8a,$aa,$a2,$a2,$a2,$a0,$80  ; body row 3 col 0
        !byte $a1,$a2,$a2,$a2,$a8,$a8,$a8,$00  ; body row 3 col 1
        !byte $aa,$aa,$aa,$aa,$aa,$aa,$a8,$28  ; body row 3 col 2
        !byte $2a,$80,$05,$16,$19,$56,$5a,$6a  ; body row 3 col 3
        !byte $89,$26,$0a,$4a,$8a,$8a,$82,$a2  ; body row 3 col 4
        !byte $a1,$a2,$a2,$a2,$a2,$82,$82,$82  ; body row 3 col 5
        !byte $05,$16,$59,$66,$5a,$6a,$69,$14  ; cflat row 0 col 0
        !byte $80,$60,$a1,$a1,$a1,$56,$05,$00  ; cflat row 0 col 1
        !byte $01,$52,$52,$60,$aa,$a9,$a4,$50  ; cflat row 0 col 2
        !byte $aa,$aa,$aa,$aa,$aa,$aa,$6a,$15  ; cflat row 0 col 3
        !byte $a2,$a0,$a0,$a0,$aa,$a5,$50,$00  ; cflat row 0 col 4
        !byte $82,$80,$00,$01,$81,$51,$1a,$05  ; cflat row 0 col 5
        !byte $2a,$2a,$88,$80,$81,$85,$65,$14  ; cflat row 1 col 0
        !byte $8a,$2a,$2a,$0a,$60,$56,$05,$00  ; cflat row 1 col 1
        !byte $aa,$aa,$aa,$aa,$aa,$09,$a4,$50  ; cflat row 1 col 2
        !byte $0a,$8a,$80,$a0,$80,$84,$65,$15  ; cflat row 1 col 3
        !byte $85,$15,$05,$05,$09,$a5,$50,$00  ; cflat row 1 col 4
        !byte $54,$56,$59,$66,$5a,$6a,$1a,$05  ; cflat row 1 col 5
        !byte $81,$02,$14,$14,$15,$96,$69,$14  ; cflat row 2 col 0
        !byte $aa,$aa,$aa,$2a,$aa,$5a,$05,$00  ; cflat row 2 col 1
        !byte $a8,$aa,$aa,$a0,$02,$09,$94,$50  ; cflat row 2 col 2
        !byte $15,$16,$59,$66,$5a,$aa,$6a,$15  ; cflat row 2 col 3
        !byte $92,$62,$a2,$a8,$aa,$a5,$50,$00  ; cflat row 2 col 4
        !byte $aa,$aa,$aa,$aa,$a0,$60,$1a,$05  ; cflat row 2 col 5
        !byte $8a,$8a,$aa,$a2,$a2,$a2,$69,$14  ; cflat row 3 col 0
        !byte $a1,$a2,$a2,$a2,$a8,$5a,$05,$00  ; cflat row 3 col 1
        !byte $aa,$aa,$aa,$aa,$aa,$a9,$a4,$50  ; cflat row 3 col 2
        !byte $2a,$80,$05,$16,$19,$56,$5a,$15  ; cflat row 3 col 3
        !byte $89,$26,$0a,$4a,$8a,$a5,$50,$00  ; cflat row 3 col 4
        !byte $a1,$a2,$a2,$a2,$a2,$62,$1a,$05  ; cflat row 3 col 5
        !byte $45,$16,$19,$16,$0a,$06,$01,$00  ; cdown row 0 col 0
        !byte $20,$10,$01,$09,$05,$02,$01,$00  ; cdown row 0 col 1
        !byte $81,$52,$12,$18,$06,$01,$00,$00  ; cdown row 0 col 2
        !byte $6a,$2a,$2a,$1a,$0a,$06,$02,$01  ; cdown row 0 col 3
        !byte $62,$20,$18,$04,$02,$01,$00,$00  ; cdown row 0 col 4
        !byte $02,$20,$10,$01,$09,$05,$02,$01  ; cdown row 0 col 5
        !byte $6a,$2a,$28,$10,$09,$05,$01,$00  ; cdown row 1 col 0
        !byte $2a,$1a,$0a,$0a,$04,$02,$01,$00  ; cdown row 1 col 1
        !byte $aa,$6a,$2a,$1a,$06,$01,$00,$00  ; cdown row 1 col 2
        !byte $4a,$0a,$20,$10,$08,$04,$01,$01  ; cdown row 1 col 3
        !byte $45,$15,$15,$05,$01,$01,$00,$00  ; cdown row 1 col 4
        !byte $14,$16,$19,$06,$0a,$06,$02,$01  ; cdown row 1 col 5
        !byte $41,$02,$14,$14,$05,$06,$01,$00  ; cdown row 2 col 0
        !byte $2a,$1a,$0a,$0a,$06,$02,$01,$00  ; cdown row 2 col 1
        !byte $a8,$6a,$2a,$18,$06,$01,$00,$00  ; cdown row 2 col 2
        !byte $55,$16,$19,$16,$0a,$06,$02,$01  ; cdown row 2 col 3
        !byte $52,$22,$1a,$04,$02,$01,$00,$00  ; cdown row 2 col 4
        !byte $2a,$2a,$1a,$0a,$08,$04,$02,$01  ; cdown row 2 col 5
        !byte $4a,$0a,$2a,$12,$0a,$06,$01,$00  ; cdown row 3 col 0
        !byte $21,$12,$02,$0a,$04,$02,$01,$00  ; cdown row 3 col 1
        !byte $aa,$6a,$2a,$1a,$06,$01,$00,$00  ; cdown row 3 col 2
        !byte $6a,$00,$25,$16,$09,$06,$02,$01  ; cdown row 3 col 3
        !byte $49,$26,$1a,$06,$02,$01,$00,$00  ; cdown row 3 col 4
        !byte $21,$22,$12,$02,$0a,$06,$02,$01  ; cdown row 3 col 5
        !byte $05,$14,$58,$64,$50,$50,$40,$00  ; cup row 0 col 0
        !byte $81,$68,$a4,$90,$80,$40,$00,$00  ; cup row 0 col 1
        !byte $00,$58,$54,$60,$a0,$90,$80,$40  ; cup row 0 col 2
        !byte $aa,$a9,$a8,$a4,$a0,$90,$40,$00  ; cup row 0 col 3
        !byte $a8,$a4,$a0,$a0,$90,$80,$40,$00  ; cup row 0 col 4
        !byte $82,$81,$08,$24,$90,$40,$00,$00  ; cup row 0 col 5
        !byte $29,$28,$88,$84,$a0,$90,$40,$00  ; cup row 1 col 0
        !byte $89,$28,$24,$10,$40,$40,$00,$00  ; cup row 1 col 1
        !byte $a8,$a8,$a4,$a0,$a0,$10,$80,$40  ; cup row 1 col 2
        !byte $0a,$89,$88,$a4,$a0,$90,$40,$00  ; cup row 1 col 3
        !byte $84,$14,$00,$20,$10,$80,$40,$00  ; cup row 1 col 4
        !byte $56,$55,$58,$64,$50,$40,$00,$00  ; cup row 1 col 5
        !byte $81,$00,$14,$14,$10,$90,$40,$00  ; cup row 2 col 0
        !byte $a9,$a8,$a4,$10,$80,$40,$00,$00  ; cup row 2 col 1
        !byte $a8,$a8,$a4,$a0,$20,$10,$80,$40  ; cup row 2 col 2
        !byte $15,$15,$58,$64,$50,$90,$40,$00  ; cup row 2 col 3
        !byte $98,$64,$a0,$a0,$90,$80,$40,$00  ; cup row 2 col 4
        !byte $aa,$a9,$a8,$a4,$90,$40,$00,$00  ; cup row 2 col 5
        !byte $89,$88,$a8,$a4,$a0,$90,$40,$00  ; cup row 3 col 0
        !byte $a1,$a8,$a4,$90,$80,$40,$00,$00  ; cup row 3 col 1
        !byte $a8,$a8,$a4,$a0,$a0,$90,$80,$40  ; cup row 3 col 2
        !byte $2a,$81,$04,$14,$10,$50,$40,$00  ; cup row 3 col 3
        !byte $88,$24,$00,$60,$90,$80,$40,$00  ; cup row 3 col 4
        !byte $a1,$a1,$a8,$a4,$90,$40,$00,$00  ; cup row 3 col 5
        !byte $14,$55,$59,$66,$5a,$6a,$aa,$aa  ; fflat row 0 col 0
        !byte $00,$05,$59,$a1,$a1,$86,$89,$86  ; fflat row 0 col 1
        !byte $50,$54,$59,$62,$a8,$a8,$aa,$aa  ; fflat row 0 col 2
        !byte $15,$6a,$aa,$aa,$aa,$aa,$2a,$2a  ; fflat row 0 col 3
        !byte $00,$50,$a5,$aa,$a8,$a0,$80,$01  ; fflat row 0 col 4
        !byte $05,$1a,$60,$81,$01,$51,$50,$54  ; fflat row 0 col 5
        !byte $14,$69,$8a,$80,$81,$85,$85,$85  ; fflat row 1 col 0
        !byte $00,$05,$5a,$aa,$40,$54,$5a,$6a  ; fflat row 1 col 1
        !byte $50,$a4,$a9,$aa,$aa,$0a,$00,$a0  ; fflat row 1 col 2
        !byte $15,$6a,$80,$a0,$80,$04,$85,$15  ; fflat row 1 col 3
        !byte $00,$50,$a5,$05,$01,$01,$41,$42  ; fflat row 1 col 4
        !byte $05,$16,$59,$66,$5a,$6a,$aa,$aa  ; fflat row 1 col 5
        !byte $14,$69,$96,$14,$15,$16,$09,$46  ; fflat row 2 col 0
        !byte $00,$05,$5a,$aa,$2a,$40,$a1,$a2  ; fflat row 2 col 1
        !byte $50,$a4,$a9,$a2,$00,$00,$9a,$6a  ; fflat row 2 col 2
        !byte $15,$56,$59,$66,$5a,$2a,$2a,$2a  ; fflat row 2 col 3
        !byte $00,$50,$a5,$aa,$a0,$a0,$a0,$a2  ; fflat row 2 col 4
        !byte $05,$1a,$6a,$aa,$a0,$00,$90,$62  ; fflat row 2 col 5
        !byte $14,$69,$aa,$a2,$a2,$a2,$a0,$80  ; fflat row 3 col 0
        !byte $00,$05,$5a,$a2,$a8,$a8,$a8,$00  ; fflat row 3 col 1
        !byte $50,$a4,$a9,$aa,$aa,$aa,$a8,$28  ; fflat row 3 col 2
        !byte $15,$6a,$85,$16,$19,$56,$5a,$6a  ; fflat row 3 col 3
        !byte $00,$50,$a5,$4a,$8a,$8a,$82,$a2  ; fflat row 3 col 4
        !byte $05,$1a,$62,$a2,$a2,$82,$82,$82  ; fflat row 3 col 5
        !byte $00,$01,$05,$06,$1a,$2a,$2a,$6a  ; fup row 0 col 0
        !byte $00,$01,$01,$05,$09,$06,$19,$26  ; fup row 0 col 1
        !byte $00,$00,$01,$06,$18,$28,$6a,$aa  ; fup row 0 col 2
        !byte $01,$02,$06,$0a,$1a,$2a,$2a,$6a  ; fup row 0 col 3
        !byte $00,$00,$01,$02,$04,$18,$20,$41  ; fup row 0 col 4
        !byte $01,$02,$04,$09,$01,$11,$10,$14  ; fup row 0 col 5
        !byte $00,$01,$06,$08,$11,$25,$05,$45  ; fup row 1 col 0
        !byte $00,$01,$02,$06,$08,$04,$1a,$2a  ; fup row 1 col 1
        !byte $00,$00,$01,$06,$1a,$2a,$40,$a0  ; fup row 1 col 2
        !byte $01,$02,$04,$08,$10,$24,$05,$55  ; fup row 1 col 3
        !byte $00,$00,$01,$01,$05,$19,$21,$42  ; fup row 1 col 4
        !byte $01,$02,$05,$06,$0a,$1a,$2a,$2a  ; fup row 1 col 5
        !byte $00,$01,$06,$04,$15,$16,$09,$46  ; fup row 2 col 0
        !byte $00,$01,$02,$06,$0a,$00,$11,$22  ; fup row 2 col 1
        !byte $00,$00,$01,$06,$18,$20,$5a,$6a  ; fup row 2 col 2
        !byte $01,$02,$05,$06,$1a,$2a,$2a,$6a  ; fup row 2 col 3
        !byte $00,$00,$01,$02,$04,$18,$20,$62  ; fup row 2 col 4
        !byte $01,$02,$06,$0a,$00,$10,$10,$22  ; fup row 2 col 5
        !byte $00,$01,$06,$0a,$12,$22,$20,$40  ; fup row 3 col 0
        !byte $00,$01,$02,$06,$08,$08,$18,$20  ; fup row 3 col 1
        !byte $00,$00,$01,$06,$1a,$2a,$68,$a8  ; fup row 3 col 2
        !byte $01,$02,$05,$06,$19,$16,$1a,$6a  ; fup row 3 col 3
        !byte $00,$00,$01,$02,$06,$1a,$22,$62  ; fup row 3 col 4
        !byte $01,$02,$06,$0a,$02,$12,$22,$02  ; fup row 3 col 5
        !byte $00,$40,$50,$60,$54,$68,$a8,$a9  ; fdown row 0 col 0
        !byte $00,$00,$40,$80,$90,$a4,$88,$85  ; fdown row 0 col 1
        !byte $40,$40,$50,$60,$a0,$a4,$a8,$a8  ; fdown row 0 col 2
        !byte $00,$40,$90,$a0,$a4,$a8,$29,$2a  ; fdown row 0 col 3
        !byte $00,$40,$80,$90,$a0,$a0,$84,$08  ; fdown row 0 col 4
        !byte $00,$00,$40,$90,$24,$58,$51,$56  ; fdown row 0 col 5
        !byte $00,$40,$90,$a0,$84,$84,$84,$85  ; fdown row 1 col 0
        !byte $00,$00,$40,$80,$50,$54,$58,$69  ; fdown row 1 col 1
        !byte $40,$80,$90,$a0,$a0,$04,$08,$a0  ; fdown row 1 col 2
        !byte $00,$40,$90,$a0,$84,$04,$85,$15  ; fdown row 1 col 3
        !byte $00,$40,$80,$10,$20,$00,$44,$48  ; fdown row 1 col 4
        !byte $00,$00,$40,$50,$54,$68,$a9,$aa  ; fdown row 1 col 5
        !byte $00,$40,$90,$10,$14,$14,$08,$45  ; fdown row 2 col 0
        !byte $00,$00,$40,$80,$10,$64,$a8,$a1  ; fdown row 2 col 1
        !byte $40,$80,$90,$a0,$00,$04,$98,$68  ; fdown row 2 col 2
        !byte $00,$40,$50,$60,$54,$28,$29,$2a  ; fdown row 2 col 3
        !byte $00,$40,$80,$90,$a0,$a0,$a4,$a8  ; fdown row 2 col 4
        !byte $00,$00,$40,$90,$a4,$08,$91,$62  ; fdown row 2 col 5
        !byte $00,$40,$90,$a0,$a4,$a8,$a0,$81  ; fdown row 3 col 0
        !byte $00,$00,$40,$80,$90,$a4,$a8,$01  ; fdown row 3 col 1
        !byte $40,$80,$90,$a0,$a0,$a4,$a8,$28  ; fdown row 3 col 2
        !byte $00,$40,$90,$10,$14,$54,$59,$6a  ; fdown row 3 col 3
        !byte $00,$40,$80,$50,$a0,$80,$84,$a8  ; fdown row 3 col 4
        !byte $00,$00,$40,$90,$a4,$88,$81,$82  ; fdown row 3 col 5
        !byte $16,$16,$16,$16,$16,$16,$16,$16  ; machine body L
        !byte $00,$55,$55,$00,$00,$55,$aa,$00  ; machine body V
        !byte $18,$18,$18,$18,$18,$18,$18,$18  ; machine body P
        !byte $3c,$3c,$3c,$00,$3c,$3c,$3c,$00  ; machine body G
        !byte $94,$94,$94,$94,$94,$94,$94,$94  ; machine body R
        !byte $16,$16,$05,$05,$01,$01,$01,$00  ; machine lower end L
        !byte $00,$55,$55,$aa,$aa,$55,$55,$00  ; machine lower end M
        !byte $18,$55,$55,$41,$7d,$55,$55,$00  ; machine lower end K
        !byte $94,$94,$50,$50,$40,$40,$40,$00  ; machine lower end R
        !byte $00,$01,$01,$01,$05,$05,$16,$16  ; machine upper end L
        !byte $00,$55,$55,$aa,$aa,$55,$55,$00  ; machine upper end M
        !byte $00,$55,$55,$7d,$41,$55,$55,$18  ; machine upper end K
        !byte $00,$40,$40,$40,$50,$50,$94,$94  ; machine upper end R
        !byte $0a,$0b,$2f,$2c,$ab,$bf,$ae,$bf  ; ceiling pod 0,0
        !byte $e2,$8f,$38,$e3,$fe,$bb,$ff,$ee  ; ceiling pod 0,1
        !byte $a0,$20,$b8,$c8,$ea,$fe,$ba,$fe  ; ceiling pod 0,2
        !byte $bf,$af,$2f,$2f,$0b,$0a,$02,$00  ; ceiling pod 1,0
        !byte $ff,$f5,$f5,$f5,$f5,$ff,$aa,$28  ; ceiling pod 1,1
        !byte $fe,$7a,$58,$58,$60,$a0,$80,$00  ; ceiling pod 1,2
        !byte $00,$02,$0a,$0b,$2f,$2f,$af,$bf  ; floor pod 0,0
        !byte $28,$aa,$ff,$f5,$f5,$f5,$f5,$ff  ; floor pod 0,1
        !byte $00,$80,$a0,$60,$58,$58,$7a,$fe  ; floor pod 0,2
        !byte $bf,$ae,$bf,$ab,$2c,$2f,$0b,$0a  ; floor pod 1,0
        !byte $ee,$ff,$bb,$fe,$e3,$38,$8f,$e2  ; floor pod 1,1
        !byte $fe,$ba,$fe,$ea,$c8,$b8,$20,$a0  ; floor pod 1,2
; --- state (written by the scroll interrupt unless noted) ---
trPos       !byte 0             ; position in tsData
trLen       !byte 1             ; columns left in this step
trOff       !byte 1             ; 1 = flatten out (main program)
trCTgt      !byte 0             ; heights the script wants
trFTgt      !byte 0
trCPrev     !byte 0             ; ceiling: height of the previous column,
trCCur      !byte 0             ; of this one,
trCNext     !byte 0             ; and of the next (they decide the edge tile)
trFPrev     !byte 0             ; floor: the same
trFCur      !byte 0
trFNext     !byte 0
trPhase     !byte 0             ; boulders repeat every 6 columns: 0-5
trFlag      !byte 0             ; MACH or PODS
trCol       !byte 10            ; column within such a step, 10 = none
trKCur      !byte 0             ; trKind of this column
trKNext     !byte 0             ; and of the next
trNewT      !byte 0             ; limits of the column waiting in the cache
trNewB      !byte 255
trHead      !byte 0             ; ring index of screen column 0
trClear     !byte TERR_OPEN     ; flat columns in a row, up to TERR_OPEN
trHd        !byte 0             ; this frame's trHead...
trOfs       !byte 0             ; ...and 24 + fine scroll (main program)
trStep      !byte TERR_STEP     ; how far terr_steer may move something
tcLo        !byte 0             ; scratch
tcT         !byte 0
tcB         !byte 0

; terr_tiles: copy the rock tiles into the character set (at boot).
terr_tiles
        ldx #0                  ; 8 blocks of 193 bytes at the same time
tt_lp   !for k, 0, 7 {
        lda rock_glyphs+k*ROCK_TILES,x
        sta CHARSET+TILE_ROCK*8+k*ROCK_TILES,x
        }
        inx                     ; next byte
        cpx #ROCK_TILES         ; all of them?
        bne tt_lp               ; no
        jsr cl_save             ; STAGE CLEAR borrows some title letters
        jmp tu_tiles            ; and the turrets (returns for us)

; terr_reset: open sky everywhere (from fill_front_from_map, interrupts off).
terr_reset
        ldx #63                 ; whole ring
tz_lp   lda #0                  ; no ceiling
        sta trTop,x             ; limit
        lda #255                ; no floor
        sta trBot,x             ; limit
        dex                     ; next column
        bpl tz_lp               ; all 64
        sta trNewB              ; A = 255: no floor waiting
        ldx #63                 ; whole ring
        lda #0                  ; no turrets
tz_tu   sta trTur,x             ; anywhere
        dex                     ; next column
        bpl tz_tu               ; all 64
        sta tuOn                ; none
        sta tuOn+1              ; of the
        sta tuOn+2              ; four
        sta tuOn+3              ; is alive
        sta trTNext             ; or coming
        sta trNewTu             ; or waiting
        ldx #1                  ; one
        stx trLen               ; script starts with its first step
        stx trOff               ; and stays off until terr_stage
        dex                     ; zero
        stx trNewT              ; no ceiling waiting
        stx trHead              ; column 0 = entry 0
        stx trCCur              ; all heights 0
        stx trCNext             ; ceiling
        stx trFCur              ; floor
        stx trFNext             ; floor
        stx trKNext             ; nothing special
        lda #10                 ; no machine or pod
        sta trCol               ; being built
        lda #TERR_OPEN          ; all columns are flat
        sta trClear             ; nothing to hit
terr_colors
        lda lvRockHi,x          ; X = stage column: light edge
        sta BGCOL1              ; bit pair 01
        lda lvRockLo,x          ; dark body
        sta BGCOL2              ; bit pair 10
        rts                     ; done

; terr_stage: start the script of this stage (from stage_begin; the screen is
; clear then). trOff goes last: the interrupt may come at any point.
terr_stage
        ldx level               ; difficulty column
        lda tsStart,x           ; its script
        sta trPos               ; from the beginning
        lda #1                  ; read the first step
        sta trLen               ; at the next column
        jsr terr_colors         ; rock colors of this stage
        lda #0                  ; not off
        sta trOff               ; go
        rts                     ; done

; terr_title: rocks along the bottom of the title screen (from enter_title, the
; playfield is freshly built; colors are those of stage 1).
terr_title
        lda #tsTitle-tsData     ; its own script
        sta trPos               ; from the beginning
        lda #1                  ; read the first step
        sta trLen               ; at the next column
        lda #0                  ; not off
        sta trOff               ; go
        rts                     ; done

; terr_waves: a formation has been sent. Near the end of the stage the terrain
; levels out, so that the sky is open when the boss comes.
terr_waves
        lda #TERR_LAST          ; limit
        cmp wavesLeft           ; that few left?
        bcc tw_ret              ; no
        lda #1                  ; yes
        sta trOff               ; level out
tw_ret  rts                     ; done

; ---------------------------------------------------------------------
; terr_visible: from advance_map (interrupt), just after the buffer flip: the
; column from the cache is now screen column 39.
; ---------------------------------------------------------------------
terr_visible
        ldx trHead              ; ring moves on
        inx                     ; by one column
        txa                     ; index
        and #63                 ; wrap
        sta trHead              ; new column 0
        clc                     ; clear carry for add
        adc #39                 ; right edge
        and #63                 ; wrap
        tax                     ; index
        lda trNewT              ; its ceiling
        sta trTop,x             ; store
        lda trNewB              ; its floor
        sta trBot,x             ; store
        jsr tu_visible          ; a turret in it?
        lda trNewB              ; floor again
        eor #255                ; 0 = no floor
        ora trNewT              ; 0 = no ceiling either
        beq tv_flat             ; flat column
        lda #0                  ; rock:
        sta trClear             ; start counting again
        rts                     ; done
tv_flat lda trClear             ; flat columns in a row
        cmp #TERR_OPEN          ; full screen already?
        bcs tv_ret              ; yes
        inc trClear             ; one more
tv_ret  rts                     ; done

; ---------------------------------------------------------------------
; terr_column: next column. The stars are already in map_rightcol_cache;
; put the rock over them and work out the limits (interrupt).
; ---------------------------------------------------------------------
terr_column
        jsr tk_main             ; the rock
        jmp tu_column           ; and a turret on it (returns for us)
tk_main
        lda trCCur              ; heights move up one place
        sta trCPrev             ; previous ceiling
        lda trCNext             ; next
        sta trCCur              ; becomes current
        lda trFCur              ; same for the floor
        sta trFPrev             ; previous floor
        lda trFNext             ; next
        sta trFCur              ; becomes current
        lda trKNext             ; what stands there
        sta trKCur              ; moves up too
        lda trTNext             ; the same for
        sta trTCur              ; the turrets
        lda #0                  ; assume none
        sta trTNext             ; in the next column
        ldx trPhase             ; next column of the boulders
        inx                     ; one further
        cpx #6                  ; past the last?
        bcc tk_ph               ; no
        ldx #0                  ; start again
tk_ph   stx trPhase             ; store
        ; --- what does the script want? ---
        lda trOff               ; switched off?
        beq tk_step             ; no
        lda trCol               ; machine or pod half built?
        cmp #10                 ; 10 = none
        bcc tk_step             ; finish it first
        lda #0                  ; flat
        sta trCTgt              ; no ceiling
        sta trFTgt              ; no floor
        beq tk_move             ; always
tk_step dec trLen               ; step finished?
        bne tk_move             ; no
        ldx trPos               ; next one
        lda tsData,x            ; columns
        bne tk_seg              ; 0 = jump
        lda tsData+1,x          ; where to
        tax                     ; go on there
        lda tsData,x            ; columns
tk_seg  sta trFlag              ; MACH, PODS or none
        ldy #10                 ; none:
        cmp #TURR               ; any flag set? (TURR is the lowest)
        bcc tk_sl               ; no
        ldy #0                  ; yes: from its first column
tk_sl   sty trCol               ; store
        and #31                 ; without the flags
        sta trLen               ; how long
        lda tsData+1,x          ; heights
        and #15                 ; low half
        sta trFTgt              ; floor
        lda tsData+1,x          ; again
        lsr                     ; high half
        lsr                     ; down
        lsr                     ; four
        lsr                     ; bits
        sta trCTgt              ; ceiling
        inx                     ; past
        inx                     ; this step
        stx trPos               ; for next time
        ; --- one row toward it ---
tk_move ldy trCol               ; machine or pod?
        lda #0                  ; rock
        cpy #10                 ; 10 = none
        bcs tk_k                ; none
        inc trCol               ; next column of it
        lda trFlag              ; turrets in this step?
        and #TURR               ; flag
        beq tk_nt               ; no
        lda trTurr,y            ; one in this column?
        sta trTNext             ; for the next column
tk_nt   lda trKind,y            ; machine part
        bit trFlag              ; which one is it?
        bmi tk_k                ; machine
        lda trKind+10,y         ; pod part
        bvs tk_k                ; pod
        lda #0                  ; neither: plain rock
tk_k    sta trKNext             ; for the next column
        ldx trCCur              ; ceiling now
        cpx trCTgt              ; compare
        beq tk_c                ; there
        bcs tk_cm               ; too thick
        inx                     ; one more row
        bcc tk_c                ; always
tk_cm   dex                     ; one less
tk_c    stx trCNext             ; next column's ceiling
        ldx trFCur              ; floor now
        cpx trFTgt              ; compare
        beq tk_f                ; there
        bcs tk_fm               ; too high
        inx                     ; one more row
        bcc tk_f                ; always
tk_fm   dex                     ; one less
tk_f    stx trFNext             ; next column's floor
        ; --- ceiling: rows 2 .. height+1 ---
        ldx trCCur              ; height
        inx                     ; last row
        ldy trKCur              ; what stands here
        lda mcBody,y            ; machine?
        beq tk_cr               ; no
        bne tk_cmx              ; yes
tk_cml  sta map_rightcol_cache,x; its body
        dex                     ; row above
tk_cmx  cpx #2                  ; row 2 is the top
        bcs tk_cml              ; until there
        ldx trCCur              ; height
        beq tk_cno              ; no ceiling
        lda mcLow,y             ; its lower end
        sta map_rightcol_cache+1,x; on the last row
        jmp tk_ceil             ; only the limit is missing
tk_cl   lda rowTile,x           ; boulders of this row
        clc                     ; clear carry for add
        adc trPhase             ; and column
        sta map_rightcol_cache,x; into the column
        dex                     ; row above
tk_cr   cpx #2                  ; row 2 is the top
        bcs tk_cl               ; until there
        ldx trCCur              ; height
        ldy #ROCK_CDOWN         ; getting thicker?
        lda trCNext             ; next column
        cmp trCCur              ; compare
        beq tk_cp               ; same
        bcs tk_cs               ; yes: slope
tk_cp   ldy #ROCK_CUP           ; coming down from a thicker one?
        lda trCCur              ; this one
        cmp trCPrev             ; previous
        bcc tk_cs               ; yes: slope
        txa                     ; flat: any rock at all?
        beq tk_ct               ; no: A = 0 = no limit
        lda rowTile+1,x         ; last solid row
        clc                     ; clear carry for add
        adc trPhase             ; its boulders
        adc #ROCK_CFLAT         ; with the lower edge
        sta map_rightcol_cache+1,x; store
        lda trKCur              ; pod?
        cmp #9                  ; parts 9-11
        bcc tk_ceil             ; no
        cpx #2                  ; room for it?
        bcc tk_ceil             ; no
        adc #TILE_PODC-10       ; upper tile (carry is set)
        sta map_rightcol_cache,x; row above the edge
        adc #3                  ; lower tile
        sta map_rightcol_cache+1,x; edge
tk_ceil txa                     ; height
        asl                     ; times 8
        asl                     ; lines
        asl                     ; per row
        adc #TERR_TOP           ; (carry is clear: height < 32)
        bne tk_ct               ; always
tk_cs   tya                     ; slope
        clc                     ; clear carry for add
        adc rowTile+2,x         ; on the row below the solid ones
        adc trPhase             ; its boulders
        sta map_rightcol_cache+2,x; store
        txa                     ; height
        asl                     ; times 8
        asl                     ; lines
        asl                     ; per row
        adc #TERR_TOP+4         ; the slope counts as half a row
        bne tk_ct               ; always
tk_cno  lda #0                  ; no limit
tk_ct   sta trNewT              ; first free line
        ; --- floor: rows 23-height .. 22 ---
tk_floor
        lda #23                 ; row below the last
        sec                     ; set carry for subtract
        sbc trFCur              ; first solid row
        tax                     ; index
        sta tkCnt               ; keep
        ldy trKCur              ; what stands here
        lda mcBody,y            ; machine?
        beq tk_fr               ; no
        bne tk_fmx              ; yes
tk_fml  sta map_rightcol_cache,x; its body
        inx                     ; row below
tk_fmx  cpx #23                 ; row 22 is the last
        bcc tk_fml              ; until there
        ldx tkCnt               ; first solid row
        cpx #23                 ; no floor?
        bcs tk_fnone            ; no limit
        lda mcUp,y              ; its upper end
        sta map_rightcol_cache,x; on the first row
        jmp tk_flim             ; only the limit is missing
tk_fl   lda rowTile,x           ; boulders of this row
        adc trPhase             ; and column (carry is clear)
        sta map_rightcol_cache,x; into the column
        inx                     ; row below
tk_fr   cpx #23                 ; row 22 is the last
        bcc tk_fl               ; until there
        ldx tkCnt               ; first solid row
        ldy #ROCK_FUP           ; rising?
        lda trFNext             ; next column
        cmp trFCur              ; compare
        beq tk_fp               ; same
        bcs tk_fs               ; yes: slope
tk_fp   ldy #ROCK_FDOWN         ; coming down from a higher one?
        lda trFCur              ; this one
        cmp trFPrev             ; previous
        bcc tk_fs               ; yes: slope
        tay                     ; flat: any rock at all?
        beq tk_fnone            ; no
        lda rowTile,x           ; first solid row
        clc                     ; clear carry for add
        adc trPhase             ; its boulders
        adc #ROCK_FFLAT         ; with the upper edge
        sta map_rightcol_cache,x; store
        lda trKCur              ; pod?
        cmp #9                  ; parts 9-11
        bcc tk_flim             ; no
        cpy #3                  ; room above the yellow row?
        bcc tk_flim             ; no
        adc #TILE_PODF-10       ; upper tile (carry is set)
        sta map_rightcol_cache,x; edge
        adc #3                  ; lower tile
        sta map_rightcol_cache+1,x; row below the edge
tk_flim lda trFCur              ; height
        asl                     ; times 8
        asl                     ; lines
        asl                     ; per row
        eor #255                ; negative
        sec                     ; (two's complement)
        adc #TERR_BOT           ; up from the bottom
        sta trNewB              ; first solid line
        rts                     ; done
tk_fs   tya                     ; slope
        clc                     ; clear carry for add
        adc rowTile-1,x         ; on the row above the solid ones
        adc trPhase             ; its boulders
        sta map_rightcol_cache-1,x; store
        lda trFCur              ; height
        asl                     ; times 8
        asl                     ; lines
        asl                     ; per row
        eor #255                ; negative
        sec                     ; (two's complement)
        adc #TERR_BOT-4         ; the slope counts as half a row
        sta trNewB              ; first solid line
        rts                     ; done
tk_fnone
        lda #255                ; no floor
        sta trNewB              ; no limit
        rts                     ; done
tkCnt       !byte 0             ; scratch: first solid row of the floor

; ---------------------------------------------------------------------
; terr_frame: once per frame, before anything asks tr_at: take scroll position
; and ring start together, so the interrupt can't change one in between.
; ---------------------------------------------------------------------
terr_frame
        sei                     ; no interrupt here
        lda trHead              ; ring start
        sta trHd                ; keep
        lda fine_x              ; fine scroll
        cli                     ; go on
        clc                     ; clear carry for add
        adc #24                 ; sprite X of the left screen edge
        sta trOfs               ; keep
        rts                     ; done

; tr_at: A = sprite X low, Y = X high -> Y = ring index of that column.
; Keeps X.
tr_at   sec                     ; set carry for subtract
        sbc trOfs               ; from the left edge
        sta tcLo                ; low byte
        tya                     ; high byte
        sbc #0                  ; borrow
        bmi ta_left             ; left of the screen
        lsr                     ; bit 8 into carry
        lda tcLo                ; low byte
        ror                     ; divide
        lsr                     ; by
        lsr                     ; eight
        cmp #40                 ; right of the screen?
        bcc ta_ok               ; no
        lda #39                 ; last column
        bne ta_ok               ; always
ta_left lda #0                  ; first column
ta_ok   clc                     ; clear carry for add
        adc trHd                ; ring start
        and #63                 ; wrap
        tay                     ; index
        rts                     ; done

; terr_hits: does the ship or a bullet touch rock? The ship is tested at its
; tail (10 lines high) and near the nose (3 lines).
terr_hits
        lda trClear             ; any rock on screen?
        cmp #TERR_OPEN          ; all flat?
        bcc th_go               ; no
        rts                     ; nothing to hit
th_go
        lda playerState         ; ship alive?
        bne th_shots            ; no, or can't be hit
        lda player_x_hi         ; X high
        sta tcT                 ; borrow a scratch byte
        lda player_x            ; X low
        clc                     ; clear carry for add
        adc #2                  ; tail
        bcc th_t1               ; no carry
        inc tcT                 ; carry
th_t1   ldy tcT                 ; X high
        jsr tr_at               ; column
        lda player_y            ; ship
        clc                     ; clear carry for add
        adc #7                  ; upper wing
        cmp trTop,y             ; in the ceiling?
        bcc th_crash            ; yes
        adc #7                  ; lower wing: +8 with carry
        cmp trBot,y             ; in the floor?
        bcs th_crash            ; yes
        lda player_x_hi         ; X high
        sta tcT                 ; again
        lda player_x            ; X low
        clc                     ; clear carry for add
        adc #20                 ; nose
        bcc th_n1               ; no carry
        inc tcT                 ; carry
th_n1   ldy tcT                 ; X high
        jsr tr_at               ; column
        lda player_y            ; ship
        clc                     ; clear carry for add
        adc #9                  ; top of the nose
        cmp trTop,y             ; in the ceiling?
        bcc th_crash            ; yes
        adc #1                  ; bottom of it: +2 with carry
        cmp trBot,y             ; in the floor?
        bcc th_shots            ; no: fine
th_crash
        jsr player_hit          ; shield or ship
        ; --- all bullets, yours and theirs: slots 14..11 and 5..0 ---
th_shots
        ldx #14                 ; last enemy bullet
th_lp   lda vsActive,x          ; live?
        beq th_next             ; no
        ldy vsXhi,x             ; X high
        lda vsXlo,x             ; X low
        clc                     ; clear carry for add
        adc #12                 ; middle of the sprite
        bcc th_x                ; no carry
        iny                     ; carry
th_x    jsr tr_at               ; column
        lda vsY,x               ; Y
        clc                     ; clear carry for add
        adc #11                 ; middle of the sprite
        cmp trTop,y             ; in the ceiling?
        bcc th_top              ; yes
        cmp trBot,y             ; in the floor?
        bcc th_next             ; no
        lda #2                  ; floor
        bne th_side             ; always
th_top  lda #1                  ; ceiling
th_side cpx #6                  ; one of your shots?
        bcs th_gone             ; no
        jsr tu_hit              ; did it hit a turret?
th_gone jsr ue_despawn          ; it ends here
th_next dex                     ; next slot
        bmi th_ret              ; all done
        cpx #10                 ; enemies are next?
        bne th_lp               ; no
        ldx #5                  ; skip them
        bne th_lp               ; always
th_ret  rts                     ; done

; ---------------------------------------------------------------------
; terr_steer: keep sprite X (enemy or pickup) out of the rock: move it up or
; down by at most trStep. Looks a little ahead of it. terr_fit: at once, for
; things that appear. Both keep X.
; ---------------------------------------------------------------------
terr_fit
        lda #255                ; any distance
        sta trStep              ; allowed
        jsr ts_all              ; move it
        lda #TERR_STEP          ; normal speed
        sta trStep              ; again
        rts                     ; done
terr_steer
        txa                     ; half of them in each frame:
        eor trOfs               ; slot and scroll position
        lsr                     ; both odd or both even?
        bcc ts_no               ; not this time
ts_all  lda trClear             ; any rock on screen?
        cmp #TERR_OPEN          ; all flat?
        bcs ts_no               ; no rock
        lda vsActive,x          ; in use?
        beq ts_no               ; no
        lda vsState,x           ; exploding?
        beq ts_go1              ; no
ts_no   rts                     ; leave it
ts_go1
        ldy vsXhi,x             ; X high
        lda vsXlo,x             ; X low
        sec                     ; set carry for subtract
        sbc #8                  ; one column ahead
        bcs ts_x                ; no borrow
        dey                     ; borrow
ts_x    jsr tr_at               ; column
        lda trTop,y             ; its ceiling
        sta tcT                 ; keep
        lda trBot,y             ; its floor
        sta tcB                 ; keep
        ldy vsXhi,x             ; X high
        lda vsXlo,x             ; X low
        clc                     ; clear carry for add
        adc #20                 ; rear end
        bcc ts_x2               ; no carry
        iny                     ; carry
ts_x2   jsr tr_at               ; column
        lda trTop,y             ; ceiling there
        cmp tcT                 ; lower?
        bcc ts_b                ; no
        sta tcT                 ; the lower one counts
ts_b    lda trBot,y             ; floor there
        cmp tcB                 ; higher?
        bcs ts_c                ; no
        sta tcB                 ; the higher one counts
ts_c    lda vsY,x               ; Y
        clc                     ; clear carry for add
        adc #3                  ; top of the drawing, less one
        sta tcLo                ; keep
        lda tcT                 ; ceiling
        sec                     ; set carry for subtract
        sbc tcLo                ; how far inside?
        bcc ts_low              ; not at all
        beq ts_low              ; just clear
        cmp trStep              ; more than one step?
        bcc ts_dn               ; no
        lda trStep              ; one step
ts_dn   sta tcLo                ; distance
        lda #1                  ; zigzag: go down from here
        bne ts_go               ; always
ts_low  lda vsY,x               ; Y
        clc                     ; clear carry for add
        adc #17                 ; bottom of the drawing
        bcs ts_ret2             ; past 255: only over open ground
        sec                     ; set carry for subtract
        sbc tcB                 ; how far inside?
        bcc ts_ret2             ; not at all
        beq ts_ret2             ; just clear
        cmp trStep              ; more than one step?
        bcc ts_up               ; no
        lda trStep              ; one step
ts_up   eor #255                ; negative
        clc                     ; (two's complement)
        adc #1                  ; upward
        sta tcLo                ; distance
        lda #255                ; zigzag: go up from here
ts_go   sta vsVY,x              ; direction (only zigzag uses it)
        lda vsY,x               ; Y
        clc                     ; clear carry for add
        adc tcLo                ; move
        sta vsY,x               ; store
        lda vsBaseY,x           ; center of a sine wave
        clc                     ; clear carry for add
        adc tcLo                ; moves along
        sta vsBaseY,x           ; store
ts_ret2 rts                     ; done

; terr_middle: put a new ship in the middle of the gap (player_respawn).
terr_middle
        lda trClear             ; any rock on screen?
        cmp #TERR_OPEN          ; all flat?
        bcs tm_ret              ; then the usual place is fine
        lda player_x            ; ship's column
        ldy player_x_hi         ; X high
        jsr tr_at               ; ring index
        lda trTop,y             ; ceiling
        bne tm_t                ; there is one
        lda #TERR_TOP           ; top of the playfield
tm_t    sta tcT                 ; keep
        lda trBot,y             ; floor
        cmp #TERR_BOT           ; is there one?
        bcc tm_b                ; yes
        lda #TERR_BOT           ; ground
tm_b    clc                     ; clear carry for add
        adc tcT                 ; sum of both
        ror                     ; half of it, with the carry
        sec                     ; set carry for subtract
        sbc #10                 ; the ship is drawn 10 lines below its Y
        sta player_y            ; there
tm_ret  rts                     ; done

; terr_box: clear the place of the score table if there is rock behind it.
terr_box
        lda trClear             ; any rock on screen?
        cmp #TERR_OPEN          ; all flat?
        bcs tm_ret              ; no: leave the stars alone
        lda #<(BUF_A+7*40+13)   ; row 7, column 13
        sta zp_dst              ; low byte
        lda #>(BUF_A+7*40+13)   ; high byte
        sta zp_dst+1            ; pointer is set
        ldx #13                 ; rows 7..19
tb_row  txa                     ; X counts down
        eor #255                ; negative
        sec                     ; (two's complement)
        adc #20                 ; row = 20 - X
        tay                     ; index
        lda floor_color_tbl,y   ; color of that row
        sta hsColor             ; for hs_put
        ldy #13                 ; 14 columns
tb_col  lda #0                  ; blank tile
        jsr hs_put              ; both buffers + color
        dey                     ; next cell
        bpl tb_col              ; until the row is done
        lda zp_dst              ; row address
        clc                     ; clear carry for add
        adc #40                 ; next row
        sta zp_dst              ; low byte
        bcc tb_nc               ; no carry
        inc zp_dst+1            ; into the high byte
tb_nc   dex                     ; next row
        bne tb_row              ; until all are blank
        rts                     ; done
; =====================================================================
;  THE SHIP: tilts when it climbs or dives, and its engine flame flickers
; =====================================================================
; ship_shape: pick the shape from the keys and the shield. Every frame while
; you fly it (player_update), and when it or the shield appears. Keeps X.
ship_shape
        ldy #0                  ; level
        lda keyrow4             ; I = up, K = down (0 = pressed)
        and #%00100010          ; only these two
        cmp #%00100000          ; up alone?
        bne shs_nu              ; no
        ldy #2                  ; climbing
shs_nu  cmp #%00000010          ; down alone?
        bne shs_nd              ; no
        ldy #4                  ; diving
shs_nd  lda pwShield            ; shield on?
        beq shs_set             ; no
        iny                     ; the shape with the shield
shs_set lda shipPtr,y           ; sprite block
        sta BUF_A+$3f8          ; sprite 0
        sta BUF_B+$3f8          ; in both buffers
; ship_flame: one frame of the engine flame (the title screen uses it too). Keeps X.
ship_flame
        inc shipTick            ; engine clock
        lda shipTick            ; it ticks once per frame
        and #3                  ; new flame every 4th frame
        bne shs_ret             ; not yet
        lda shipTick            ; clock
        lsr                     ; divide
        lsr                     ; by four
        and #3                  ; 4 flames
        tay                     ; index
        lda flameTop,y          ; upper half of the flame
        sta player_sprite+30    ; row 10, left edge,
        sta ship_shield+30      ; in all six shapes
        sta ship_up+30          ; climbing
        sta ship_up_s+30        ; with shield
        sta ship_down+30        ; diving
        sta ship_down_s+30      ; with shield
        lda flameLow,y          ; lower half
        sta player_sprite+33    ; row 11
        sta ship_shield+33      ; and again
        sta ship_up+33          ; climbing
        sta ship_up_s+33        ; with shield
        sta ship_down+33        ; diving
        sta ship_down_s+33      ; with shield
shs_ret rts                     ; done
shipPtr     !byte PLAYER_PTR,SHIELD_PTR,252,253,254,255 ; level, up, down; each without and with shield
flameTop    !byte $5e,$16,$56,$d6     ; 4 flames: short, ragged, long, long with red
flameLow    !byte $5e,$d6,$16,$56
shipTick    !byte 0

; ---------------------------------------------------------------------
;  The ship on the title screen. The logo needs all 8 sprites, so title_irq
;  turns sprite 0 (the letter A) into the ship once the beam is below the
;  logo, and title_ship turns it back before the next frame.
; ---------------------------------------------------------------------
TS_LINE     = 160               ; below the logo: its last line is LOGO_Y+16+42
TS_Y        = 180               ; middle of its path; it weaves 12 lines up and down,
                                ; above the rocks (their peaks are at line 211)
TS_FIRST    = 40                ; frames before it comes the first time
TS_PAUSE    = 136               ; and before the second: just when the logo is complete

; title_ship: from title_update, every frame (the beam is in the lower border).
title_ship
        lda #0                  ; sprite 0 is a letter again:
        sta SPMC                ; single color
        sta $d010               ; X below 256
        lda #255                ; all letters
        sta YXPAND              ; double height
        lda #7                  ; the ship's shared colors, not set before
        sta SPMC0               ; the first game: yellow
        lda #2                  ; and
        sta SPMC1               ; red
        lda logoPtrs            ; the A
        sta BUF_A+$3f8          ; in both
        sta BUF_B+$3f8          ; buffers
        lda tsOn                ; ship under way?
        bne tsh_fly             ; yes
        dec tsWait              ; time for it?
        bne tsh_ret             ; not yet
        lda #0                  ; behind the left border
        sta tsXlo               ; X low
        sta tsXhi               ; X high
        inc tsOn                ; go
tsh_fly lda tsXlo               ; X
        clc                     ; clear carry for add
        adc #2                  ; 2 pixels per frame
        sta tsXlo               ; store
        bcc tsh_x               ; no carry
        inc tsXhi               ; carry
tsh_x   lda tsXhi               ; past 255?
        beq tsh_y               ; no
        lda tsXlo               ; low byte
        cmp #<344               ; behind the right border?
        bcc tsh_y               ; no
        lda #TS_PAUSE           ; until the next time
        sta tsWait              ; store
        dec tsOn                ; gone
        rts                     ; done
tsh_y   inc tsPhase             ; along the wave
        lda tsPhase             ; position
        lsr                     ; 128 frames for a full wave
        and #63                 ; 64 steps
        tax                     ; index
        clc                     ; clear carry for add
        adc #12                 ; for the tilt: 8 parts of 8 steps
        and #63                 ; wrap
        lsr                     ; divide
        lsr                     ; by
        lsr                     ; eight
        tay                     ; index
        lda sineTable,x         ; -16 to 16
        cmp #$80                ; sign into carry
        ror                     ; half of it
        sta tsY                 ; keep
        cmp #$80                ; sign into carry
        ror                     ; a quarter
        clc                     ; clear carry for add
        adc tsY                 ; three quarters: -12 to 12
        clc                     ; clear carry for add
        adc #TS_Y               ; around the middle
        sta tsY                 ; store
        lda tsTilt,y            ; diving, level or climbing
        sta tsPtr               ; store
        jmp ship_flame          ; flicker (returns for us)
tsh_ret rts                     ; done

; title_irq: raster interrupt at TS_LINE, only while the ship is under way.
title_irq
        lda VICIRQ              ; acknowledge
        sta VICIRQ              ; the interrupt
        lda tsXlo               ; position
        sta VIC                 ; X low
        lda tsY                 ; line
        sta VIC+1               ; Y
        lda tsXhi               ; 0 or 1
        sta $d010               ; X high (the letters are below 256)
        lda #%00000001          ; sprite 0
        sta SPMC                ; multicolor
        lda #SHIP_COLOR_NORMAL  ; white hull
        sta SP0COL              ; its color
        lda #%11111110          ; not sprite 0
        sta YXPAND              ; normal height
        lda tsPtr               ; shape
        sta BUF_A+$3f8          ; in both
        sta BUF_B+$3f8          ; buffers
        jmp mux_done            ; next: scroll_irq at line 250

tsTilt      !byte 254,254,254,PLAYER_PTR,252,252,252,PLAYER_PTR ; down, level, up, level
tsOn        !byte 0             ; 1 = under way
tsWait      !byte TS_FIRST      ; frames until it comes
tsXlo       !byte 0             ; position
tsXhi       !byte 0
tsY         !byte TS_Y
tsPhase     !byte 0             ; position on the wave
tsPtr       !byte PLAYER_PTR    ; shape

; =====================================================================
;  TURRETS on the floor and the ceiling
;  They are part of the scrolling picture (2x2 characters on top of the rock),
;  so they cost no sprites. trTur marks their columns in the terrain ring, and
;  their 16 lines count as rock: shots end there, and that is how one gets hit.
;  Up to 4 are known at a time: tuOn 0 = free, 1 = alive, 2 = shot, still drawn.
; =====================================================================
TU_FIRST    = 30                ; frames before a new turret fires
TU_TIP      = 10                ; its barrel sticks out this far to the side

; tu_column: from terr_column (interrupt), after the rock: does a turret stand
; in this column? trTCur: 1, 2 = left and right half on the ceiling, 3, 4 = floor.
tu_column
        lda #0                  ; assume none
        sta trNewTu             ; for the ring
        ldy trTCur              ; one here?
        beq tc_ret              ; no
        cpy #3                  ; on the floor?
        bcs tc_floor            ; yes
        ldx trCCur              ; ceiling height
        beq tc_ret              ; no ceiling
        lda trKCur              ; plain rock?
        bne tc_c                ; no: machine or pod
        lda rowTile+1,x         ; its rough edge
        clc                     ; would leave a gap:
        adc trPhase             ; whole boulders
        sta map_rightcol_cache+1,x; instead
tc_c    lda tuTiles+8-1,y       ; foot
        sta map_rightcol_cache+2,x; below the rock
        lda tuTiles+10-1,y      ; barrel, pointing left
        sta map_rightcol_cache+3,x; below that
        inx                     ; upper row
        inx                     ; of the turret
        stx trNewRow            ; for tu_draw
        lda trNewT              ; the ceiling
        clc                     ; clear carry for add
        adc #16                 ; is lower here
        sta trNewT              ; store
        sty trNewTu             ; mark the column
tc_ret  rts                     ; done
tc_floor
        lda trFCur              ; floor height
        beq tc_ret              ; no floor
        lda #23                 ; row below the last
        sec                     ; set carry for subtract
        sbc trFCur              ; first solid row
        tax                     ; index
        lda trKCur              ; plain rock?
        bne tc_f                ; no: machine or pod
        lda rowTile,x           ; whole boulders
        clc                     ; clear carry for add
        adc trPhase             ; instead of
        sta map_rightcol_cache,x; the rough edge
tc_f    lda tuTiles+6-3,y       ; foot
        sta map_rightcol_cache-1,x; on the rock
        lda tuTiles-3,y         ; barrel, pointing left
        sta map_rightcol_cache-2,x; above that
        dex                     ; upper row
        dex                     ; of the turret
        stx trNewRow            ; for tu_draw
        lda trNewB              ; the floor
        sec                     ; set carry for subtract
        sbc #16                 ; is higher here
        sta trNewB              ; store
        sty trNewTu             ; mark the column
        rts                     ; done

; tu_visible: from terr_visible (interrupt): the cached column came on screen as
; ring entry X. The left half of a turret starts a new entry. Keeps X.
tu_visible
        lda trNewTu             ; a turret?
        sta trTur,x             ; mark the column
        lsr                     ; left halves are odd
        bcc tv2_ret             ; none, or the right half
        ldy tuNext              ; the oldest entry is long gone
        sta tuSide,y            ; 0 = ceiling, 1 = floor
        txa                     ; ring entry
        sta tuCol,y             ; keep
        lda trNewRow            ; upper row
        sta tuRow,y             ; keep
        lda #TU_FIRST           ; not at once
        sta tuTimer,y           ; first shot
        lda #0                  ; barrel to the left
        sta tuPose,y            ; wanted
        sta tuShown,y           ; and drawn
        lda #1                  ; alive
        sta tuOn,y              ; now
        iny                     ; next entry
        tya                     ; index
        and #3                  ; of 4
        sta tuNext              ; store
tv2_ret rts                     ; done

; tu_draw: from advance_map (interrupt), right after the flip: the new front
; buffer is complete and the back buffer will be copied from it, so changing the
; front is enough. Wipes a turret that was shot, or turns one barrel.
tu_draw ldx #3                  ; any shot?
td_find lda tuOn,x              ; state
        cmp #2                  ; 2 = shot
        beq td_wipe             ; yes
        dex                     ; next
        bpl td_find             ; all 4
        ldx tuTurn              ; one barrel per flip
        dex                     ; next in turn
        bpl td_turn             ; fine
        ldx #3                  ; start again
td_turn stx tuTurn              ; keep
        lda tuOn,x              ; alive?
        beq td_ret              ; no
        ldy tuPose,x            ; where should it point?
        tya                     ; compare
        cmp tuShown,x           ; with the picture
        beq td_ret              ; fine already
        sta tuShown,x           ; will be right
        asl                     ; 2 tiles each
        sta tdTile              ; first tile
        lda tuSide,x            ; ceiling?
        bne td_fl               ; no
        lda tdTile              ; ceiling barrels
        clc                     ; clear carry for add
        adc #10                 ; come later in the table
        sta tdTile              ; store
        lda tuRow,x             ; and hang
        clc                     ; clear carry for add
        adc #1                  ; in the lower row
        bne td_put              ; always
td_fl   lda tuRow,x             ; upper row
td_put  jsr td_addr             ; zp_fsrc = row, Y = column
        bcs td_ret              ; off the screen
        ldx tdTile              ; barrel
        lda tuTiles,x           ; left half
        sta (zp_fsrc),y         ; front buffer
        iny                     ; next column
        lda tuTiles+1,x         ; right half
        sta (zp_fsrc),y         ; front buffer
td_ret  rts                     ; done
td_wipe lda #0                  ; entry is free
        sta tuOn,x              ; now
        lda tuRow,x             ; lower row first
        clc                     ; clear carry for add
        adc #1                  ; one down
        jsr td_none             ; wipe it
        lda tuRow,x             ; upper row
td_none jsr td_addr             ; zp_fsrc = row, Y = column
        bcs td_ret              ; off the screen
        lda #0                  ; empty sky
        sta (zp_fsrc),y         ; left half
        iny                     ; next column
        sta (zp_fsrc),y         ; right half
        rts                     ; done

; td_addr: A = row, X = entry -> zp_fsrc, Y = screen column. C set = not
; completely on screen. Keeps X.
td_addr stx tdKeep              ; front_row_addr
        tax                     ; wants the row in X
        jsr front_row_addr      ; zp_fsrc = start of the row
        ldx tdKeep              ; entry
        lda tuCol,x             ; ring entry
        sec                     ; set carry for subtract
        sbc trHead              ; minus that of column 0
        and #63                 ; screen column
        tay                     ; for the caller
        cpy #39                 ; both halves visible?
        rts                     ; C clear = yes

; ---------------------------------------------------------------------
; turrets: every frame. Each one turns its barrel toward the player and fires
; every lvTurret frames, but never in a frame in which an enemy has aimed.
; ---------------------------------------------------------------------
turrets lda trClear             ; any rock on screen?
        cmp #TERR_OPEN          ; all flat?
        bcc tu_some             ; no
        rts                     ; then no turrets either
tu_some
        ldx #3                  ; all 4 entries
tu_lp   lda tuOn,x              ; state
        cmp #1                  ; alive?
        beq tu_live             ; yes
tu_skip jmp tu_next             ; no
tu_live jsr tu_place            ; tuXlo/hi = its left edge
        cpy #48                 ; past the left edge?
        bcc tu_on               ; no
        lda #0                  ; gone
        sta tuOn,x              ; free the entry
        beq tu_skip             ; always
tu_on   cpy #38                 ; completely visible?
        bcs tu_skip             ; not yet
        ; --- barrel: left, up or right? ---
        ldy #0                  ; left
        lda player_x            ; player
        sec                     ; set carry for subtract
        sbc tuXlo               ; minus turret
        sta tuTmp               ; low byte
        lda player_x_hi         ; high byte
        sbc tuXhi               ; with borrow
        bmi tu_near             ; to the left
        ldy #2                  ; right
        bne tu_pose             ; always
tu_near cmp #$ff                ; less than 256 away?
        bne tu_pose             ; no: left
        lda tuTmp               ; -1..-256
        cmp #256-28             ; almost above?
        bcc tu_pose             ; no: left
        iny                     ; up
tu_pose cpy #2                  ; right?
        bne tu_set              ; no
        lda player_x_hi         ; same page
        cmp tuXhi               ; as the turret?
        bne tu_set              ; no matter: right
        lda tuTmp               ; distance
        cmp #20                 ; almost above?
        bcs tu_set              ; no: right
        dey                     ; up
tu_set  tya                     ; pose
        sta tuPose,x            ; tu_draw does the rest
        ; --- fire? ---
        dec tuTimer,x           ; time?
        bne tu_next             ; not yet
        inc tuTimer,x           ; if it can't: again next frame
        lda aimBusy             ; somebody aimed already?
        bne tu_next             ; one per frame
        stx tuWho               ; keep the entry
        jsr eb_alloc            ; X = free bullet slot
        bcs tu_back             ; none
        jsr tu_shoot            ; bullet at the barrel, aimed
        bcs tu_back             ; player too close
        ldx tuWho               ; entry
        ldy level               ; difficulty column
        lda lvTurret,y          ; frames until
        sta tuTimer,x           ; its next shot
tu_back ldx tuWho               ; entry
tu_next dex                     ; next one
        bmi tu_ret              ; all 4 done
        jmp tu_lp               ; go on
tu_ret  rts                     ; done

; tu_place: X = entry -> tuXlo/hi = sprite X of its left edge, Y = screen column.
tu_place  lda tuCol,x           ; ring entry
        sec                     ; set carry for subtract
        sbc trHd                ; minus that of column 0
        and #63                 ; screen column
        tay                     ; for the caller
        asl                     ; times 8
        asl                     ; (at most 63*8 = 504)
        sta tuXlo               ; times 4 fits
        lda #0                  ; high byte
        asl tuXlo               ; times 8
        rol                     ; bit 8
        sta tuXhi               ; store
        lda tuXlo               ; plus
        clc                     ; clear carry for add
        adc trOfs               ; edge and fine scroll
        sta tuXlo               ; low byte
        bcc tp_ret              ; no carry
        inc tuXhi               ; carry
tp_ret  rts                     ; done

; tu_shoot: bullet X leaves the barrel of turret tuWho. C set = player too close.
tu_shoot
        ldy #6                  ; any sprite will do:
        jsr eb_spawn            ; the position follows
        ldy tuWho               ; entry
        lda tuPose,y            ; 0, 1, 2
        tay                     ; index
        lda tuXlo               ; left edge
        clc                     ; clear carry for add
        adc tuTipX,y            ; -14, -4 or 6: middle of a sprite at the tip
        sta vsXlo,x             ; X low
        lda tuXhi               ; high byte
        adc tuTipXh,y           ; with sign
        sta vsXhi,x             ; X high
        ldy tuWho               ; entry
        lda tuSide,y            ; ceiling?
        beq ts2_c               ; yes
        lda tuCol,y             ; ring entry
        tay                     ; index
        lda trBot,y             ; its top
        sec                     ; set carry for subtract
        sbc #15                 ; bullet 4 lines above it
        bne ts2_y               ; always
ts2_c   lda tuCol,y             ; ring entry
        tay                     ; index
        lda trTop,y             ; its lower end
        sec                     ; set carry for subtract
        sbc #7                  ; bullet 4 lines below it
ts2_y   sta vsY,x               ; Y
        jsr aim_dist            ; how far is the player?
        bcs ts2_no              ; too close
        jsr aim_go              ; at the player
        clc                     ; fired
        rts                     ; done
ts2_no  jsr ue_despawn          ; take it back
        sec                     ; not fired
        rts                     ; done

; tu_hit: from terr_hits: player shot X ended at ring entry Y, A = 1 at the
; ceiling, 2 at the floor. Is a turret there? Keeps X.
tu_hit  sta tuTmp               ; which side
        lda trTur,y             ; 1, 2 ceiling, 3, 4 floor
        beq tu_miss             ; no turret
        clc                     ; clear carry for add
        adc #1                  ; 1 or 2
        lsr                     ; is its side
        cmp tuTmp               ; the same?
        bne tu_miss             ; no
        lda trTur,y             ; right half?
        lsr                     ; they are even
        tya                     ; ring entry
        bcs th2_l               ; left half
        sbc #0                  ; one to the left (carry is clear)
        and #63                 ; wrap
th2_l   ldy #3                  ; whose is it?
th2_lp  cmp tuCol,y             ; this one?
        bne th2_n               ; no
        pha                     ; ring entry
        lda tuOn,y              ; alive?
        cmp #1                  ; 1 = yes
        beq th2_hit             ; got it
        pla                     ; an old entry
th2_n   dey                     ; next
        bpl th2_lp              ; all 4
tu_miss rts                     ; done
th2_hit pla                     ; ring entry
        pha                     ; keep it
        sec                     ; set carry for subtract
        sbc trHd                ; minus that of column 0
        and #63                 ; screen column
        cmp #38                 ; right half on screen as well?
        bcc th2_ok              ; yes
        pla                     ; no: it can't be hit yet
        rts                     ; done
th2_ok  lda #2                  ; tu_draw wipes it at the next flip
        sta tuOn,y              ; shot
        pla                     ; ring entry
        stx tuShot              ; keep the shot
        sty tuWho               ; and the turret
        ; --- the rock is back to its own height ---
        tay                     ; left half
        jsr tu_level            ; restore it
        iny                     ; right half
        tya                     ; wrap
        and #63                 ; around
        tay                     ; the ring
        jsr tu_level            ; restore it
        ; --- explosion, in an enemy slot if one is free ---
        ldx tuWho               ; entry
        jsr tu_place            ; tuXlo/hi
        ldy tuCol,x             ; its column
        lda trTop,y             ; ceiling:
        sec                     ; set carry for subtract
        sbc #2                  ; middle of the turret
        sta tuTmp               ; Y
        lda tuSide,x            ; ceiling?
        beq th2_y               ; yes
        lda trBot,y             ; floor:
        sec                     ; set carry for subtract
        sbc #20                 ; middle of the turret
        sta tuTmp               ; Y
th2_y   ldx #10                 ; enemy slots
th2_f   lda vsActive,x          ; free?
        beq th2_x               ; yes
        dex                     ; next
        cpx #6                  ; past the last?
        bcs th2_f               ; no
        bcc th2_pts             ; none free: only the noise
th2_x   lda tuXlo               ; X
        sec                     ; set carry for subtract
        sbc #4                  ; a sprite is 24 wide, the turret 16
        sta vsXlo,x             ; low byte
        lda tuXhi               ; high byte
        sbc #0                  ; borrow
        sta vsXhi,x             ; store
        lda tuTmp               ; Y
        sta vsY,x               ; store
        lda #1                  ; it explodes
        sta vsState,x           ; at once
        sta vsActive,x          ; on screen
        lda #EXPLODE_FRAMES     ; this long
        sta vsExplodeTimer,x    ; timer
        lda #EXPLODE_COLOR      ; white
        sta vsColor,x           ; color
        lda #SPR_EXP            ; first shape
        sta vsPtr,x             ; pointer
th2_pts jsr sfx_explosion       ; noise
        jsr ck_count            ; counts for the combo
        lda #TU_POINTS          ; points
        ldy #0                  ; no hundreds
        jsr add_score           ; times the multiplier
        ldx tuShot              ; the shot
        rts                     ; done

; tu_level: take the turret out of ring entry Y.
tu_level
        lda trTur,y             ; which side?
        cmp #3                  ; floor?
        lda #0                  ; no turret
        sta trTur,y             ; any more
        bcs tl_f                ; floor
        lda trTop,y             ; ceiling
        sec                     ; set carry for subtract
        sbc #16                 ; higher again
        sta trTop,y             ; store
        rts                     ; done
tl_f    lda trBot,y             ; floor
        clc                     ; clear carry for add
        adc #16                 ; lower again
        sta trBot,y             ; store
        rts                     ; done

; tu_tiles: copy the turret into free characters (at boot, from terr_tiles).
tu_tiles
        ldx #95                 ; 12 characters
tt2_a   lda tu_glyphs,x         ; one byte
        sta CHARSET+TILE_TUR*8,x; codes 4-15
        dex                     ; next
        bpl tt2_a               ; all of them
        ldx #31                 ; 4 more
tt2_b   lda tu_glyphs+96,x      ; one byte
        sta CHARSET+TILE_TUR2*8,x; behind the rock
        dex                     ; next
        bpl tt2_b               ; all of them
        rts                     ; done

TU_POINTS   = $50               ; 50 points, times the multiplier
TILE_TUR    = 4                 ; turret characters: 4-15
TILE_TUR2   = TILE_ROCK+ROCK_TILES ; and 250-253
tuTiles     !byte 4,5, 6,7, 8,9         ; floor: barrel left, up, right
            !byte 10,11                 ; floor: foot
            !byte 12,13                 ; ceiling: foot
            !byte 14,15, TILE_TUR2,TILE_TUR2+1, TILE_TUR2+2,TILE_TUR2+3 ; ceiling: barrel left, up, right
trTurr      !byte 0,0,1,2,0,0,3,4,0,0   ; where in a step with TURR they stand
tuTipX      !byte 256-4-TU_TIP,256-4,TU_TIP-4 ; tip of the barrel (sprite X from the left edge)
tuTipXh     !byte 255,255,0
tuOn        !byte 0,0,0,0       ; state
tuSide      !byte 0,0,0,0       ; 0 = ceiling, 1 = floor
tuCol       !byte 0,0,0,0       ; ring entry of the left half
tuRow       !byte 0,0,0,0       ; upper screen row
tuTimer     !byte 0,0,0,0       ; frames until it fires
tuPose      !byte 0,0,0,0       ; barrel: 0 left, 1 up, 2 right
tuShown     !byte 0,0,0,0       ; as it is on screen
tuNext      !byte 0             ; next entry to use
tuTurn      !byte 0             ; tu_draw: whose barrel is next
tuWho       !byte 0             ; scratch
tuShot      !byte 0
tuTmp       !byte 0
tuXlo       !byte 0
tuXhi       !byte 0
tdTile      !byte 0             ; scratch of tu_draw (interrupt)
tdKeep      !byte 0
trTNext     !byte 0             ; turret half in the next column
trTCur      !byte 0             ; and in this one
trNewTu     !byte 0             ; and in the cache
trNewRow    !byte 0
tu_glyphs
        !byte $00,$50,$54,$15,$05,$07,$17,$1f  ; floor, barrel left
        !byte $00,$00,$00,$40,$54,$fd,$fd,$fd  ; floor, barrel left (right half)
        !byte $01,$01,$01,$01,$05,$1f,$1f,$5f  ; floor, barrel up
        !byte $40,$40,$40,$40,$50,$f4,$f4,$f5  ; floor, barrel up (right half)
        !byte $00,$00,$00,$01,$15,$7f,$7f,$7f  ; floor, barrel right
        !byte $00,$05,$15,$54,$50,$d0,$d4,$f4  ; floor, barrel right (right half)
        !byte $5f,$55,$aa,$15,$1a,$5a,$55,$aa  ; floor, foot
        !byte $f5,$55,$aa,$54,$a4,$a5,$55,$aa  ; floor, foot (right half)
        !byte $aa,$55,$5a,$1a,$15,$aa,$55,$5f  ; ceiling, foot
        !byte $aa,$55,$a5,$a4,$54,$aa,$55,$f5  ; ceiling, foot (right half)
        !byte $1f,$17,$07,$05,$15,$54,$50,$00  ; ceiling, barrel left
        !byte $fd,$fd,$fd,$54,$40,$00,$00,$00  ; ceiling, barrel left (right half)
        !byte $5f,$1f,$1f,$05,$01,$01,$01,$01  ; ceiling, barrel up
        !byte $f5,$f4,$f4,$50,$40,$40,$40,$40  ; ceiling, barrel up (right half)
        !byte $7f,$7f,$7f,$15,$01,$00,$00,$00  ; ceiling, barrel right
        !byte $f4,$d4,$d0,$50,$54,$15,$05,$00  ; ceiling, barrel right (right half)

; =====================================================================
;  BOSSES 2 AND 3
;  The three bosses take turns: 0 = claw (it rams), 1 = vault (its jaws open
;  now and then), 2 = carrier (it sends small ships). All are five sprites in
;  slots 6..10 with the core in slot 8; tables with one row per boss
;  (bossOffX, baSeq, bk...) make the difference. The shapes are kept here and
;  go into the six sprite blocks from SPR_BTOP on when a stage begins.
; =====================================================================
VAULT_SHUT  = 100               ; frames the jaws stay shut
VAULT_TELL  = 24                ; warning blink before they open
VAULT_OPEN  = 110               ; frames from opening to closing
VAULT_GAP   = 15                ; lines each jaw moves
VM_OPEN     = 2                 ; bossMove of the vault: 0 shut, 1 (BM_TELL) warning, 2 open, 3 closing
SPR_MINI    = SPR_BCORE2        ; the carrier has no second core shape: its small ship
MINI_COLOR  = 10                ; light red
MINI_SPD    = 3                 ; pixels/frame
MINI_AIM    = 24                ; frames from the launch to its first shot
MINI_FIRE   = 44                ; frames between its shots
MINI_MAX    = 2                 ; small ships at a time (one more when enraged)

; boss_load: one of the six shapes per frame, so no frame gets long.
; bossLoad = shapes to go; set by stage_begin.
boss_load
        dec bossLoad            ; next shape
        lda bossKind            ; boss
        asl                     ; times 2
        adc bossKind            ; times 3 (carry is clear)
        asl                     ; times 6 shapes
        adc bossLoad            ; plus the shape
        tay                     ; index
        lda bkArtLo,y           ; from
        sta bl_from+1           ; low byte
        lda bkArtHi,y           ; from
        sta bl_from+2           ; high byte
        ldy bossLoad            ; to
        lda bkBlkLo,y           ; its block
        sta bl_to+1             ; low byte
        lda bkBlkHi,y           ; its block
        sta bl_to+2             ; high byte
        ldx #63                 ; 64 bytes
bl_from lda bossArt,x           ; address is filled in above
bl_to   sta spr_btop,x          ; this one too
        dex                     ; next byte
        bpl bl_from             ; all of them
        rts                     ; done

; boss_next: the boss is beaten, another one waits at the end of the next stage.
boss_next
        ldx bossKind            ; which one was it?
        inx                     ; the next
        cpx #3                  ; past the last?
        bcc bn_ok               ; no
        ldx #0                  ; start over
bn_ok   stx bossKind            ; store
        rts                     ; done

; ---------------------------------------------------------------------
; vault: follows your height while shut, blinks, stops, opens, and fires as
; long as it is open. The core is behind the jaws: they stop your shots.
; ---------------------------------------------------------------------
vault   ldx bossMove            ; what is it doing?
        beq va_shut             ; shut
        dex                     ; warning?
        beq va_tell             ; yes
        dex                     ; open?
        beq va_open             ; yes
        ; --- closing ---
        dec bossGap             ; one line less each
        bne va_draw             ; not shut yet
        jsr sfx_shut            ; thud
        lda #BM_HOVER           ; shut
        sta bossMove            ; again
        lda #VAULT_SHUT         ; for so long
        sta bossMoveT           ; count down
        ldy level               ; difficulty column
        lda lvBossRate,y        ; normal pause
        sta bossFireTimer       ; before the next shot
va_draw jmp boss_place_pieces   ; draw it (returns for us)
va_shut jsr boss_bob            ; move
        jsr boss_attack         ; a shot now and then
        dec bossMoveT           ; time to open?
        bne va_draw             ; no
        inc bossMove            ; warning
        lda #VAULT_TELL         ; blink so long
        sta bossMoveT           ; count down
        jsr sfx_clink           ; click
        jmp va_draw             ; draw it
va_tell dec bossMoveT           ; warning over?
        bne va_draw             ; no
        inc bossMove            ; open
        lda #VAULT_OPEN         ; for so long
        sta bossMoveT           ; count down
        jsr sfx_open            ; hiss
        lda #20                 ; let the jaws move first
        sta bossFireTimer       ; then fire
        jmp va_draw             ; draw it
va_open lda bossGap             ; jaws all the way out?
        cmp #VAULT_GAP          ; compare
        bcs va_wide             ; yes
        inc bossGap             ; one more line each
va_wide dec bossMoveT           ; time to close?
        bne va_fire             ; no
        inc bossMove            ; closing
        bne va_draw             ; always
va_fire dec bossFireTimer       ; next shot?
        bne va_draw             ; no
        lda #0                  ; nobody has aimed yet
        sta baFrom              ; in this attack
        jsr boss_raging         ; enraged?
        lda #BA_AIMED           ; one shot
        bcc va_shot             ; calm: always
        lda bossAtk             ; enraged:
        lsr                     ; every other time
        lda #BA_AIMED           ; one shot
        bcc va_shot             ; or
        lda #BA_FAN             ; three
va_shot jsr ba_fire             ; go (if there are free slots)
        ldy level               ; difficulty column
        lda lvBossRate,y        ; an eighth
        lsr                     ; of the
        lsr                     ; normal
        lsr                     ; pause
        clc                     ; clear carry for add
        adc #12                 ; and a little
        sta bossFireTimer       ; until the next
        jmp va_draw             ; draw it

; ---------------------------------------------------------------------
; carrier: sweeps up and down the whole screen and sends small ships.
; ---------------------------------------------------------------------
carrier lda bossPhase           ; frame counter
        lsr                     ; every other frame
        bcs ca_bob              ; not this one
        lda bossYCenter         ; height
        clc                     ; clear carry for add
        adc crDir               ; one line up or down
        sta bossYCenter         ; store
        ldy #1                  ; down
        cmp #112                ; at the top?
        bcc ca_turn             ; yes
        ldy #255                ; up
        cmp #192                ; at the bottom?
        bcc ca_bob              ; no: keep going
ca_turn sty crDir               ; new direction
ca_bob  jsr bb_sine             ; bob around it
        jsr boss_attack         ; shots and launches
        jsr minis               ; the small ships
        jmp boss_place_pieces   ; draw it (returns for us)

; ba_launch: attack BA_LAUNCH: a small ship leaves the bow, or an aimed shot if
; enough of them are out.
ba_launch
        ldy #0                  ; count them
        ldx #14                 ; bullet slots
bx_cnt  lda vsActive,x          ; in use?
        beq bx_nx               ; no
        lda vsPtr,x             ; a bullet?
        cmp #SPR_EBUL           ; then
        beq bx_nx               ; not this one
        iny                     ; one more
bx_nx   dex                     ; next slot
        cpx #11                 ; all four?
        bcs bx_cnt              ; no
        jsr boss_raging         ; enraged: C set
        tya                     ; so many
        bcc bx_max              ; calm
        sbc #1                  ; (carry is set) one more allowed
        bcc bx_go               ; none yet
bx_max  cmp #MINI_MAX           ; room for another?
        bcc bx_go               ; yes
        lda #BA_AIMED           ; no: a shot instead
        jmp ba_fire             ; (returns for us)
bx_go   jsr eb_alloc            ; X = free slot
        bcs bx_wait             ; none
        ldy #6                  ; the bow
        jsr eb_spawn            ; starts there
        lda #SPR_MINI           ; not a bullet
        sta vsPtr,x             ; shape
        lda #MINI_COLOR         ; light red
        sta vsColor,x           ; color
        lda #0                  ; straight ahead at first
        sta vsVY,x              ; no climb
        sta vsVYf,x             ; at all
        sta vsVXf,x             ; whole pixels
        lda #256-MINI_SPD       ; to the left
        sta vsVX,x              ; speed
        lda #MINI_AIM           ; its first shot
        sta vsExplodeTimer,x    ; comes soon
        jsr sfx_launch          ; whoosh
        jsr ba_done             ; next in the sequence
        lsr bossFireTimer       ; after half the pause: they come in pairs
        rts                     ; done
bx_wait lda #2                  ; try again
        sta bossFireTimer       ; in two frames
        rts                     ; done

; minis: small ships in slots 11..14, after boss_attack. update_enemy_bullets
; moves them and check_player_hit lets them hit you, like bullets. Here they
; turn toward you, shoot, get shot, and burn out.
minis   ldx #14                 ; last slot
mi_lp   lda vsActive,x          ; in use?
        beq mi_skip             ; no
        lda vsPtr,x             ; a bullet?
        cmp #SPR_EBUL           ; then
        beq mi_skip             ; not ours
        lda vsState,x           ; burning?
        beq mi_live             ; no
        dec vsExplodeTimer,x    ; burnt out?
        bne mi_burn             ; no
        jsr ue_despawn          ; gone
mi_skip jmp mi_next             ; next slot
mi_burn lda vsExplodeTimer,x    ; time left
        jsr blast_shape         ; matching shape
        sta vsPtr,x             ; show it
        jmp mi_next             ; next slot
mi_live jsr mini_shot           ; hit by one of your shots?
        bcs mi_next             ; yes
        lda vsExplodeTimer,x    ; ready to fire?
        beq mi_ready            ; yes
        dec vsExplodeTimer,x    ; not yet
mi_ready
        lda baFrom              ; somebody aimed in this frame?
        bne mi_next             ; one is enough
        txa                     ; every 8 frames,
        asl                     ; each slot at another time
        adc bossPhase           ; (carry is clear)
        and #7                  ; now?
        bne mi_fire             ; no
        jsr aim_dist            ; where are you?
        lda aRight              ; already past you?
        bne mi_next             ; yes: it flies on
        lda #MINI_SPD           ; its own
        sta aimSpd              ; speed
        jsr aim_go              ; turn toward you
        lda #0                  ; back to
        sta aimSpd              ; normal
        stx baFrom              ; aimed
        jmp mi_next             ; next slot
mi_fire lda vsExplodeTimer,x    ; ready to fire?
        bne mi_next             ; no
        jsr aim_dist            ; where are you?
        bcs mi_next             ; too close to dodge a shot
        lda aRight              ; already past you?
        bne mi_next             ; yes
        stx msKeep              ; the ship's slot
        jsr eb_alloc            ; X = free slot
        bcs mi_back             ; none: try again
        ldy msKeep              ; at the ship
        jsr eb_spawn            ; bullet there
        jsr aim_shot            ; straight at you
        stx baFrom              ; aimed
        ldx msKeep              ; the ship
        lda #MINI_FIRE          ; next shot
        sta vsExplodeTimer,x    ; after so many frames
mi_back ldx msKeep              ; the ship's slot
mi_next dex                     ; next slot
        cpx #11                 ; all four?
        bcc mi_ret              ; yes
        jmp mi_lp               ; no
mi_ret  rts                     ; done

; mini_shot: is small ship X hit by a player shot? C set = yes. Keeps X.
mini_shot
        ldy #5                  ; shots 5..0
ms_lp   lda vsActive,y          ; there?
        beq ms_next             ; no
        lda vsY,y               ; heights
        sec                     ; set carry for subtract
        sbc vsY,x               ; difference
        bcs ms_dy               ; positive
        eor #$ff                ; make it
        adc #1                  ; positive (carry is clear)
ms_dy   cmp #HITH               ; near?
        bcs ms_next             ; no
        lda vsXlo,y             ; X
        sec                     ; set carry for subtract
        sbc vsXlo,x             ; difference
        sta aTmp                ; low byte
        lda vsXhi,y             ; high byte
        sbc vsXhi,x             ; with borrow
        beq ms_pos              ; 0..255
        cmp #$ff                ; -1..-256?
        bne ms_next             ; no: far away
        lda #0                  ; make it
        sec                     ; positive
        sbc aTmp                ; negate
        beq ms_next             ; that was -256
        bne ms_dx               ; always
ms_pos  lda aTmp                ; distance
ms_dx   cmp #HITW               ; near?
        bcs ms_next             ; no
        lda vsExpand,y          ; a beam?
        bne ms_hit              ; it flies on
        sta vsActive,y          ; A = 0: the shot is used up
        lda #255                ; off the screen
        sta vsY,y               ; sorts last
ms_hit  lda #1                  ; harmless from now on
        sta vsState,x           ; it burns
        sta vsColor,x           ; white
        lda #EXPLODE_FRAMES     ; this long
        sta vsExplodeTimer,x    ; timer
        lda #SPR_EXP            ; first shape
        sta vsPtr,x             ; show it
        lda #0                  ; it stops
        sta vsVX,x              ; here
        sta vsVXf,x             ; X
        sta vsVY,x              ; and
        sta vsVYf,x             ; Y
        stx msKeep              ; add_score needs X
        jsr ck_count            ; counts for the combo
        lda #SCORE_PER_KILL     ; points
        ldy #0                  ; no hundreds
        jsr add_score           ; times the multiplier
        jsr sfx_explosion       ; bang
        ldx msKeep              ; the slot
        sec                     ; hit
        rts                     ; done
ms_next dey                     ; next shot
        bmi ms_none             ; all six done
        jmp ms_lp               ; go on
ms_none
        clc                     ; not hit
        rts                     ; done


bossKind    !byte 0             ; which boss ends this stage: 0 claw, 1 vault, 2 carrier
bossLoad    !byte 0             ; shapes still to load
bossGap     !byte 0             ; vault: lines each jaw is out
crDir       !byte 1             ; carrier: 1 = down, 255 = up
aimSpd      !byte 0             ; speed aim_go uses, 0 = that of the stage's bullets
bhSlot      !byte 0             ; scratch: boss_hit
msKeep      !byte 0             ; scratch: mini_shot
bkArtLo     !for i,0,17 { !byte <(bossArt+i*64) }
bkArtHi     !for i,0,17 { !byte >(bossArt+i*64) }
bkBlkLo     !for i,0,5 { !byte <(spr_btop+i*64) }
bkBlkHi     !for i,0,5 { !byte >(spr_btop+i*64) }

; Shapes, drawn on the right:  . clear   y yellow   r red   # own color
bossArt
            ; claw: upper claw
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$2a   ; .........###
        !byte $00,$02,$aa   ; .......#####
        !byte $00,$2a,$aa   ; .....#######
        !byte $02,$a9,$6a   ; ...####yy###
        !byte $0a,$a7,$da   ; ..####yrry##
        !byte $2a,$a7,$da   ; .#####yrry##
        !byte $aa,$29,$6a   ; ####.##yy###
        !byte $a8,$0a,$aa   ; ###...######
        !byte $a0,$02,$aa   ; ##.....#####
        !byte $80,$00,$aa   ; #.......####
        !byte $00,$00,$aa   ; ........####
        !byte $00,$02,$aa   ; .......#####
        !byte $00,$0a,$aa   ; ......######
        !byte $00,$2a,$aa   ; .....#######
        !byte $00,$2a,$ea   ; .....###r###
        !byte $00,$aa,$ea   ; ....####r###
        !byte $00,$ab,$ea   ; ....###rr###
        !byte $02,$ab,$ea   ; ...####rr###
        !byte $02,$af,$ea   ; ...###rrr###
        !byte $02,$af,$ea   ; ...###rrr###
        !byte 0
            ; claw: upper engine
        !byte $a0,$00,$00   ; ##..........
        !byte $aa,$00,$00   ; ####........
        !byte $aa,$a0,$00   ; ######......
        !byte $aa,$a8,$00   ; #######.....
        !byte $aa,$aa,$00   ; ########....
        !byte $aa,$aa,$94   ; #########yy.
        !byte $aa,$aa,$97   ; #########yyr
        !byte $aa,$aa,$94   ; #########yy.
        !byte $aa,$aa,$00   ; ########....
        !byte $aa,$aa,$a0   ; ##########..
        !byte $ab,$fa,$a8   ; ###rrr#####.
        !byte $ad,$5e,$a8   ; ##ryyyr####.
        !byte $ad,$5e,$aa   ; ##ryyyr#####
        !byte $ab,$fa,$aa   ; ###rrr######
        !byte $aa,$aa,$aa   ; ############
        !byte $aa,$aa,$95   ; #########yyy
        !byte $aa,$aa,$97   ; #########yyr
        !byte $aa,$aa,$95   ; #########yyy
        !byte $aa,$aa,$aa   ; ############
        !byte $aa,$aa,$a8   ; ###########.
        !byte $aa,$aa,$a8   ; ###########.
        !byte 0
            ; claw: core
        !byte $00,$ff,$ff   ; ....rrrrrrrr
        !byte $03,$ff,$ff   ; ...rrrrrrrrr
        !byte $0f,$d5,$7f   ; ..rrryyyyrrr
        !byte $0f,$5a,$5f   ; ..rryy##yyrr
        !byte $3d,$6a,$97   ; .rryy####yyr
        !byte $3d,$aa,$a7   ; .rry######yr
        !byte $f6,$aa,$a9   ; rry########y
        !byte $f6,$96,$a9   ; rry##yy####y
        !byte $da,$56,$a9   ; ry##yyy####y
        !byte $da,$5a,$a9   ; ry##yy#####y
        !byte $da,$aa,$a9   ; ry#########y
        !byte $da,$aa,$a9   ; ry#########y
        !byte $da,$aa,$a9   ; ry#########y
        !byte $f6,$aa,$a9   ; rry########y
        !byte $f6,$aa,$a9   ; rry########y
        !byte $3d,$aa,$a7   ; .rry######yr
        !byte $3d,$6a,$97   ; .rryy####yyr
        !byte $0f,$5a,$5f   ; ..rryy##yyrr
        !byte $0f,$d5,$7f   ; ..rrryyyyrrr
        !byte $03,$ff,$ff   ; ...rrrrrrrrr
        !byte $00,$ff,$ff   ; ....rrrrrrrr
        !byte 0
            ; claw: core, pulsing
        !byte $00,$ff,$ff   ; ....rrrrrrrr
        !byte $03,$ff,$ff   ; ...rrrrrrrrr
        !byte $0f,$d5,$7f   ; ..rrryyyyrrr
        !byte $0f,$55,$5f   ; ..rryyyyyyrr
        !byte $3d,$5a,$57   ; .rryyy##yyyr
        !byte $3d,$6a,$97   ; .rryy####yyr
        !byte $f5,$aa,$a5   ; rryy######yy
        !byte $f6,$96,$a9   ; rry##yy####y
        !byte $d6,$55,$a5   ; ryy#yyyy##yy
        !byte $da,$55,$a9   ; ry##yyyy###y
        !byte $da,$56,$a9   ; ry##yyy####y
        !byte $da,$9a,$a9   ; ry###y#####y
        !byte $d6,$aa,$a5   ; ryy#######yy
        !byte $f6,$aa,$a9   ; rry########y
        !byte $f5,$aa,$a5   ; rryy######yy
        !byte $3d,$6a,$97   ; .rryy####yyr
        !byte $3d,$5a,$57   ; .rryyy##yyyr
        !byte $0f,$55,$5f   ; ..rryyyyyyrr
        !byte $0f,$d5,$7f   ; ..rrryyyyrrr
        !byte $03,$ff,$ff   ; ...rrrrrrrrr
        !byte $00,$ff,$ff   ; ....rrrrrrrr
        !byte 0
            ; claw: lower engine
        !byte $aa,$aa,$a8   ; ###########.
        !byte $aa,$aa,$a8   ; ###########.
        !byte $aa,$aa,$aa   ; ############
        !byte $aa,$aa,$95   ; #########yyy
        !byte $aa,$aa,$97   ; #########yyr
        !byte $aa,$aa,$95   ; #########yyy
        !byte $aa,$aa,$aa   ; ############
        !byte $ab,$fa,$aa   ; ###rrr######
        !byte $ad,$5e,$aa   ; ##ryyyr#####
        !byte $ad,$5e,$a8   ; ##ryyyr####.
        !byte $ab,$fa,$a8   ; ###rrr#####.
        !byte $aa,$aa,$a0   ; ##########..
        !byte $aa,$aa,$00   ; ########....
        !byte $aa,$aa,$94   ; #########yy.
        !byte $aa,$aa,$97   ; #########yyr
        !byte $aa,$aa,$94   ; #########yy.
        !byte $aa,$aa,$00   ; ########....
        !byte $aa,$a8,$00   ; #######.....
        !byte $aa,$a0,$00   ; ######......
        !byte $aa,$00,$00   ; ####........
        !byte $a0,$00,$00   ; ##..........
        !byte 0
            ; claw: lower claw
        !byte $02,$af,$ea   ; ...###rrr###
        !byte $02,$af,$ea   ; ...###rrr###
        !byte $02,$ab,$ea   ; ...####rr###
        !byte $00,$ab,$ea   ; ....###rr###
        !byte $00,$aa,$ea   ; ....####r###
        !byte $00,$2a,$ea   ; .....###r###
        !byte $00,$2a,$aa   ; .....#######
        !byte $00,$0a,$aa   ; ......######
        !byte $00,$02,$aa   ; .......#####
        !byte $00,$00,$aa   ; ........####
        !byte $80,$00,$aa   ; #.......####
        !byte $a0,$02,$aa   ; ##.....#####
        !byte $a8,$0a,$aa   ; ###...######
        !byte $aa,$29,$6a   ; ####.##yy###
        !byte $2a,$a7,$da   ; .#####yrry##
        !byte $0a,$a7,$da   ; ..####yrry##
        !byte $02,$a9,$6a   ; ...####yy###
        !byte $00,$2a,$aa   ; .....#######
        !byte $00,$02,$aa   ; .......#####
        !byte $00,$00,$2a   ; .........###
        !byte $00,$00,$00   ; ............
        !byte 0
            ; vault: upper jaw
        !byte $00,$ff,$ff   ; ....rrrrrrrr
        !byte $01,$55,$af   ; ...yyyyy##rr
        !byte $0d,$69,$6b   ; ..ryy##yy##r
        !byte $05,$aa,$6b   ; ..yy####y##r
        !byte $07,$aa,$5b   ; ..yr####yy#r
        !byte $07,$aa,$9b   ; ..yr#####y#r
        !byte $35,$6a,$97   ; .ryyy####yyr
        !byte $15,$7a,$9a   ; .yyyyr###y##
        !byte $d7,$7a,$97   ; ryyryr###yyr
        !byte $d5,$7a,$9a   ; ryyyyr###y##
        !byte $35,$ea,$97   ; .ryyr####yyr
        !byte $06,$aa,$9b   ; ..y######y#r
        !byte $07,$aa,$9b   ; ..yr#####y#r
        !byte $07,$aa,$9b   ; ..yr#####y#r
        !byte $07,$aa,$9b   ; ..yr#####y#r
        !byte $66,$aa,$9b   ; y#y######y#r
        !byte $55,$55,$57   ; yyyyyyyyyyyr
        !byte $d5,$55,$57   ; ryyyyyyyyyyr
        !byte $35,$d5,$d7   ; .ryyryyyryyr
        !byte $05,$15,$17   ; ..yy.yyy.yyr
        !byte $01,$04,$04   ; ...y..y...y.
        !byte 0
            ; vault: rear, upper half
        !byte $ff,$c0,$00   ; rrrrr.......
        !byte $5a,$bf,$00   ; yy###rrr....
        !byte $9a,$aa,$c0   ; #y######r...
        !byte $ea,$aa,$c0   ; r#######r...
        !byte $ea,$aa,$b0   ; r########r..
        !byte $ee,$aa,$b0   ; r#r######r..
        !byte $ea,$aa,$b0   ; r########r..
        !byte $ff,$fe,$b0   ; rrrrrrr##r..
        !byte $ea,$ab,$f0   ; r######rrr..
        !byte $ee,$aa,$b0   ; r#r######r..
        !byte $ea,$aa,$b0   ; r########r..
        !byte $ea,$aa,$bc   ; r########rr.
        !byte $ea,$aa,$ff   ; r#######rrrr
        !byte $ea,$aa,$e7   ; r#######r#yr
        !byte $7a,$aa,$e7   ; yr######r#yr
        !byte $ea,$aa,$e7   ; r#######r#yr
        !byte $ea,$ab,$e7   ; r######rr#yr
        !byte $ff,$aa,$e7   ; rrrr####r#yr
        !byte $e9,$fa,$ff   ; r##yrr##rrrr
        !byte $e5,$7e,$f0   ; r#yyyrr#rr..
        !byte $d5,$5f,$c0   ; ryyyyyrrr...
        !byte 0
            ; vault: core
        !byte $57,$ff,$ff   ; yyyrrrrrrrrr
        !byte $15,$5f,$f0   ; .yyyyyrrrr..
        !byte $16,$95,$f0   ; .yy##yyyrr..
        !byte $1a,$a9,$7c   ; .y#####yyrr.
        !byte $5a,$aa,$7c   ; yy######yrr.
        !byte $6a,$aa,$9f   ; y########yrr
        !byte $6a,$aa,$9f   ; y########yrr
        !byte $6a,$fe,$97   ; y###rrr##yyr
        !byte $6b,$ff,$9d   ; y##rrrrr#yry
        !byte $6b,$ff,$9d   ; y##rrrrr#yry
        !byte $6b,$ff,$9d   ; y##rrrrr#yry
        !byte $6b,$ff,$9d   ; y##rrrrr#yry
        !byte $6b,$ff,$9d   ; y##rrrrr#yry
        !byte $6a,$fe,$97   ; y###rrr##yyr
        !byte $6a,$aa,$9f   ; y########yrr
        !byte $6a,$aa,$9f   ; y########yrr
        !byte $5a,$aa,$7c   ; yy######yrr.
        !byte $1a,$a9,$7c   ; .y#####yyrr.
        !byte $16,$95,$f0   ; .yy##yyyrr..
        !byte $15,$5f,$f0   ; .yyyyyrrrr..
        !byte $57,$ff,$ff   ; yyyrrrrrrrrr
        !byte 0
            ; vault: core, pulsing
        !byte $57,$ff,$ff   ; yyyrrrrrrrrr
        !byte $15,$5f,$f0   ; .yyyyyrrrr..
        !byte $16,$95,$f0   ; .yy##yyyrr..
        !byte $1a,$a9,$7c   ; .y#####yyrr.
        !byte $5a,$aa,$7c   ; yy######yrr.
        !byte $6a,$aa,$9f   ; y########yrr
        !byte $6a,$aa,$9f   ; y########yrr
        !byte $69,$55,$97   ; y##yyyyy#yyr
        !byte $65,$fd,$5d   ; y#yyrrryyyry
        !byte $67,$ff,$5d   ; y#yrrrrryyry
        !byte $67,$df,$5d   ; y#yrryrryyry
        !byte $67,$ff,$5d   ; y#yrrrrryyry
        !byte $65,$fd,$5d   ; y#yyrrryyyry
        !byte $69,$55,$97   ; y##yyyyy#yyr
        !byte $6a,$aa,$9f   ; y########yrr
        !byte $6a,$aa,$9f   ; y########yrr
        !byte $5a,$aa,$7c   ; yy######yrr.
        !byte $1a,$a9,$7c   ; .y#####yyrr.
        !byte $16,$95,$f0   ; .yy##yyyrr..
        !byte $15,$5f,$f0   ; .yyyyyrrrr..
        !byte $57,$ff,$ff   ; yyyrrrrrrrrr
        !byte 0
            ; vault: rear, lower half
        !byte $d5,$5f,$c0   ; ryyyyyrrr...
        !byte $e5,$7e,$f0   ; r#yyyrr#rr..
        !byte $e9,$fa,$ff   ; r##yrr##rrrr
        !byte $ff,$aa,$e7   ; rrrr####r#yr
        !byte $ea,$ab,$e7   ; r######rr#yr
        !byte $ea,$aa,$e7   ; r#######r#yr
        !byte $7a,$aa,$e7   ; yr######r#yr
        !byte $ea,$aa,$e7   ; r#######r#yr
        !byte $ea,$aa,$ff   ; r#######rrrr
        !byte $ea,$aa,$bc   ; r########rr.
        !byte $ea,$aa,$b0   ; r########r..
        !byte $ee,$aa,$b0   ; r#r######r..
        !byte $ea,$ab,$f0   ; r######rrr..
        !byte $ff,$fe,$b0   ; rrrrrrr##r..
        !byte $ea,$aa,$b0   ; r########r..
        !byte $ee,$aa,$b0   ; r#r######r..
        !byte $ea,$aa,$b0   ; r########r..
        !byte $ea,$aa,$c0   ; r#######r...
        !byte $9a,$aa,$c0   ; #y######r...
        !byte $5a,$bf,$00   ; yy###rrr....
        !byte $ff,$c0,$00   ; rrrrr.......
        !byte 0
            ; vault: lower jaw
        !byte $01,$04,$04   ; ...y..y...y.
        !byte $05,$15,$17   ; ..yy.yyy.yyr
        !byte $35,$d5,$d7   ; .ryyryyyryyr
        !byte $d5,$55,$57   ; ryyyyyyyyyyr
        !byte $55,$55,$57   ; yyyyyyyyyyyr
        !byte $66,$aa,$9b   ; y#y######y#r
        !byte $07,$aa,$9b   ; ..yr#####y#r
        !byte $07,$aa,$9b   ; ..yr#####y#r
        !byte $07,$aa,$9b   ; ..yr#####y#r
        !byte $06,$aa,$9b   ; ..y######y#r
        !byte $35,$ea,$97   ; .ryyr####yyr
        !byte $d5,$7a,$9a   ; ryyyyr###y##
        !byte $d7,$7a,$97   ; ryyryr###yyr
        !byte $15,$7a,$9a   ; .yyyyr###y##
        !byte $35,$6a,$97   ; .ryyy####yyr
        !byte $07,$aa,$9b   ; ..yr#####y#r
        !byte $07,$aa,$5b   ; ..yr####yy#r
        !byte $05,$aa,$6b   ; ..yy####y##r
        !byte $0d,$69,$6b   ; ..ryy##yy##r
        !byte $01,$55,$af   ; ...yyyyy##rr
        !byte $00,$ff,$ff   ; ....rrrrrrrr
        !byte 0
            ; carrier: bow
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$3a   ; .........r##
        !byte $00,$0a,$ba   ; ......###r##
        !byte $00,$aa,$ea   ; ....####r###
        !byte $0a,$aa,$a9   ; ..#########y
        !byte $aa,$aa,$aa   ; ############
        !byte $ff,$ff,$ea   ; rrrrrrrrr###
        !byte $0a,$aa,$ba   ; ..#######r##
        !byte $00,$bf,$ea   ; ....#rrrr###
        !byte $00,$0a,$ba   ; ......###r##
        !byte $00,$00,$aa   ; ........####
        !byte $00,$00,$0a   ; ..........##
        !byte 0
            ; carrier: hull with tower
        !byte $00,$00,$a0   ; ........##..
        !byte $00,$01,$98   ; .......y#y#.
        !byte $00,$02,$a8   ; .......####.
        !byte $00,$03,$fc   ; .......rrrr.
        !byte $00,$00,$a0   ; ........##..
        !byte $00,$02,$bc   ; .......##rr.
        !byte $00,$02,$a8   ; .......####.
        !byte $00,$02,$ab   ; .......####r
        !byte $02,$aa,$ab   ; ...########r
        !byte $df,$7d,$f7   ; ryrryrryrryr
        !byte $aa,$aa,$aa   ; ############
        !byte $aa,$aa,$aa   ; ############
        !byte $aa,$aa,$aa   ; ############
        !byte $a6,$9a,$69   ; ##y##y##y##y
        !byte $aa,$aa,$aa   ; ############
        !byte $aa,$aa,$aa   ; ############
        !byte $aa,$aa,$aa   ; ############
        !byte $aa,$aa,$aa   ; ############
        !byte $bf,$ff,$ea   ; #rrrrrrrr###
        !byte $fa,$fa,$fa   ; rr##rr##rr##
        !byte $ef,$ff,$ba   ; r#rrrrrr#r##
        !byte 0
            ; carrier: core
        !byte $ff,$ff,$ff   ; rrrrrrrrrrrr
        !byte $f5,$55,$5f   ; rryyyyyyyyrr
        !byte $d6,$aa,$97   ; ryy######yyr
        !byte $da,$aa,$a7   ; ry########yr
        !byte $5a,$aa,$a5   ; yy########yy
        !byte $6a,$aa,$a9   ; y##########y
        !byte $6a,$be,$a9   ; y####rr####y
        !byte $6a,$ff,$a9   ; y###rrrr###y
        !byte $6a,$ff,$a9   ; y###rrrr###y
        !byte $6a,$ff,$a9   ; y###rrrr###y
        !byte $6a,$be,$a9   ; y####rr####y
        !byte $6a,$aa,$a9   ; y##########y
        !byte $5a,$aa,$a5   ; yy########yy
        !byte $1a,$aa,$a4   ; .y########y.
        !byte $16,$aa,$94   ; .yy######yy.
        !byte $05,$aa,$50   ; ..yy####yy..
        !byte $01,$55,$40   ; ...yyyyyy...
        !byte $00,$55,$00   ; ....yyyy....
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte 0
            ; carrier: the small ship it launches
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$80   ; ........#...
        !byte $00,$02,$80   ; .......##...
        !byte $00,$0a,$80   ; ......###...
        !byte $01,$5a,$80   ; ...yyy###...
        !byte $09,$6a,$9c   ; ..#yy####yr.
        !byte $aa,$aa,$97   ; #########yyr
        !byte $ff,$fe,$9c   ; rrrrrrr##yr.
        !byte $00,$2a,$80   ; .....####...
        !byte $00,$0a,$80   ; ......###...
        !byte $00,$02,$80   ; .......##...
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte $00,$00,$00   ; ............
        !byte 0
            ; carrier: stern and engine
        !byte $00,$00,$00   ; ............
        !byte $00,$2a,$00   ; .....###....
        !byte $52,$aa,$80   ; yy.######...
        !byte $96,$fe,$a0   ; #yy#rrr###..
        !byte $a5,$aa,$ea   ; ##yy####r###
        !byte $a9,$6a,$ee   ; ###yy###r#r#
        !byte $aa,$55,$7a   ; ####yyyyyr##
        !byte $aa,$bf,$ee   ; #####rrrr#r#
        !byte $aa,$aa,$ba   ; #########r##
        !byte $ff,$ff,$fc   ; rrrrrrrrrrr.
        !byte $7b,$ba,$fc   ; yr#r#r##rrr.
        !byte $7a,$aa,$fc   ; yr######rrr.
        !byte $7a,$aa,$9c   ; yr#######yr.
        !byte $7a,$aa,$ba   ; yr#######r##
        !byte $7a,$aa,$9e   ; yr#######yr#
        !byte $7a,$ff,$ba   ; yr##rrrr#r##
        !byte $7b,$eb,$9c   ; yr#rr##r#yr.
        !byte $7b,$ab,$b0   ; yr#r###r#r..
        !byte $7b,$ff,$80   ; yr#rrrrr#...
        !byte $7a,$aa,$00   ; yr######....
        !byte $00,$00,$00   ; ............
        !byte 0

; =====================================================================
;  ENEMIES OF STAGES 4+: minelayer, splitter, shield guard
;  Movement patterns PAT_SPLIT and up. They fly in the same slots 6..10
;  as the others, so shots, crashes and explosions work the same way.
; =====================================================================
NE_LEVEL    = 3                 ; from this `level` on (stage 4)
NE_EVERY    = 3                 ; every third formation is one of them
NE_WAVE     = 16                ; their first formation in the wv* tables
GRACE       = 8                 ; frames a new half or a bare guard can't be hit
MINE_FIRST  = 30                ; frames until the first mine
MINE_EVERY  = 32                ; and between mines
MINE_SEEK   = 3                 ; a mine creeps to your height every 4th frame (0, 1, 3, 7...)
BARGE_HITS  = 3                 ; shots a minelayer takes (a charged beam: one)
MINE_TAG    = 8                 ; mines belong to no formation
HALF_SPD    = 2                 ; halves fly apart: pixels/frame

; ne_stage: a stage starts. It opens with the newest kind.
ne_stage
        lda #1                  ; the first
        sta neWait              ; formation
        lda level               ; which stage?
        sec                     ; stage 4, 5, 6:
        sbc #NE_LEVEL           ; kind 0, 1, 2
        bcc ns_ret              ; too early
        cmp #3                  ; all known?
        bcs ns_ret              ; then just go on
        sta neKind              ; this one first
ns_ret  rts

; ne_pick: is the next formation one of the new kinds? C set = yes, A = formation.
ne_pick lda level               ; which stage?
        cmp #NE_LEVEL           ; far enough?
        bcc np_no               ; no
        dec neWait              ; time for one?
        bne np_no               ; no
        lda #NE_EVERY           ; next one
        sta neWait              ; after so many
        lda level               ; kinds known:
        sec                     ; one in stage 4,
        sbc #NE_LEVEL-1         ; two in 5,
        cmp #3                  ; three from
        bcc np_max              ; stage 6 on
        lda #3                  ; no more than these
np_max  sta neTmp               ; limit
        ldx neKind              ; this kind
        inx                     ; next time another
        cpx neTmp               ; past the last?
        bcc np_kind             ; no
        ldx #0                  ; start over
np_kind lda neKind              ; this time
        stx neKind              ; next time
        cmp #2                  ; shield guards?
        bne np_yes              ; no
        ldx level               ; from stage 7 on
        cpx #6                  ; a wall of four
        bcc np_yes              ; not yet
        lda #3                  ; the next formation
np_yes  clc                     ; their first
        adc #NE_WAVE            ; formation
        sec                     ; yes
        rts                     ; done
np_no   clc                     ; no
        rts                     ; done

; ne_room: Y = free slots. C set = enough for formation waveId.
ne_room lda waveId              ; which formation?
        cmp #NE_WAVE            ; a new one?
        bcs nr_new              ; yes
        cpy waveCount           ; room for everyone?
        rts                     ; C = answer
nr_new  tax                     ; its need
        tya                     ; free slots
        cmp neRoom-NE_WAVE,x    ; enough, also for what comes out of them?
        rts                     ; C = answer

; ne_spawn: a member has appeared in slot X. Sets its timer; a minelayer gets
; its height and its front half. Keeps X.
ne_spawn
        lda #0                  ; can be hit
        sta vsExplodeTimer,x    ; at once
        lda vsPattern,x         ; a minelayer?
        cmp #PAT_BARGE          ; its rear
        bne nw_ret              ; no
        lda #MINE_FIRST         ; first mine
        sta vsExplodeTimer,x    ; soon
        lda rngSeed             ; any height
        and #63                 ; from 100
        clc                     ; to
        adc #100                ; 163
        sta vsY,x               ; here
        sta vsBaseY,x           ; and it bobs around it
        jsr ne_slot             ; Y = slot for the front
        bcs nw_ret              ; none (can't happen: ne_room)
        sty bgNose              ; remember
        lda #BARGE_HITS         ; how much
        sta bgHits              ; it takes
        lda #0                  ; not
        sta bgFlash             ; blinking
        jsr ne_copy             ; same place, color and formation
        lda #PAT_NOSE           ; front half
        sta vsPattern,y         ; just follows
        lda #SPR_NOSE           ; its shape
        sta vsPtr,y             ; stays the same
        lda vsXlo,x             ; the rear
        clc                     ; is 24 pixels
        adc #24                 ; further
        sta vsXlo,x             ; right
nw_ret  rts

; ne_slot: Y = free enemy slot, C set = none. Keeps X.
ne_slot ldy #10                 ; slots 10..6
nl_lp   lda vsActive,y          ; free?
        beq nl_ok               ; yes
        dey                     ; next
        cpy #6                  ; all?
        bcs nl_lp               ; no
        sec                     ; none
        rts                     ; done
nl_ok   clc                     ; found
        rts                     ; done

; ne_copy: start sprite Y at the place of X, same color and formation.
ne_copy lda vsXlo,x             ; X low
        sta vsXlo,y             ; same
        lda vsXhi,x             ; X high
        sta vsXhi,y             ; same
        lda vsY,x               ; height
        sta vsY,y               ; same
        sta vsBaseY,y           ; same
        lda vsColor,x           ; color
        sta vsColor,y           ; same
        lda vsWave-6,x          ; formation
        sta vsWave-6,y          ; same
        lda #0                  ; alive,
        sta vsState,y           ; not burning
        sta vsPhase,y           ; first shape
        sta vsVY,y              ; no drift
        sta vsExplodeTimer,y    ; no timer
        lda #1                  ; and
        sta vsActive,y          ; on
        rts                     ; done

; new_enemy: movement, from update_enemies. X = slot, Y = its pattern.
new_enemy
        lda vsExplodeTimer,x    ; grace, or time to the next mine
        beq ne_time             ; over
        dec vsExplodeTimer,x    ; count down
ne_time cpy #PAT_NOSE           ; front of the minelayer?
        bne ne_draw             ; no
        jmp ue_skip             ; the rear moves it
ne_draw lda patShape,y          ; first shape
        cpy #PAT_HALF           ; a half?
        beq ne_var              ; upper or lower one
        lda frameCnt            ; two frames,
        lsr                     ; 8 screen
        lsr                     ; frames
        lsr                     ; each
        and #1                  ; 0 or 1
        clc                     ; clear carry before add
        adc patShape,y          ; its shape
ne_var  clc                     ; clear carry before add
        cpy #PAT_BARGE          ; those bob: vsPhase is for that
        beq ne_ptr              ; no variants
        clc                     ; cpy may have set it
        adc vsPhase,x           ; broken shield, lower half
ne_ptr  sta vsPtr,x             ; show it
        cpy #PAT_MINE           ; what is it?
        beq ne_mine             ; a mine
        cpy #PAT_BARGE          ; or
        beq ne_barge            ; a minelayer
        cpy #PAT_SPLIT          ; or
        beq ne_split            ; a splitter
        lda enemyStep           ; guards and halves: normal speed
        jsr ue_left             ; go left
        bcs ne_out              ; gone
        lda vsPattern,x         ; a half?
        cmp #PAT_HALF           ; those
        bne ne_out              ; no: straight on
        lda vsY,x               ; fly up
        clc                     ; or
        adc vsVY,x              ; down
        sta vsY,x               ; here
        cmp #62                 ; past the top
        bcc ne_off              ; yes
        cmp #216                ; or the ground?
        bcc ne_out              ; no
ne_off  jsr ue_despawn          ; gone
        jmp ue_next             ; next slot
ne_split
        lda enemyStep           ; a bit slower
        sec                     ; than the
        sbc #1                  ; others
        jsr ue_left             ; go left
        bcs ne_out              ; gone
        lda frameCnt            ; every other
        and #1                  ; frame
        beq ne_out              ; not now
        jsr ue_seek             ; toward your height
ne_out  jmp ue_next             ; next slot
ne_mine lda #1                  ; hangs in the scenery:
        jsr ue_left             ; moves with it
        bcs ne_out              ; gone
        lda frameCnt            ; and creeps
        and #MINE_SEEK          ; slowly
        bne ne_out              ; not now
        jsr ue_seek             ; toward your height
        jmp ue_next             ; next slot

; --- minelayer: the rear flies, the front is put 24 pixels ahead of it ---
ne_barge
        lda frameCnt            ; 1 or 2 pixels
        and #1                  ; in turn:
        clc                     ; slow at
        adc #1                  ; every stage
        jsr ue_left             ; go left
        bcs ne_out              ; gone
        lda vsPhase,x           ; bob
        clc                     ; up and
        adc #1                  ; down
        and #63                 ; like the
        sta vsPhase,x           ; swimmers
        tay                     ; table index
        lda sineTable,y         ; offset
        clc                     ; around
        adc vsBaseY,x           ; its height
        sta vsY,x               ; here
        jsr terr_steer          ; mind the rock
        ldy #15                 ; light grey
        lda bgFlash             ; just hit?
        beq bg_col              ; no
        dec bgFlash             ; count down
        ldy #1                  ; white
bg_col  tya                     ; its
        sta vsColor,x           ; color
        ldy bgNose              ; is the front
        bmi ne_drop             ; still there?
        lda vsXlo,x             ; put it
        sec                     ; 24 pixels
        sbc #24                 ; to the
        sta vsXlo,y             ; left
        lda vsXhi,x             ; high byte
        sbc #0                  ; borrow
        sta vsXhi,y             ; set
        bmi bg_gone             ; past the left edge
        bne bg_on               ; far right
        lda vsXlo,y             ; near the
        cmp #8                  ; left edge?
        bcs bg_on               ; no
bg_gone lda #0                  ; the front has
        sta vsActive,y          ; left the screen
        lda #255                ; parked
        sta vsY,y               ; there
        sta bgNose              ; none
        bne ne_drop             ; always
bg_on   lda vsY,x               ; same height
        sta vsY,y               ; as the rear
        sta bgY                 ; remember
        lda vsColor,x           ; and the same
        sta vsColor,y           ; color
        stx bgRear              ; keep the slot
        tya                     ; the front
        tax                     ; in X
        jsr terr_steer          ; minds the rock as well
        lda vsY,x               ; how far
        sec                     ; did it
        sbc bgY                 ; move?
        sta bgY                 ; difference
        ldx bgRear              ; the rear
        clc                     ; goes
        adc vsY,x               ; along
        sta vsY,x               ; with it
        lda bgY                 ; and so does
        clc                     ; the height
        adc vsBaseY,x           ; it bobs
        sta vsBaseY,x           ; around
ne_drop lda vsExplodeTimer,x    ; time for a mine?
        bne bg_out              ; no
        lda vsXhi,x             ; only in
        bne bg_far              ; the right part
        lda vsXlo,x             ; of the
        cmp #130                ; screen
        bcc bg_out              ; too close to you
        bcs bg_mine             ; good
bg_far  lda vsXlo,x             ; still outside
        cmp #$50                ; on the right?
        bcs bg_out              ; yes
bg_mine jsr ne_slot             ; Y = free slot
        bcs bg_out              ; none: try again
        lda #MINE_EVERY         ; the next one
        sta vsExplodeTimer,x    ; later
        jsr ne_copy             ; starts here
        lda #PAT_MINE           ; it is
        sta vsPattern,y         ; a mine
        lda #SPR_MINE           ; and looks
        sta vsPtr,y             ; like one
        lda patColor+PAT_MINE   ; grey even if the
        sta vsColor,y           ; minelayer blinks
        lda #MINE_TAG           ; no formation
        sta vsWave-6,y          ; of its own
        lda #100                ; so it never is
        sta waveAlive+MINE_TAG  ; the last of one
        lda vsXlo,x             ; out of the hatch:
        sec                     ; it is left
        sbc #8                  ; of the middle
        sta vsXlo,y             ; low byte
        lda vsXhi,x             ; high byte
        sbc #0                  ; borrow
        sta vsXhi,y             ; set
        lda vsY,x               ; and
        clc                     ; a bit
        adc #10                 ; lower
        sta vsY,y               ; here
        stx bgRear              ; keep the slot
        tya                     ; the mine
        tax                     ; in X
        jsr terr_fit            ; not inside the rock
        ldx bgRear              ; the slot
        jsr sfx_mine            ; plop
bg_out  jmp ue_skip             ; next slot (has minded the rock)

; new_hit: shot X hits enemy Y. C clear = it dies. C set = it doesn't, and
; A = 0: the shot flies on, else the shot is used up. Keeps X and Y.
new_hit lda vsPattern,y         ; one of the
        cmp #PAT_SPLIT          ; new ones?
        bcc nh_kill             ; no
        cmp #PAT_MINE           ; a mine?
        bcs nh_kill             ; one hit is enough
        lda vsExpand,x          ; a charged beam
        bne nh_kill             ; goes through everything
        lda vsPattern,y         ; a
        cmp #PAT_BARGE          ; minelayer?
        bcs nh_barge            ; yes
        lda vsExplodeTimer,y    ; just hit?
        bne nh_pass             ; can't be hit yet
        lda vsPattern,y         ; which one?
        cmp #PAT_SPLIT          ; a crystal
        beq nh_split            ; breaks
        cmp #PAT_GUARD          ; a half?
        bne nh_kill             ; dies
        lda vsPhase,y           ; guard: shield already broken?
        bne nh_kill             ; dies
        stx nhShot              ; keep
        sty nhWho               ; keep
        lda #2                  ; shapes without
        sta vsPhase,y           ; the shield
        lda #GRACE              ; safe for
        sta vsExplodeTimer,y    ; a moment
        jsr sfx_clang           ; the shield breaks
        jmp nh_used             ; the shot is gone
nh_barge
        dec bgHits              ; one hit less to go
        beq nh_kill             ; that was the last
        stx nhShot              ; keep
        sty nhWho               ; keep
        lda #4                  ; blinks
        sta bgFlash             ; white
        jsr sfx_clunk           ; dull metal
        jmp nh_used             ; the shot is gone
nh_pass lda #0                  ; flies on
        sec                     ; not dead
        rts                     ; done
nh_kill clc                     ; dies
        rts                     ; done
nh_split
        stx nhShot              ; keep
        sty nhWho               ; keep
        lda #PAT_HALF           ; now it is
        sta vsPattern,y         ; the upper half
        lda vsY,y               ; a bit
        sec                     ; higher
        sbc #6                  ; than
        sta vsY,y               ; the whole
        tya                     ; X = upper half
        tax                     ; for ne_copy
        lda #0                  ; upper
        sta vsPhase,x           ; shape
        jsr ne_slot             ; Y = slot for the lower half
        bcs nh_one              ; none
        jsr ne_copy             ; same place, color, formation
        lda #PAT_HALF           ; a half
        sta vsPattern,y         ; as well
        lda #1                  ; the lower
        sta vsPhase,y           ; shape
        lda #SPR_HALF+1         ; at
        sta vsPtr,y             ; once
        lda vsY,x               ; below
        clc                     ; the
        adc #12                 ; other
        sta vsY,y               ; one
        lda #HALF_SPD           ; flies
        sta vsVY,y              ; down
        lda #GRACE              ; safe for
        sta vsExplodeTimer,y    ; a moment
        ldy vsWave-6,x          ; one more to shoot
        lda waveAlive,y         ; in this
        clc                     ; formation
        adc #1                  ; for the
        sta waveAlive,y         ; pickup
nh_one  lda #SPR_HALF           ; upper half
        sta vsPtr,x             ; at once
        lda #256-HALF_SPD       ; flies
        sta vsVY,x              ; up
        lda #GRACE              ; safe for
        sta vsExplodeTimer,x    ; a moment
        jsr ck_count            ; counts for the combo
        lda #SCORE_PER_KILL     ; and
        ldy #0                  ; for
        jsr add_score           ; points
        jsr sfx_crack           ; glass
nh_used ldx nhShot              ; restore
        ldy nhWho               ; both
        lda #1                  ; shot used up
        sec                     ; not dead
        rts                     ; done

; ne_burn: enemy Y explodes. The other half of a minelayer goes with it. Keeps X, Y.
ne_burn lda vsPattern,y         ; part of
        cmp #PAT_BARGE          ; a
        bcc nb_ret              ; no
        cmp #PAT_MINE           ; minelayer?
        bcs nb_ret              ; no
        stx nhShot              ; keep
        ldx #10                 ; slots 10..6
nb_lp   lda vsActive,x          ; in use?
        beq nb_next             ; no
        lda vsState,x           ; burning already?
        bne nb_next             ; yes
        lda vsPattern,x         ; the
        cmp #PAT_BARGE          ; other
        bcc nb_next             ; no
        cmp #PAT_MINE           ; half?
        bcs nb_next             ; no
        lda #1                  ; burns
        sta vsState,x           ; too
        sta vsColor,x           ; white
        lda #EXPLODE_FRAMES     ; as long
        sta vsExplodeTimer,x    ; as the first
nb_next dex                     ; next slot
        cpx #6                  ; all?
        bcs nb_lp               ; no
        ldx nhShot              ; restore
nb_ret  rts                     ; done


; ne_bang: explosion of an enemy with pattern A. Keeps X, Y.
ne_bang cmp #PAT_BARGE          ; one of the old ones,
        bcc nb_norm             ; or a small one
        cmp #PAT_MINE           ; a mine?
        beq nb_mine             ; yes
        jmp sfx_wreck           ; minelayer: long (returns for us)
nb_mine jmp sfx_pop             ; short and sharp (returns for us)
nb_norm jmp sfx_explosion       ; (returns for us)

; boss_alarm: the boss of this stage is coming.
boss_alarm
        lda bossKind            ; which one?
        beq bl_claw             ; claw
        cmp #1                  ; vault?
        beq bl_vlt              ; yes
        jmp sfx_siren           ; carrier (returns for us)
bl_vlt  jmp sfx_klaxon          ; (returns for us)
bl_claw jmp sfx_boss            ; (returns for us)

neRoom      !byte 5,4,3,4       ; free slots each of their formations needs, with mines and halves
neWait      !byte 1             ; formations until the next new kind
neKind      !byte 0             ; which: 0 minelayer, 1 splitter, 2 shield guard
neTmp       !byte 0             ; scratch: ne_pick
bgNose      !byte 255           ; slot of the minelayer's front, 255 = none
bgHits      !byte 0             ; shots it still takes
bgFlash     !byte 0             ; frames it blinks white after a hit
bgRear      !byte 0             ; scratch: slot
bgY         !byte 0             ; scratch: height
nhShot      !byte 0             ; scratch: new_hit, ne_burn
nhWho       !byte 0

; =====================================================================
;  BOSS EXPLOSION AND "STAGE CLEAR"
;  fx_irq shakes the picture and lets one flash fade from white to black.
;  Then big letters, painted into the sprite blocks of the dead boss, fly in:
;  STAGE from the left, CLEAR from the right, and the bonus appears below.
;  The bonus needs three blocks more: it borrows those of the title letters
;  A, R and E, and title_show puts them back (cl_letters).
;  Slots: 6-8 STAGE, 9-11 CLEAR, 12-14 bonus; vsState 1 = touches nothing.
; =====================================================================
FX_BANG     = 6                 ; frames the picture shakes when a piece blows up
FX_BIG      = 24                ; ...and at the end, with the flash
CL_HOLD     = 110               ; frames the text stands still
CL_FAR      = 208               ; pixels each word flies
CL_CHARS    = 15                ; characters to paint: three words of five
CL_SAVE     = $c000             ; copy of the title letters
CL_L        = 254               ; free characters: a capital L
CL_PLUS     = 255               ; and a plus sign
CL_WORD3    = glyph_A           ; three sprite blocks for the bonus
!if BOSS_BONUS != $10 { !error "the STAGE CLEAR text shows a bonus of 1000 x multiplier" }

; fx_irq: from scroll_irq, below the picture, in every game state.
fx_irq  ldx fxTimer             ; anything going on?
        beq fx_ret              ; no
        dex                     ; one frame less
        stx fxTimer             ; ends on 0 = black, normal position
        lda fxShake,x           ; picture up to three lines higher
        sta SCROLY              ; screen stays on, 25 rows
        lda fxFlash,x           ; the flash
        sta BGCOL0              ; background
        sta BORDER              ; and border, so no edge shows
fx_ret  rts                     ; done
fxShake     !byte $1b,$1a,$1b,$1a,$1b,$1a,$1b,$1b,$1a,$1a,$1b,$1b
            !byte $1a,$1a,$18,$18,$1b,$1b,$18,$18,$1b,$1b,$18,$18
fxFlash     !byte 0,0,0,0,0,0,0,0,0,0,0,0,0,9,9,8,8,8,10,7,7,1,1,1

; clear_start: the boss is gone and the bonus is in the score.
clear_start
        lda #BS_CLEAR           ; no enemies yet
        sta bossState           ; stage_clear takes over
        lda #FX_BIG             ; big bang
        sta fxTimer             ; fx_irq counts it down
        lda #CL_HOLD            ; how long the text stays
        sta clHold              ; count down
        lda #CL_FAR             ; both words far outside
        sta clDist              ; they come closer
        lda comboMult           ; the multiplier that counted
        ora #DIGIT_BASE         ; as a digit
        sta clText+11           ; "+n000"
        sta clHud+6             ; "1000 xn"
        ldx #6                  ; seven cells
cs_hud  lda clHud,x             ; next to "BOSS"
        sta BUF_A+65,x          ; buffer A
        sta BUF_B+65,x          ; buffer B
        lda #7                  ; yellow
        sta COLORRAM+65,x       ; color
        lda clRowT,x            ; seven rows, too: the colors
        sta clRow,x             ; of the letters
        dex                     ; next cell
        bpl cs_hud              ; until done
        lda #0                  ; begin with
        sta clStep              ; empty blocks
        rts                     ; done

; stage_clear: one frame of it (from boss_update).
stage_clear
        ldx clStep              ; still painting?
        cpx #CL_CHARS+1         ; one step for the blocks, one per character
        bcs cl_fly              ; no: move the words
        inc clStep              ; next one
        txa                     ; the first step?
        beq cl_wipe             ; yes
        jmp cl_char             ; paint one (returns for us)
cl_wipe tax                     ; A = X = 0
cw_lp   sta spr_btop,x          ; six blocks
        sta spr_btop+128,x      ; of the boss
        sta CL_WORD3,x          ; and those of A, R, E and the dash
        inx                     ; next byte
        bne cw_lp               ; 256 times
        ldx #15                 ; two characters
cw_ch   lda clGlyphs,x          ; that only this text needs
        sta CHARSET+CL_L*8,x    ; into the character set
        dex                     ; next byte
        bpl cw_ch               ; until done
        ldx #8                  ; nine sprites
cw_sl   lda clPtr,x             ; its block
        sta vsPtr+6,x           ; shape
        lda #8                  ; orange
        sta vsColor+6,x         ; between yellow and red
        lda #1                  ; harmless
        sta vsState+6,x         ; and shots go through
        lda #0                  ; update_enemy_bullets
        sta vsVX+6,x            ; must not
        sta vsVXf+6,x           ; move
        sta vsVY+6,x            ; slots
        sta vsVYf+6,x           ; 11 to 14
        dex                     ; next sprite
        bpl cw_sl               ; until done
        rts                     ; done

        ; --- the words ---
cl_fly  jsr cl_move             ; new distance
        bcs cl_end              ; gone
cl_put  ldx #8                  ; nine sprites
cp_lp   lda clY,x               ; its height, each time: far outside, slot 11
        sta vsY+6,x             ; is parked by update_enemy_bullets
        ldy #1                  ; visible
        cpx #6                  ; the bonus?
        bcs cp_num              ; yes
        cpx #3                  ; CLEAR?
        bcs cp_right            ; yes
        lda clX,x               ; STAGE: its place
        sec                     ; set carry for subtract
        sbc clDist              ; to the left of it
        bcs cp_l                ; still on the screen
        lda #0                  ; behind the border
cp_l    sta vsXlo+6,x           ; X
        lda #0                  ; left part of the screen
        beq cp_hi               ; always
cp_right
        lda clX,x               ; its place
        clc                     ; clear carry for add
        adc clDist              ; to the right of it
        sta vsXlo+6,x           ; X
        lda #0                  ; ninth bit
        rol                     ; is the carry
        bpl cp_hi               ; always
cp_num  lda clDist              ; words in place?
        beq cp_n                ; yes
        dey                     ; no: not visible
cp_n    lda clHold              ; blink clock
        and #8                  ; toggles every 8 frames
        beq cp_c                ; orange
        lda #9                  ; or white (9 eor 8 = 1)
cp_c    eor #8                  ; color
        sta vsColor+6,x         ; between yellow and red
        lda clX,x               ; its place
        sta vsXlo+6,x           ; X
        lda #0                  ; left part of the screen
cp_hi   sta vsXhi+6,x           ; X, ninth bit
        tya                     ; visible?
        sta vsActive+6,x        ; store
        dex                     ; next sprite
        bpl cp_lp               ; until done
        rts                     ; done
cl_end  ldx #14                 ; slots 14..6
ce_lp   jsr ue_despawn          ; free them
        dex                     ; next one
        cpx #6                  ; all nine?
        bcs ce_lp               ; no
        ldx #11                 ; twelve cells
        lda #0                  ; blank tile = 0 = BS_INACTIVE
ce_txt  sta BUF_A+60,x          ; wipe "BOSS 1000 xn", buffer A
        sta BUF_B+60,x          ; buffer B
        dex                     ; next cell
        bpl ce_txt              ; until done
        sta bossState           ; enemies may spawn again
        jmp stage_next          ; on to the next stage (returns for us)

; cl_move: let clDist go to 0, wait clHold frames, let it grow again.
; C set = gone. Also for the boss warning.
cl_move lda clDist              ; an eighth of the way
        lsr                     ; divide
        lsr                     ; by
        lsr                     ; eight
        ldy clHold              ; time to leave?
        beq cl_out              ; yes
        ldy clDist              ; there already?
        bne cl_in               ; no
        dec clHold              ; yes: wait
        clc                     ; not gone
        rts                     ; done
cl_in   eor #$ff                ; minus an eighth, minus 1:
        clc                     ; fast at first,
        adc clDist              ; then slower
        sta clDist              ; never below 0
        clc                     ; not gone
        rts                     ; done
cl_out  sec                     ; plus an eighth, plus 1
        adc clDist              ; faster and faster
        sta clDist              ; store
        cmp #CL_FAR             ; gone?
        rts                     ; done

; cl_char: paint character X-1. A pixel of the 8x8 character becomes two pixels
; wide and three lines high; characters are 7 pixels apart, so five of them
; fit into three sprites. Yellow at the top, then the sprite's color, then red.
cl_char dex                     ; character 0..14
        lda clDstLo,x           ; its first byte
        sta zp_dst              ; low
        lda clDstHi,x           ; and
        sta zp_dst+1            ; high
        lda clMask,x            ; bit pair in it
        sta clPair              ; moves right
        lda #0                  ; its bitmap:
        sta cc_rd+2             ; 8 bytes
        lda clText,x            ; per character
        asl                     ; times 2
        rol cc_rd+2             ; high byte
        asl                     ; times 4
        rol cc_rd+2             ; high byte
        asl                     ; times 8
        rol cc_rd+2             ; high byte
        sta cc_rd+1             ; low byte
        lda cc_rd+2             ; plus the start
        adc #>CHARSET           ; of the character set (carry is clear)
        sta cc_rd+2             ; address is complete
        lda #$40                ; column 0 is always empty
        sta clBit               ; seven columns
cc_col  ldx #0                  ; top row
        ldy #0                  ; top line
cc_rd   lda CHARSET,x           ; address is filled in above
        and clBit               ; pixel set?
        beq cc_pix              ; no: 0
        lda clRow,x             ; color of this row
        and clPair              ; only this pixel
cc_pix  sta clPix               ; keep
        lda #3                  ; three lines
        sta clLines             ; count down
cc_ln   lda (zp_dst),y          ; what is there
        ora clPix               ; plus the pixel
        sta (zp_dst),y          ; store
        iny                     ; next line
        iny                     ; is three bytes
        iny                     ; further
        dec clLines             ; all three?
        bne cc_ln               ; no
        inx                     ; next row
        cpx #7                  ; row 7 is always empty
        bcc cc_rd               ; go on
        lsr clPair              ; next pixel
        lsr clPair              ; to the right
        bne cc_next             ; same byte
        lda #$c0                ; next byte
        sta clPair              ; leftmost pixel
        inc zp_dst              ; to the right
        lda zp_dst              ; still in
        and #63                 ; this sprite?
        cmp #3                  ; three bytes per line
        bcc cc_next             ; yes
        lda zp_dst              ; next block:
        adc #60                 ; 61 further (carry is set)
        sta zp_dst              ; low byte
        bcc cc_next             ; no carry
        inc zp_dst+1            ; high byte
cc_next lsr clBit               ; next column
        bne cc_col              ; until done
        rts                     ; done

; cl_save: keep the title letters (at boot). cl_letters: put them back.
cl_save ldx #0                  ; 256 bytes
ck_lp   lda CL_WORD3,x          ; A, R, E, dash
        sta CL_SAVE,x           ; copy
        lda CL_WORD3+64,x       ; and T
        sta CL_SAVE+64,x        ; the same way
        inx                     ; next byte
        bne ck_lp               ; until done
        rts                     ; done
cl_letters
        ldx #0                  ; 256 bytes
cr_lp   lda CL_SAVE,x           ; the copy
        sta CL_WORD3,x          ; back in place
        lda CL_SAVE+64,x        ; and T
        sta CL_WORD3+64,x       ; the same way
        inx                     ; next byte
        bne cr_lp               ; until done
        rts                     ; done

clText      !byte 26,48,39,42,40, 50,CL_L,40,39,47, CL_PLUS,16,16,16,16; STAGE CLEAR +n000
            !byte CL_L,39,47,CL_PLUS,43,CL_PLUS,42; WARNING (W and N are in the place of L and +)
clHud       !byte 17,16,16,16,0,53,16; "1000 xn"
clRowT      !byte $55,$55,$aa,$aa,$aa,$ff,$ff; yellow, own color, red
clRow       !fill 7,0           ; colors of the rows being painted
waX         !byte 135,159,183,207,231; WARNING: places
waColor     !byte 4,8,3,1       ; claw purple, vault orange, carrier cyan; white
clX         !byte 148,172,196, 148,172,196, 148,172,196
clY         !byte 98,98,98, 126,126,126, 162,162,162
clPtr       !for i,0,5 { !byte SPR_BTOP+i }
            !for i,0,2 { !byte CL_WORD3/64+i }
clDstLo     !for w,0,2 { !for p,0,4 { !byte <((w=2)*CL_WORD3+(w<2)*(spr_btop+w*192)+int(p*7/12)*64+int(p*7%12/4)) } }
            !for p,0,6 { !byte <(CL_WORD3+int((p*7+(p>0))/12)*64+int((p*7+(p>0))%12/4)) }
clDstHi     !for w,0,2 { !for p,0,4 { !byte >((w=2)*CL_WORD3+(w<2)*(spr_btop+w*192)+int(p*7/12)*64+int(p*7%12/4)) } }
            !for p,0,6 { !byte >(CL_WORD3+int((p*7+(p>0))/12)*64+int((p*7+(p>0))%12/4)) }
clMask      !for w,0,2 { !byte $c0,$03,$0c,$30,$c0 }
            !byte $c0,$c0,$03,$0c,$30,$c0,$03
clGlyphs    !byte %01100000,%01100000,%01100000,%01100000,%01100000,%01100000,%01111110,0; L
            !byte 0,%00011000,%00011000,%01111110,%00011000,%00011000,0,0; +
waGlyphs    !byte %01100011,%01100011,%01100011,%01101011,%01111111,%01110111,%01100011,0; W
            !byte %01100110,%01110110,%01111110,%01111110,%01101110,%01100110,%01100110,0; N
fxTimer     !byte 0             ; frames of shake and flash to go
clStep      !byte 0             ; what is painted next
clHold      !byte 0             ; frames until the words leave
clDist      !byte 0             ; distance of the words from their place
clPair      !byte 0             ; scratch: cl_char
clBit       !byte 0             ; scratch: cl_char
clPix       !byte 0             ; scratch: cl_char
clLines     !byte 0             ; scratch: cl_char
!if * > $a000 { !error "terrain, boss and enemy code too long" }
