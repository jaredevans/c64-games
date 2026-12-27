; =====================================================================
;  R-TYPE-STYLE SHMUP  -  STAGE 2: SCROLL + PLAYER SHIP (IJKL) + BULLET (SPACE)
;  Target: Commodore 64 (PAL)   Assembler: ACME
;  Build:  acme -f cbm -o scroll.prg scroll.asm
;  Run:    x64sc scroll.prg    (auto-runs via BASIC stub, or SYS 2064)
; =====================================================================

VIC      = $d000
RASTER   = $d012
SCROLY   = $d011
SCROLX   = $d016
VICMEM   = $d018
VICIRQ   = $d019
IRQMASK  = $d01a
BORDER   = $d020
BGCOL0   = $d021
BGCOL1   = $d022
BGCOL2   = $d023

CIA1_ICR = $dc0d
CIA2_ICR = $dd0d

IRQVEC   = $0314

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
BOSS_ENTER_SPEED = 2
BOSS_DEATH_FRAMES = 60          ; frames the boss death animation runs
BOSS_FLASH_FRAMES = 4           ; frames the boss flashes white when hurt
BS_INACTIVE = 0
BS_ENTER    = 1
BS_FIGHT    = 2
BS_DYING    = 3
BS_CLEAR    = 4
BS_WARN     = 5

PLAYER_LIVES    = 3
PEXPLODE_FRAMES = 24
INVULN_FRAMES   = 100
PHITW           = 16            ; player vs enemy bodies: half-width (pixels)
PHITH           = 12            ; player vs enemy bodies: half-height
BHITW           = 13            ; player vs enemy bullets: half-width
BHITH           = 8             ; player vs enemy bullets: half-height
PS_ALIVE        = 0
PS_EXPLODE      = 1
PS_INVULN       = 2

GS_TITLE = 0
GS_PLAY  = 1
GS_OVER  = 2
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
BUF_A    = $0400
BUF_B    = $3800            ; moved from $0c00: program code+tables grew past $0c00 and
                            ; clobbered the row-address tables that lived inside the old BUF_B
COLORRAM = $d800
CHARSET  = $2000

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
mus_lead_cd  = $09
mus_bass_ptr = $0a           ; $0a/$0b
mus_bass_cd  = $0c
mus_drum_ptr = $0d           ; $0d/$0e
mus_drum_cd  = $0f
mus_tmp      = $10

ROWS_PER_FRAME = 4          ; build 4 rows/frame -> 25 rows done in ~7 frames

; =====================================================================
;  BASIC stub: 10 SYS 2064
; =====================================================================
* = $0801
        !byte $0c,$08,$0a,$00,$9e,$32,$30,$36,$34,$00,$00,$00

* = $0810
start
        sei
        lda #$7f
        sta CIA1_ICR
        sta CIA2_ICR
        lda CIA1_ICR
        lda CIA2_ICR

        jsr show_splash          ; 3-second ARE-TYPE bitmap, before any other init

        jsr build_charset
        jsr set_colors
        jsr sid_init
        jsr music_init           ; stream ptrs + V1/V2 music voice setup

        ; --- initial state: A is front, fill A from first 40 map columns,
        ;     and copy A->B so both buffers start identical -------------
        lda #1
        sta front_is_a

        jsr fill_front_from_map     ; initial starfield fill so scrolling is ready
        jsr copy_a_to_b
        jsr enter_title             ; set up logo sprites, enter GS_TITLE

        lda #7
        sta fine_x
        lda #2
        sta build_row

        ; --- VIC setup: multicolor, 38-col, show buffer A ---------------
        lda #D18_A
        sta VICMEM

        lda #%00011000              ; MCM=1, 38col=0(set later), xscroll=0
        ora #7                      ; fine = 7
        sta SCROLX
        ; switch to 38-column to hide seam (clear bit3)
        lda SCROLX
        and #%11110111
        sta SCROLX

        lda #%00011011
        sta SCROLY
        and #$7f
        sta SCROLY

        lda #0
        sta BORDER
        sta BGCOL0

        ; --- raster IRQ at line 250 ------------------------------------
        lda #<scroll_irq
        sta IRQVEC
        lda #>scroll_irq
        sta IRQVEC+1
        lda #250
        sta RASTER
        lda #%00000001
        sta IRQMASK
        lda VICIRQ
        sta VICIRQ
        cli

main_loop
        lda frame_ready
        beq main_loop               ; wait for next frame
        lda #0
        sta frame_ready             ; consume it
        lda gameState
        cmp #GS_PLAY
        bne ml_not_play
        jsr terr_frame
        jsr player_update
        jsr spawn_enemies
        jsr enemy_fire
        jsr turrets
        jsr boss_update
        jsr update_enemies
        jsr update_enemy_bullets
        jsr update_bullets
        jsr check_hits
        jsr check_player_hit
        jsr terr_hits
        jsr pickup_update
        jsr sound_update
        jsr draw_hud
        jsr stage_hud
        jsr combo_hud
        jsr sort_sprites
        jsr build_schedule
        jmp main_loop
ml_not_play
        lda gameState               ; re-load: prior cmp may have clobbered A
        cmp #GS_TITLE
        bne ml_over
        jsr title_update
        jsr sound_update
        jmp main_loop
ml_over
        cmp #GS_SCORES
        beq ml_scores
        jsr over_update
        jsr sound_update
        jmp main_loop

ml_scores
        jsr scores_update
        jsr sound_update
        jmp main_loop

; start_game: per-run gameplay setup (called on TITLE->PLAY).
start_game
        lda #0
        sta tsOn
        sta score
        sta score+1
        sta score+2
        sta bossState
        sta chargeTimer          ; reset charge so a leftover charge can't fire on first release
        jsr rebuild_playfield    ; sei-guarded (see helper); boot uses raw calls
        jsr init_hud_bar         ; rows 0-1 only, absolute writes — no guard needed
        jsr init_sprites
        jsr clear_actors
        lda #PLAYER_LIVES
        sta lives
        jsr stage_reset
        lda #PS_ALIVE
        sta playerState
        lda #60
        sta player_x
        lda #0
        sta player_x_hi
        lda #120
        sta player_y
        jsr write_player_sprite
        rts

; rebuild_playfield: sei-guarded map fill + A->B copy. copy_a_to_b shares
; zp_fsrc/zp_bdst with the scroll IRQ's build_back_slice — an IRQ mid-copy
; repoints the pointers and the resumed (zp),y writes walk past BUF_B's end
; into the title letter sprites at $3C00. NOT for use at boot: `start` runs
; under its own sei until init ends, and this cli would unmask IRQs early.
rebuild_playfield
        sei
        jsr fill_front_from_map
        jsr copy_a_to_b
        cli
        rts

; =====================================================================
;  BOOT SPLASH: aretype.kla multicolor bitmap, shown ~3 s at power-on
;  Data lives in VIC bank 1 (colram $5800, screen $5c00, bitmap $6000)
;  so the packed bank-0 layout is untouched. Boot-only: runs under
;  start's sei with IRQs masked, so the wait polls $D012 raster wraps.
;  Exits with the screen blanked (border-only black); the rest of boot
;  rebuilds bank 0, then $D011/$D016/$D018 turn the display back on.
; =====================================================================
show_splash
        ; color RAM <- splash color table. Copies 4 x 256: the last 24
        ; source bytes are zero fill past the 1000-byte table and land
        ; in the unused color-RAM tail at $dbe8-$dbff.
        ldx #0
ss_cram lda splash_colram,x
        sta $d800,x
        lda splash_colram+$100,x
        sta $d900,x
        lda splash_colram+$200,x
        sta $da00,x
        lda splash_colram+$300,x
        sta $db00,x
        inx
        bne ss_cram

        lda splash_bg            ; Koala background byte
        sta BGCOL0
        lda #0
        sta BORDER

        lda $dd00                ; VIC bank 1 ($4000-$7fff)
        and #%11111100
        ora #%00000010
        sta $dd00
        lda #$78                 ; screen $5c00 (7<<4) + bitmap second half -> $6000
        sta VICMEM
        lda #%00111011           ; bitmap mode, screen on, 25 rows
        sta SCROLY
        lda #%00011000           ; multicolor, 40 columns
        sta SCROLX

        ldx #150                 ; 150 PAL frames = 3.0 s
ss_wait lda #251                 ; line 251 is unique per frame ($d012 re-values
ss_w1   cmp RASTER               ; for lines 256+ stop at 55)
        bne ss_w1
ss_w2   cmp RASTER
        beq ss_w2
        dex
        bne ss_wait

        lda #%00001011           ; text mode again but screen OFF: black out the
        sta SCROLY               ; transition while boot rebuilds bank 0
        lda $dd00                ; back to VIC bank 0
        ora #%00000011
        sta $dd00
        rts

; =====================================================================
;  TITLE ROUTINES
; =====================================================================

; enter_title: set up the 8 logo sprites and enter GS_TITLE.
enter_title
        jsr rebuild_playfield    ; wipe the frozen GAME OVER table; fresh starfield
        jsr terr_title
title_show                      ; same, but keep the starfield (coming from the score page)
        jsr cl_letters
        lda #0
        sta tsOn
        sta titleFrame
        sta titlePhase           ; 0 = slide-in entrance
        ; clear stale mux schedule (Amendment C: stale schedule clobbers logo sprites)
        sta schCount
        sta schCount+1
        ; sprite pointers: sprites 0-7 -> logo letter blocks, both buffers
        ldx #7
et_ptr  lda logoPtrs,x
        sta BUF_A+$3f8,x
        sta BUF_B+$3f8,x
        dex
        bpl et_ptr
        ; all hires (not multicolor), Y-expanded, no X-expand, sprites in front
        lda #0
        sta SPMC
        sta XXPAND
        sta $d010                ; MSB clear (all sprites X < 256)
        sta SPBGPR               ; sprites in front of background
        lda #%11111111
        sta YXPAND
        ; seed slide-in: all letters at X=0, hidden behind the left border;
        ; they enter one at a time (slideIdx counts 7 -> 0, last E first)
        ldx #7
        stx slideIdx
        lda #TS_FIRST
        sta tsWait
et_seed lda #0
        sta logoCurX,x
        dex
        bpl et_seed
        ; clear HUD rows 0-1 in both buffers so title shows only the prompt
        jsr clear_hud_rows
        lda #0
        sta BORDER               ; ensure border is always black on title entry
        ; put the letters behind the border now: old X positions would show for a frame
        ldx #14
        lda #0
et_x    sta VIC,x
        dex
        dex
        bpl et_x
        lda #%11111111
        sta SPENA
        lda #ATTRACT_FRAMES
        sta attractTimer
        jsr draw_title_hud
        lda #GS_TITLE
        sta gameState
        rts

; title_update: per-frame TITLE logic (sprite placement + prompt + start input).
title_update
        inc titleFrame
        ; --- sequential slide-in: one letter at a time, last (E) first ---
        ; letter slideIdx glides from X=0 (behind the left border) to its
        ; home; on arrival the next letter to the left takes its turn.
        ; letters not yet started sit at X=0, hidden by the border.
        lda titlePhase
        bne tu_hold
        ldx slideIdx
        lda logoCurX,x
        clc
        adc #SLIDE_SPEED
        cmp logoHomeX,x
        bcc tu_sl_store          ; still short of home
        lda logoHomeX,x          ; arrived: clamp to home...
        sta logoCurX,x
        dec slideIdx             ; ...and start the letter to the left
        bpl tu_pos_setup
        lda #1                   ; letter 0 (A) arrived: entrance done
        sta titlePhase
        bne tu_pos_setup
tu_hold
        dec attractTimer
        bne tu_pos_setup
        jmp scores_show
tu_sl_store
        sta logoCurX,x
tu_pos_setup
        ; --- precompute logoShift = titleFrame >> 2 (rainbow roll speed) ---
        jsr title_ship
        lda titleFrame
        lsr
        lsr
        sta logoShift
        ; --- write sprite registers each frame ---
        ldx #7
tu_pos  txa
        asl
        tay                      ; Y = 2*x (VIC sprite register offset)
        lda logoCurX,x
        sta VIC,y                ; $D000 + 2x  (X low byte)
        ; --- sine bob Y: LOGO_Y + sineTable[(titleFrame + X*8) & 63] ---
        txa
        asl
        asl
        asl                      ; A = X*8
        clc
        adc titleFrame
        and #%00111111           ; index = (titleFrame + X*8) & 63
        stx tmpSlot
        tax
        lda sineTable,x
        ldx tmpSlot              ; restore X = letter index
        clc
        adc #LOGO_Y              ; unsigned add; negative entries wrap correctly
        sta VIC+1,y              ; Y register (Y still = 2*x)
        ; --- rainbow color: logoPalette[(logoShift + X) & 7] ---
        txa
        clc
        adc logoShift
        and #7
        stx tmpSlot
        tax
        lda logoPalette,x
        ldx tmpSlot              ; restore X = letter index
        sta SP0COL,x
        ; --- pulse: every 32 frames, 4-frame white flash overrides rainbow ---
        lda titleFrame
        and #%00011111
        cmp #4
        bcs tu_nopulse
        lda #1
        sta SP0COL,x
tu_nopulse
        dex
        bpl tu_pos
tu_prompt
        jsr draw_title_hud
        ; --- scan the Space row ourselves (player_update doesn't run in TITLE) ---
        lda #$7f
        sta $dc00                ; select CIA port A row $7f (space key row)
        lda $dc01
        sta keyrow7
        ; --- FIRE (space) edge detect -> start game ---
        and #%00010000           ; bit4: 0 = pressed, 1 = not pressed (active-low)
        bne tu_nofire            ; bit set = NOT pressed
        lda prevSpace
        bne tu_held              ; was already down last frame -> no new edge
        ; rising edge: space freshly pressed -> start the game
        lda #1
        sta prevSpace            ; carry "down" into PLAY so no stray first shot
        jsr start_game
        lda #GS_PLAY
        sta gameState
        rts
tu_held
        lda #1
        sta prevSpace
        rts
tu_nofire
        lda #0
        sta prevSpace
        rts

; scores_show: switch the title screen to the high-score page. The starfield
; freezes (the table is part of the scrolling picture). scores_update: one
; frame of that page; when its time is up, erase the table and show the logo.
scores_show
        lda #GS_SCORES           ; first: the scroll IRQ must not move the table
        sta gameState
        lda #0
        sta SPENA
        lda #ATTRACT_FRAMES
        sta attractTimer
        jmp draw_score_table
scores_update
        inc titleFrame
        dec attractTimer
        bne tu_prompt
        jsr erase_score_table
        jmp title_show

; draw_title_hud: blink "PRESS FIRE TO START" in the static HUD band.
; label_press terminates with $ff (interior spaces are screen code 0 = blank tile).
draw_title_hud
        ; --- write chars to both screen buffers, row 1 col 10 ---
        ldx #0
dth_txt lda label_press,x
        cmp #$ff
        beq dth_done
        sta BUF_A+40+10,x
        sta BUF_B+40+10,x
        inx
        bne dth_txt
dth_done
        ; --- determine blink color and stash in scratch ---
        ; blink on when titleFrame bit5 = 0, dim when bit5 = 1
        lda titleFrame
        and #%00100000
        beq dth_on               ; bit5 = 0 -> bright
        lda #6                   ; bit5 = 1 -> dim
        jmp dth_savecolor
dth_on  lda #HUD_COLOR
dth_savecolor
        sta dth_col_val          ; save color; reload per-iteration below
        ; --- write color to color RAM for each label char ---
        ldx #0
dth_cl  lda label_press,x
        cmp #$ff
        beq dth_cret
        lda dth_col_val          ; reload color (A was clobbered by label read)
        sta COLORRAM+40+10,x
        inx
        bne dth_cl
dth_cret
        rts
dth_col_val !byte 0              ; scratch: blink color for color-RAM pass (reused by draw_over_hud)

; =====================================================================
;  GAME OVER STATE ROUTINES
; =====================================================================

; over_update: per-frame GS_OVER logic — blink GAME OVER text, then
; return to title after OVER_FRAMES frames.
over_update
        inc titleFrame           ; reuse titleFrame for blink cadence
        ; border flash countdown (player_update doesn't run in OVER; without
        ; this the red border sticks and exposes the 40/38-col band offsets)
        lda flashTimer
        beq ou_noflash
        dec flashTimer
        bne ou_noflash
        lda #0
        sta BORDER
ou_noflash
        ; --- FIRE skips to the title (after a short lockout) ---
        lda overTimer
        cmp #OVER_FRAMES-30
        bcs ou_nofire            ; first ~0.6s: ignore fire (death mash guard)
        lda #$7f
        sta $dc00                ; select the space key row (CIA port A)
        lda $dc01
        sta keyrow7
        and #%00010000           ; bit4: 0 = pressed (active low)
        bne ou_spup
        lda prevSpace
        bne ou_nofire            ; held, not a fresh press
        lda #1
        sta prevSpace            ; consume the press (title won't re-edge on it)
        jsr enter_title
        rts
ou_spup
        lda #0
        sta prevSpace
ou_nofire
        lda overTimer            ; first OVER frame: wipe the HUD band here —
        cmp #OVER_FRAMES         ; on the death frame itself draw_hud still ran
        bne ou_noclear           ; after pu_gameover and re-stamped the digits
        jsr clear_hud_rows
        jsr draw_score_table
ou_noclear
        jsr draw_over_hud
        jsr hs_flash
        dec overTimer
        bne ou_ret
        jsr enter_title          ; timer expired: back to animated title
ou_ret  rts

; draw_over_hud: stamp flashing "GAME OVER" in HUD row 1 starting at col 16.
; Blinks on titleFrame bit 4: red (color 2) when bit=0, off (color 0) when bit=1.
; Uses $ff-terminated label_gameover; reuses dth_col_val scratch byte.
draw_over_hud
        ; --- write chars to both screen buffers, row 1 col 16 ---
        ldx #0
doh_txt lda label_gameover,x
        cmp #$ff
        beq doh_done
        sta BUF_A+40+16,x
        sta BUF_B+40+16,x
        inx
        bne doh_txt
doh_done
        ; --- determine blink color ---
        lda titleFrame
        and #%00010000           ; bit 4: 0 = on, 1 = off
        beq doh_on
        lda #0                   ; flash off: black
        jmp doh_col
doh_on  lda #2                   ; red
doh_col sta dth_col_val          ; stash color for color-RAM pass
        ; --- write color to color RAM ---
        ldx #0
doh_cl  lda label_gameover,x
        cmp #$ff
        beq doh_cret
        lda dth_col_val
        sta COLORRAM+40+16,x
        inx
        bne doh_cl
doh_cret
        rts

; draw_score_table: stamp TOP SCORES + 5 entries onto the frozen playfield
; (both buffers + color RAM). Called once, on the first over_update frame.
; Uses zp_dst (main-line only) — never zp_fsrc/zp_bdst (IRQ-shared).
draw_score_table
        jsr terr_box
        lda #HS_COLOR
        sta hsColor
        ; --- heading: "TOP SCORES" white at row 8 col 15 ---
        ldx #0
dst_head
        lda label_topscores,x
        cmp #$ff
        beq dst_entries
        sta BUF_A+HS_HEAD_OFF,x
        sta BUF_B+HS_HEAD_OFF,x
        lda #1                   ; white
        sta COLORRAM+HS_HEAD_OFF,x
        inx
        bne dst_head
dst_entries
        ; --- 5 entry rows: "<rank>  <6 digits>" in HS_COLOR ---
        lda #0
        sta hsEntry              ; entry index 0..4
dst_row
        ldx hsEntry
        lda hs_row_lo,x
        sta zp_dst
        lda hs_row_hi,x
        sta zp_dst+1
        ; rank digit (1..5) at col 0 of the row
        txa
        clc
        adc #DIGIT_BASE+1        ; screen code for '1'+entry
        ldy #0
        jsr hs_put
        ; two blank cols (screen code 0)
        lda #0
        ldy #1
        jsr hs_put
        lda #0
        ldy #2
        jsr hs_put
        ; six score digits: hiScores entry bytes hi,mid,lo -> cols 3..8
        lda hsEntry
        asl
        clc
        adc hsEntry              ; A = entry*3
        tax                      ; X = byte offset of entry
        lda hiScores+2,x         ; high BCD byte -> digit cols 3,4
        jsr dh_split
        lda dhHi
        ldy #3
        jsr hs_put
        lda dhLo
        ldy #4
        jsr hs_put
        lda hsEntry              ; recompute entry*3 (no cross-jsr X assumptions)
        asl
        clc
        adc hsEntry
        tax
        lda hiScores+1,x         ; mid byte -> cols 5,6
        jsr dh_split
        lda dhHi
        ldy #5
        jsr hs_put
        lda dhLo
        ldy #6
        jsr hs_put
        lda hsEntry
        asl
        clc
        adc hsEntry
        tax
        lda hiScores+0,x         ; low byte -> cols 7,8
        jsr dh_split
        lda dhHi
        ldy #7
        jsr hs_put
        lda dhLo
        ldy #8
        jsr hs_put
        inc hsEntry
        lda hsEntry
        cmp #HS_COUNT
        beq dst_done             ; branch-range trampoline: bne dst_row was >127 bytes back
        jmp dst_row
dst_done
        rts

; hs_put: write char A at column Y of the current entry row (zp_dst holds
; the row's BUF_A address). Writes to BUF_A, BUF_B (+$34 page), and
; COLORRAM (+$D4 page, color hsColor). Preserves Y; restores zp_dst
; to the BUF_A page.
hs_put
        sta hsChar
        lda zp_dst+1
        sta hsHi                 ; save BUF_A high byte
        lda hsChar
        sta (zp_dst),y           ; BUF_A
        lda hsHi
        clc
        adc #$34
        sta zp_dst+1
        lda hsChar
        sta (zp_dst),y           ; BUF_B
        lda hsHi
        clc
        adc #$d4
        sta zp_dst+1
        lda hsColor
        sta (zp_dst),y           ; COLORRAM
        lda hsHi
        sta zp_dst+1             ; restore BUF_A high byte
        rts

; erase_score_table: blank the heading and the 5 entries in both buffers.
erase_score_table
        lda #<(BUF_A+HS_HEAD_OFF)
        sta zp_dst
        lda #>(BUF_A+HS_HEAD_OFF)
        sta zp_dst+1
        ldx #HS_COUNT+1
est_row txa
        asl
        eor #255
        sec
        adc #20
        tay
        lda floor_color_tbl,y
        sta hsColor
        ldy #9
est_col lda #0
        jsr hs_put
        dey
        bpl est_col
        lda zp_dst
        clc
        adc #80
        sta zp_dst
        bcc est_nc
        inc zp_dst+1
est_nc  dex
        bne est_row
        rts

; hs_flash: flash the newly-inserted row's color cells (yellow/white) on
; titleFrame bit 3. No-op when the run didn't place (newRank = $ff).
hs_flash
        ldx newRank
        cpx #HS_COUNT
        bcs hf_ret               ; $ff (or out of range) -> no highlight
        lda hs_row_lo,x
        sta zp_dst
        lda hs_row_hi,x
        clc
        adc #$d4                 ; COLORRAM page for this row
        sta zp_dst+1
        lda titleFrame
        and #%00001000
        beq hf_white
        lda #7                   ; yellow
        bne hf_paint
hf_white
        lda #1                   ; white
hf_paint
        ldy #8                   ; 9 cells: rank + 2 blanks + 6 digits
hf_loop
        sta (zp_dst),y
        dey
        bpl hf_loop
hf_ret  rts

; =====================================================================
;  RASTER IRQ CHAIN
;  scroll_irq: bottom-of-frame work (scroll + frame flag) + arm mux chain
;  mux_irq:    programs hw sprites 1-7 round-robin, chains on raster
; =====================================================================

; --- bottom-of-frame IRQ: scroll work, set HUD $D016, arm split_irq ---
scroll_irq
        lda VICIRQ
        sta VICIRQ
        jsr fx_irq
        lda gameState            ; GS_OVER, GS_SCORES: freeze — no fine scroll,
        cmp #GS_OVER             ; no row rebuild, no flip. frame_ready and the
        bcs scr_frozen           ; IRQ chain still run so over_update keeps ticking.
        jsr scroll_step
scr_frozen
        inc frame_ready
        ; HUD region (top of next frame): 40-col, no fine scroll
        lda #D016_HUD
        sta SCROLX
        ; arm the split IRQ at the HUD/playfield boundary
        lda #<split_irq
        sta IRQVEC
        lda #>split_irq
        sta IRQVEC+1
        lda #SPLIT_LINE
        sta RASTER
        pla
        tay
        pla
        tax
        pla
        rti

; --- split IRQ: switch to playfield scroll mode, then arm the mux chain ---
split_irq
        lda VICIRQ
        sta VICIRQ
        ; playfield region below the split: 38-col + fine scroll
        lda #D016_PLAY_BASE
        ora fine_x
        sta SCROLX
        ; arm next: mux chain (if sprites) else scroll_irq@250
        ; Amendment B: only park mux sprites during GS_PLAY; in TITLE the logo
        ; sprites are written directly each frame and must not be clobbered.
        lda gameState
        cmp #GS_PLAY
        bne sp_nopark
        jsr park_mux_sprites
sp_nopark
        lda #1
        sta muxHW
        ldx #0
        lda schFront
        beq sp_base0
        ldx #NSLOTS
sp_base0
        stx muxIdx
        ldy schFront
        txa
        clc
        adc schCount,y
        sta muxEnd
        lda muxEnd
        cmp muxIdx
        beq sp_nosprites
        lda #<mux_irq
        sta IRQVEC
        lda #>mux_irq
        sta IRQVEC+1
        ldx muxIdx
        lda schY,x
        sec
        sbc #MUX_LEAD
        sta spArm               ; desired arm line = schY - lead. The beam is
        lda RASTER              ; already ~2 lines past the split by now, so
        clc                     ; clamp against the LIVE raster, not the split
        adc #2                  ; constant: arming a passed line would not fire
        cmp spArm               ; until NEXT frame (chain stall: sprites stay
        bcc sp_armok            ; parked + no frame tick = half-speed game).
        sta spArm               ; beam+2 >= desired -> arm beam+2 instead; the
sp_armok                       ; mux burst then programs late entries immediately
        lda spArm               ; via its behind-check.
        sta RASTER
        jmp sp_exit
sp_nosprites
        lda tsOn
        beq sp_noship
        lda #<title_irq
        sta IRQVEC
        lda #>title_irq
        sta IRQVEC+1
        lda #TS_LINE
        sta RASTER
        jmp sp_exit
sp_noship
        lda #<scroll_irq
        sta IRQVEC
        lda #>scroll_irq
        sta IRQVEC+1
        lda #250
        sta RASTER
sp_exit
        pla
        tay
        pla
        tax
        pla
        rti

; --- multiplex IRQ: program next hw sprite(s), chain to next raster line ---
mux_irq
        lda VICIRQ
        sta VICIRQ
mux_loop
        ldx muxIdx
        cpx muxEnd
        bcc mx_go               ; mux_done is past short-branch range from here
        jmp mux_done
mx_go
        ; program hw sprite muxHW from schedule entry x
        lda muxHW
        asl
        tay                     ; y = 2*hw (X/Y register index)
        lda schXlo,x
        sta $d000,y
        lda schY,x
        sta $d001,y
        ldy muxHW
        lda schXhi,x
        beq mx_clr
        lda $d010
        ora msbset,y            ; RMW: set bit for this hw sprite
        sta $d010
        jmp mx_col
mx_clr
        lda $d010
        and msbclr,y            ; RMW: clear bit for this hw sprite
        sta $d010
mx_col
        ldy muxHW
        lda schColor,x
        sta $d027,y
        ; shape: same pointer into both screens, so buffer flips do not matter
        lda schPtr,x
        sta BUF_A+$3f8,y
        sta BUF_B+$3f8,y
        ; advance schedule index + round-robin hw 1..7
        inc muxIdx
        ldy muxHW
        iny
        cpy #8
        bne mx_hwok
        ldy #1
mx_hwok
        sty muxHW
        ; decide next IRQ line or loop
        ldx muxIdx
        cpx muxEnd
        bcs mux_done
        lda schY,x
        sec
        sbc #MUX_LEAD
        cmp RASTER              ; desired vs current raster
        bcc mux_ltramp          ; desired < current -> behind -> program now
        beq mux_ltramp          ; desired == current -> its line has come: program
                                ; it now. (Arming this line would fire at once,
                                ; only a PASSED line waits until the next frame.)
        sta RASTER              ; arm next IRQ
        cmp RASTER              ; re-read current raster (race check)
        bcc mux_lstale          ; still behind -> loop
        beq mux_lstale          ; raster reached the armed line as we wrote it ->
                                ; its IRQ is latched already -> drop it, program now
        jmp mux_exit
mux_done
        ; last sprite done -> hand off to scroll_irq at line 250
        lda #<scroll_irq
        sta IRQVEC
        lda #>scroll_irq
        sta IRQVEC+1
        lda #250
        sta RASTER
mux_exit
        pla
        tay
        pla
        tax
        pla
        rti
mux_ltramp                      ; trampoline: mux_loop is out of short-branch range
        jmp mux_loop
mux_lstale                      ; the beam reached the line we just armed, so its IRQ is already
        lda #1                  ; latched. Drop it: we program that sprite now, and left
        sta VICIRQ              ; pending it would fire as scroll_irq in mid-screen.
        jmp mux_loop            ; (kept off the path above: a full band has no cycles to spare)

; --- init_hud_bar: fill rows 0-1 of BOTH buffers with char 2 + HUD color ---
; (temporary HUD marker; Task 2 replaces with score/lives digits)
init_hud_bar
        ldx #0
ihb_loop
        cpx #80                 ; 2 rows x 40 cols
        bcs ihb_done
        lda #0                  ; blank tile
        sta BUF_A,x
        sta BUF_B,x
        lda #HUD_COLOR
        sta COLORRAM,x
        inx
        jmp ihb_loop
ihb_done
        ; --- static labels: "Score: " row 0 col 0, "Ships left: " row 1 col 0 ---
        ldx #0
ihb_sc
        cpx #7
        bcs ihb_sc_done
        lda label_score,x
        sta BUF_A,x
        sta BUF_B,x
        inx
        jmp ihb_sc
ihb_sc_done
        ldx #0
ihb_sh
        cpx #12
        bcs ihb_sh_done
        lda label_ships,x
        sta BUF_A+40,x          ; row 1
        sta BUF_B+40,x
        inx
        jmp ihb_sh
ihb_sh_done
        rts

; clear_hud_rows: blank rows 0-1 in both screen buffers (80 bytes, indices 0-79).
; Writes char 0 (blank tile) so the HUD band shows only what is explicitly stamped.
; Called from enter_title (before title prompt) and pu_gameover (before GAME OVER text).
clear_hud_rows
        lda #0
        ldx #79
chr_lp  sta BUF_A,x
        sta BUF_B,x
        dex
        bpl chr_lp
        rts

; ---------------------------------------------------------------------
; draw_hud: write 6 score digits (cols 0..5) + lives digit (col 38) to
; row 0 of both screen buffers. BCD score; score+2 = leftmost pair.
; ---------------------------------------------------------------------
draw_hud
        ; "Score: " is at row0 cols 0-6; score digits go at cols 7-12.
        ; high pair (score+2) -> cols 7,8
        lda score+2
        jsr dh_split            ; A hi-nibble -> dhHi (code), lo-nibble -> dhLo (code)
        lda dhHi
        sta BUF_A+7
        sta BUF_B+7
        lda dhLo
        sta BUF_A+8
        sta BUF_B+8
        ; mid pair (score+1) -> cols 9,10
        lda score+1
        jsr dh_split
        lda dhHi
        sta BUF_A+9
        sta BUF_B+9
        lda dhLo
        sta BUF_A+10
        sta BUF_B+10
        ; low pair (score+0) -> cols 11,12
        lda score+0
        jsr dh_split
        lda dhHi
        sta BUF_A+11
        sta BUF_B+11
        lda dhLo
        sta BUF_A+12
        sta BUF_B+12
        ; "Ships left: " is at row1 cols 0-11; lives digit at row1 col 12 (offset 52)
        lda lives
        clc
        adc #DIGIT_BASE
        sta BUF_A+52
        sta BUF_B+52
        rts

; split BCD byte A into two digit char codes: dhHi (high nibble), dhLo (low nibble)
dh_split
        pha
        lsr
        lsr
        lsr
        lsr
        clc
        adc #DIGIT_BASE
        sta dhHi
        pla
        and #$0f
        clc
        adc #DIGIT_BASE
        sta dhLo
        rts
dhHi !byte 0
dhLo !byte 0

; =====================================================================
;  PLAYER UPDATE  (once per frame from main loop)
;  TEMPORARY heartbeat: tints the border each frame to prove the frame
;  flag + main loop are alive. Replaced by real input/movement in Task 4.
; =====================================================================

; ---------------------------------------------------------------------
; player_update: state dispatcher. ALIVE -> normal play; EXPLODE ->
; frozen+explosion+countdown then respawn/game-over; INVULN -> play+blink.
; ---------------------------------------------------------------------
player_update
        ; border flash countdown (game over feedback)
        lda flashTimer
        beq pu_disp
        dec flashTimer
        bne pu_disp
        lda #0
        sta BORDER
pu_disp
        lda playerState
        bne pu_not_alive
        jmp pu_normal_play      ; ALIVE: normal play (ends in rts)
pu_not_alive
        cmp #PS_INVULN
        beq pu_invuln
        ; PS_EXPLODE: frozen, explode, count down
        lda #$ff
        sta keyrow7             ; freeze firing during explosion (update_bullets reads keyrow7)
        jsr player_blast
        dec playerTimer
        beq pu_explode_end
        rts
pu_explode_end
        lda lives
        beq pu_gameover
        jsr player_respawn
        rts
pu_gameover
        jsr score_insert         ; record the run before tearing the game down
        jsr clear_actors         ; park all 16 virtual sprite slots
        lda #0
        sta SPENA                ; blank all hardware sprites (starfield + GAME OVER only)
        ; (HUD band is wiped on the first over_update frame, not here: draw_hud
        ;  still runs later in this same frame and would re-stamp the digits)
        lda #2                   ; red border flash on death
        sta BORDER
        lda #20
        sta flashTimer
        lda #OVER_FRAMES
        sta overTimer
        lda #GS_OVER
        sta gameState
        rts
pu_invuln
        jsr pu_normal_play      ; can move/fire while invulnerable
        jsr pu_blink
        dec playerTimer
        bne pu_inv_ret
        lda #PS_ALIVE
        sta playerState
        lda SPENA               ; ensure sprite on
        ora #%00000001
        sta SPENA
pu_inv_ret
        rts

pu_normal_play
        ; --- scan keyboard matrix rows ---
        lda #$ef
        sta $dc00                ; select row PA4 (I,J,K)
        lda $dc01
        sta keyrow4
        lda #$df
        sta $dc00                ; select row PA5 (L)
        lda $dc01
        sta keyrow5
        lda #$7f
        sta $dc00                ; select row PA7 (space)
        lda $dc01
        sta keyrow7

        ; --- vertical: I (bit1)=up, K (bit5)=down ---
        lda keyrow4
        and #%00000010
        bne pu_not_up
        lda player_y
        sec
        sbc shipSpeed
        sta player_y
pu_not_up
        lda keyrow4
        and #%00100000
        bne pu_not_down
        lda player_y
        clc
        adc shipSpeed
        sta player_y
pu_not_down

        ; --- horizontal: J (row4 bit2)=left, L (row5 bit2)=right ---
        lda keyrow4
        and #%00000100
        bne pu_not_left
        lda player_x
        sec
        sbc shipSpeed
        sta player_x
        lda player_x_hi
        sbc #0
        sta player_x_hi
pu_not_left
        lda keyrow5
        and #%00000100
        bne pu_not_right
        lda player_x
        clc
        adc shipSpeed
        sta player_x
        lda player_x_hi
        adc #0
        sta player_x_hi
pu_not_right

        jsr clamp_player
        jsr write_player_sprite
        jsr ship_shape
        rts

; blink sprite 0 by toggling SPENA bit 0 on (playerTimer & 4)
pu_blink
        lda playerTimer
        and #%00000100
        beq pb_show
        lda SPENA
        and #%11111110
        sta SPENA
        rts
pb_show
        lda SPENA
        ora #%00000001
        sta SPENA
        rts

; player_blast: explosion shape for the ship, from playerTimer (24..1).
player_blast
        lda playerTimer
        lsr
        bne pbl_ok
        lda #1
pbl_ok  jsr blast_shape
        sta BUF_A+$3f8
        sta BUF_B+$3f8
        rts

; respawn player at start, become invulnerable
player_respawn
        lda #PLAYER_PTR
        sta BUF_A+$3f8
        sta BUF_B+$3f8
        lda #60
        sta player_x
        lda #0
        sta player_x_hi
        lda #120
        sta player_y
        jsr terr_middle
        lda #PS_INVULN
        sta playerState
        lda #INVULN_FRAMES
        sta playerTimer
        lda SPENA
        ora #%00000001
        sta SPENA
        jsr write_player_sprite
        rts

; player_hit: only acts when ALIVE. lose a life, start explosion.
player_hit
        lda playerState
        bne ph_ret
        lda pwShield
        beq ph_hurt
        jmp shield_break
ph_hurt dec lives
        jsr power_loss
        lda #PS_EXPLODE
        sta playerState
        lda #PEXPLODE_FRAMES
        sta playerTimer
        jsr sfx_hit
ph_ret
        rts

; cph_overlap: bounding box between the PLAYER and virtual slot X.
; C set = overlap. Uses chDlo/chDhi scratch.
cph_overlap
        lda vsXlo,x             ; 16-bit dX = slotX - player_x
        sec
        sbc player_x
        sta chDlo
        lda vsXhi,x
        sbc player_x_hi
        sta chDhi
        bpl co_xpos
        lda #0
        sec
        sbc chDlo
        sta chDlo
        lda #0
        sbc chDhi
        sta chDhi
co_xpos
        lda chDhi
        bne co_no
        lda chDlo
        cmp cphW
        bcs co_no
        lda vsY,x               ; 8-bit |dY|
        sec
        sbc player_y
        bpl co_ypos
        eor #$ff
        clc
        adc #1
co_ypos
        cmp cphH
        bcs co_no
        sec                     ; overlap
        rts
co_no
        clc
        rts

; ---------------------------------------------------------------------
; check_player_hit: only when ALIVE. Test player vs enemy bullets
; (11..14) and enemy bodies (6..10). On hit -> despawn/explode source,
; call player_hit, return (one hit/frame).
; ---------------------------------------------------------------------
check_player_hit
        lda playerState
        bne cph_ret             ; only when ALIVE (0)
        lda #BHITW
        sta cphW
        lda #BHITH
        sta cphH
        ldx #11                 ; (a) enemy bullets
cph_eb
        cpx #15
        bcs cph_enemies
        lda vsActive,x
        beq cph_eb_next
        lda vsState,x
        bne cph_eb_next
        jsr cph_overlap
        bcc cph_eb_next
        jsr ue_despawn          ; enemy bullet gone
        jsr player_hit
        rts
cph_eb_next
        inx
        jmp cph_eb
cph_enemies
        lda #PHITW
        sta cphW
        lda #PHITH
        sta cphH
        ldx #6                  ; (b) enemy bodies
cph_en
        cpx #11
        bcs cph_ret
        lda vsActive,x
        beq cph_en_next
        lda vsState,x
        bne cph_en_next         ; already exploding
        jsr cph_overlap
        bcc cph_en_next
        lda bossState
        beq cph_en_kamikaze     ; no boss -> explode enemy
        ; boss piece is solid: damage the player, leave the piece
        jsr player_hit
        rts
cph_en_kamikaze
        ; kamikaze: explode enemy + hit player
        lda #1
        sta vsState,x
        lda #EXPLODE_FRAMES
        sta vsExplodeTimer,x
        lda #1                  ; white
        sta vsColor,x
        txa
        tay
        jsr ne_burn
        jsr player_hit
        rts
cph_en_next
        inx
        jmp cph_en
cph_ret
        rts

; ---------------------------------------------------------------------
; clear_actors: park all 16 virtual sprite slots (vsActive=0, vsY=255).
; Called from pu_gameover when entering GS_OVER.
; ---------------------------------------------------------------------
clear_actors
        ldx #0
ca_loop cpx #NSLOTS
        bcs ca_done
        lda #0
        sta vsActive,x
        lda #255
        sta vsY,x
        inx
        jmp ca_loop
ca_done rts

; ---------------------------------------------------------------------
; score_insert: place the finished run's score into the top-5 table.
; hiScores = 5 entries x 3-byte BCD (lo,mid,hi), entry 0 = rank 1.
; Strictly-greater wins the slot; a tie ranks below the older equal
; entry. Sets newRank = 0..4 (inserted rank) or $ff (didn't place).
; Clobbers A/X/Y. Main-line only (no IRQ-shared state).
; ---------------------------------------------------------------------
score_insert
        lda #$ff
        sta newRank
        ldy #0                  ; byte offset of entry under test (0,3,6,9,12)
        ldx #0                  ; rank index 0..4
si_find
        lda score+2             ; compare high BCD byte first
        cmp hiScores+2,y
        bcc si_next             ; score < entry -> try the next rank down
        bne si_insert           ; score > entry -> insert at this rank
        lda score+1
        cmp hiScores+1,y
        bcc si_next
        bne si_insert
        lda score+0
        cmp hiScores+0,y
        bcc si_next
        beq si_next             ; full tie -> ranks below the older score
        bne si_insert           ; low byte greater -> insert
si_next
        iny
        iny
        iny
        inx
        cpx #HS_COUNT
        bne si_find
        rts                     ; beaten by all 5 -> newRank stays $ff
si_insert
        stx newRank
        sty siStop
        ; shift lower ranks down one slot: entry[dst] = entry[dst-3],
        ; dst walking 12,9,6,... until it reaches the insertion offset
        ldx #(HS_COUNT-1)*3
si_shift
        cpx siStop
        beq si_store            ; reached the insertion slot -> stop shifting
        lda hiScores-3+0,x
        sta hiScores+0,x
        lda hiScores-3+1,x
        sta hiScores+1,x
        lda hiScores-3+2,x
        sta hiScores+2,x
        dex
        dex
        dex
        jmp si_shift
si_store
        lda score+0             ; Y still holds the insertion offset
        sta hiScores+0,y
        lda score+1
        sta hiScores+1,y
        lda score+2
        sta hiScores+2,y
        rts

; --- clamp player_x to [24,320], player_y to [70,229] ---
clamp_player
        ; Y low bound 70
        lda player_y
        cmp #70
        bcs cy_hi
        lda #70
        sta player_y
        jmp cx
cy_hi
        cmp #230                 ; >=230 -> clamp to 229
        bcc cx
        lda #229
        sta player_y
cx
        ; X low bound 24 (only possible when hi==0)
        lda player_x_hi
        bne cx_high
        lda player_x
        cmp #24
        bcs cx_done
        lda #24
        sta player_x
        jmp cx_done
cx_high
        ; hi>=1: clamp to max 320 ($140)
        lda player_x_hi
        cmp #2
        bcs cx_max               ; hi>=2 -> over max
        lda player_x             ; hi==1
        cmp #$41                 ; lo>$40 -> over max (320=$140)
        bcc cx_done
cx_max
        lda #$40
        sta player_x
        lda #1
        sta player_x_hi
cx_done
        rts

; --- write player_x/player_y to sprite 0 registers ---
write_player_sprite
        lda player_x
        sta $d000
        lda player_y
        sta $d001
        sei
        lda $d010
        and #%11111110           ; clear sprite 0 MSB
        ldx player_x_hi
        beq wps_done
        ora #%00000001
wps_done
        sta $d010
        cli
        rts

; park hardware sprites 1-7 below the screen (Y=$ff) so unused ones don't show stale data
park_mux_sprites
        lda #$ff                ; $f8 would show the top 2 rows of a tall shape
        sta $d003
        sta $d005
        sta $d007
        sta $d009
        sta $d00b
        sta $d00d
        sta $d00f
        rts

; =====================================================================
;  SORT_SPRITES: insertion-sort sortIdx[0..15] ascending by vsY[sortIdx[i]]
;  Outer index kept in ss_x (memory) to avoid X clobbering across inner loop.
; =====================================================================
sort_sprites
        ; --- flicker fairness: rotate sortIdx left by 1 each frame before
        ;     sorting. The insertion sort below is STABLE (stops on ==), so
        ;     this only permutes the order of EQUAL-Y entries -> on a band that
        ;     overflows the 7 mux-able hw slots, a different entry can be the one
        ;     build_schedule drops each frame. Only a partial remedy: an entry
        ;     higher up can cancel the rotation (the same ones stay hidden). ---
        lda sortIdx             ; save sortIdx[0]
        sta tmpSlot
        ldx #0
fk_rot
        lda sortIdx+1,x         ; sortIdx[i] = sortIdx[i+1]
        sta sortIdx,x
        inx
        cpx #NSLOTS-1
        bne fk_rot
        lda tmpSlot
        sta sortIdx+NSLOTS-1    ; old [0] -> last
        lda #1
        sta ss_x
ss_outer
        ldx ss_x
        lda sortIdx,x
        sta tmpSlot
        tay
        lda vsY,y
        sta sortKey
ss_inner
        ldy sortIdx-1,x
        lda vsY,y
        cmp sortKey
        bcc ss_place
        beq ss_place
        tya
        sta sortIdx,x
        dex
        bne ss_inner
ss_place
        lda tmpSlot
        sta sortIdx,x
        inc ss_x
        lda ss_x
        cmp #NSLOTS
        bcc ss_outer
        rts

; =====================================================================
;  BUILD_SCHEDULE: emit active sprites from sortIdx (Y order) into the
;  BACK schedule buffer, set schCount, swap schFront.
; =====================================================================
build_schedule
        lda schFront
        eor #1
        sta schBack
        ; write index -> schBackBase (base = 0 or 16)
        ldx #0
        lda schBack
        beq bs_base0
        ldx #NSLOTS
bs_base0
        stx schBackBase
        stx bsBase
        ldy #0                  ; sortIdx position 0..15
bs_loop
        cpy #NSLOTS
        bcs bs_end
        lda sortIdx,y
        sta tmpSlot             ; slot
        sty sortJ               ; save sortIdx position
        ldx tmpSlot
        lda vsActive,x
        beq bs_skip
        ; --- capacity guard: the round-robin mux reuses each hw sprite 7
        ;     emit-slots later. Don't emit if the sprite emitted 7 ago is
        ;     still on screen (Y gap < SPRSPAN); that would overwrite a
        ;     visible sprite. Cleanly DROP the overflow instead. Once >7
        ;     active fall in one SPRSPAN-line band, the surplus is skipped; the
        ;     player's own shots go first (bs_full below). ---
bs_room
        lda schBackBase
        sec
        sbc bsBase              ; emitted so far this frame
        cmp #7
        bcc bs_emit             ; <7 emitted -> a hw slot is free
        lda schBackBase
        sec
        sbc #7
        tay                     ; Y = index of entry emitted 7 ago
        lda vsY,x               ; thisY (>= schY[7ago], Y-ascending)
        sec
        sbc schY,y
        cmp #SPRSPAN
        bcc bs_full             ; gap too small -> hw still busy -> make room or DROP
bs_emit
        ; src slot = X (tmpSlot); dst = schBackBase
        ldy schBackBase
        lda vsY,x
        sta schY,y
        lda vsXlo,x
        sta schXlo,y
        lda vsXhi,x
        sta schXhi,y
        lda vsColor,x
        sta schColor,y
        lda vsPtr,x
        sta schPtr,y
        inc schBackBase
bs_skip
        ldy sortJ
        iny
        jmp bs_loop
bs_end
        ; count = schBackBase - base
        lda schBackBase
        ldx schBack
        beq bs_cnt0
        sec
        sbc #NSLOTS
bs_cnt0
        ldx schBack
        sta schCount,x
        ; swap front
        lda schBack
        sta schFront
        rts

; no hw sprite left for slot X. Hide a plain player shot rather than an enemy,
; a boss piece or an enemy bullet: drop one of the last 7 entries and retry.
; Which shot goes alternates every frame, so shots flicker instead of vanishing.
bs_full
        lda vsPtr,x
        cmp #SPR_SIDE
        beq bs_drop
        lda pwSpread
        beq bs_plain
        lda #7
        sta bsTry
        ldy schBackBase
bs_side dey
        lda schPtr,y
        cmp #SPR_SIDE
        beq bs_shift
        dec bsTry
        bne bs_side
bs_plain
        lda #7
        sta bsTry
        lda schBack
        beq bs_newer
        lda schBackBase
        sec                     ; even to make room for another shot
        sbc #7
        tay
bs_old  lda schPtr,y
        cmp #SPR_SHOT
        beq bs_shift
        iny
        dec bsTry
        bne bs_old
        beq bs_drop
bs_newer
        cpx #6
        bcc bs_drop
        ldy schBackBase
bs_find dey
        lda schPtr,y
        cmp #SPR_SHOT
        beq bs_shift
        dec bsTry
        bne bs_find
bs_drop lda bossState
        beq bs_leave
        cpx #6
        bcc bs_leave
        cpx #11
        bcs bs_leave
        lda schBack
        sta bsNth
        lda #255
        sta bsHit
        lda #7
        sta bsTry
        ldy schBackBase
bs_eb   dey
        lda schPtr,y
        cmp #SPR_EBUL
        bne bs_en
        sty bsHit
        dec bsNth
        bmi bs_shift
bs_en   dec bsTry
        bne bs_eb
        ldy bsHit
        bpl bs_shift
bs_leave
        jmp bs_skip
bs_shift
        iny
        cpy schBackBase
        bcs bs_shut
        lda schY,y
        sta schY-1,y
        lda schXlo,y
        sta schXlo-1,y
        lda schXhi,y
        sta schXhi-1,y
        lda schColor,y
        sta schColor-1,y
        lda schPtr,y
        sta schPtr-1,y
        jmp bs_shift
bs_shut dec schBackBase
        jmp bs_room

; update_bullets: edge-based firing with charge state; move live bullets
; right; despawn past the right edge (X > 344 = $158).
update_bullets
        ; --- exploding player: no fire, reset charge, normal ship color ---
        lda playerState
        cmp #PS_EXPLODE
        bne ub_input
        lda #0
        sta chargeTimer
        sta prevSpace
        jsr restore_ship_color
        jmp ub_move
ub_input
        lda keyrow7
        and #%00010000          ; Space, active-low: 0 = DOWN
        bne ub_up
        ; ---- Space DOWN this frame ----
        lda prevSpace
        bne ub_hold             ; already down -> charging
        jsr fire_normal_shot    ; rising edge -> one shot now
        lda #0
        sta chargeTimer
        jmp ub_downend
ub_hold
        lda chargeTimer
        cmp #CHARGE_MAX
        bcs ub_downend          ; capped
        inc chargeTimer
        lda chargeTimer
        cmp #CHARGE_THRESHOLD
        bne ub_downend
        jsr sfx_ready
ub_downend
        lda #1
        sta prevSpace
        jsr charge_feedback
        jmp ub_move
ub_up
        ; ---- Space UP this frame ----
        lda prevSpace
        beq ub_move             ; was already up -> nothing to do
        lda chargeTimer
        cmp #CHARGE_THRESHOLD
        bcc ub_upclear          ; not enough charge -> no beam
        jsr fire_beam
ub_upclear
        lda #0
        sta chargeTimer
        sta prevSpace
        jsr restore_ship_color
        jmp ub_move
ub_move
        ; move all live bullets (slots 0..5) right by SHOT_SPEED; despawn past $158
        ldx #0
ub_mloop
        cpx #6
        bcs ub_done
        lda vsActive,x
        beq ub_mnext
        lda vsVY,x
        beq ub_right
        clc
        adc vsY,x
        sta vsY,x
        cmp #68
        bcc ub_kill
        cmp #240
        bcs ub_kill
        dec vsExplodeTimer,x
        beq ub_kill
ub_right
        lda vsXlo,x
        clc
        adc #SHOT_SPEED
        sta vsXlo,x
        lda vsXhi,x
        adc #0
        sta vsXhi,x
        ; despawn if X > 344 ($158): hi>=2, or (hi==1 and lo>=$59)
        lda vsXhi,x
        cmp #2
        bcs ub_kill
        cmp #1
        bcc ub_mnext            ; hi==0 -> on screen
        lda vsXlo,x
        cmp #$59
        bcc ub_mnext
ub_kill
        lda #0
        sta vsActive,x
        lda #0
        sta vsExpand,x
        lda #255
        sta vsY,x               ; park (sorts last)
ub_mnext
        inx
        jmp ub_mloop
ub_done
        rts

; spawn_player_bullet: find free slot 0..5, spawn at ship nose using
; bulColor / bulExpand. Plays sfx_fire. No-op if no free slot.
spawn_player_bullet
        ldx #0
spb_find
        cpx #6
        bcs spb_full
        lda vsActive,x
        beq spb_do
        inx
        jmp spb_find
spb_do
        lda player_x
        clc
        adc #24
        sta vsXlo,x
        lda player_x_hi
        adc #0
        sta vsXhi,x
        lda player_y
        clc
        adc #8
        sta vsY,x
        lda bulColor
        sta vsColor,x
        lda bulExpand
        sta vsExpand,x
        clc
        adc #SPR_SHOT           ; SPR_BEAM is the next block
        sta vsPtr,x
        lda #1
        sta vsActive,x
        lda #0
        sta vsVY,x
        lda bulExpand
        beq spb_shot
        jmp sfx_beam
spb_shot
        jsr sfx_fire
spb_none
        rts
spb_full
        jmp take_side

fire_normal_shot
        lda #7                  ; yellow
        sta bulColor
        lda #0
        sta bulExpand
        jsr spawn_player_bullet
        jmp spread_shots

fire_beam
        lda #BEAM_COLOR
        sta bulColor
        lda #1
        sta bulExpand
        jsr spawn_player_bullet
        rts

; charge_feedback: pulse SP0COL while charging, steady READY at threshold.
charge_feedback
        lda chargeTimer
        cmp #CHARGE_THRESHOLD
        bcs cf_ready
        lda chargeTimer
        and #%00001000          ; ~8-frame pulse
        bne cf_alt
        lda #SHIP_COLOR_NORMAL
        sta SP0COL
        rts
cf_alt
        lda #SHIP_COLOR_CHARGE
        sta SP0COL
        rts
cf_ready
        lda #SHIP_COLOR_READY
        sta SP0COL
        rts

restore_ship_color
        lda #SHIP_COLOR_NORMAL
        sta SP0COL
        rts

; ---------------------------------------------------------------------
; check_hits: each live bullet (0..5) vs each alive enemy (6..10).
; bounding box |dX|<HITW and |dY|<HITH -> bullet despawns, enemy explodes.
; X = bullet slot, Y = enemy slot.
; ---------------------------------------------------------------------
check_hits
        ldx #0
ch_bloop
        cpx #6
        bcc ch_notdone1
        jmp ch_done
ch_notdone1
        lda vsActive,x
        bne ch_notbnext1
        jmp ch_bnext
ch_notbnext1
        ldy #6
ch_eloop
        cpy #11
        bcc ch_notbnext2
        jmp ch_bnext
ch_notbnext2
        lda vsActive,y
        bne ch_notenext1
        jmp ch_enext
ch_notenext1
        lda vsState,y
        beq ch_state0
        jmp ch_enext            ; enemy already exploding
ch_state0
        ; --- 16-bit dX = enemyX - bulletX ---
        lda vsXlo,y
        sec
        sbc vsXlo,x
        sta chDlo
        lda vsXhi,y
        sbc vsXhi,x
        sta chDhi
        bpl ch_xpos             ; dX >= 0
        ; negate 16-bit
        lda #0
        sec
        sbc chDlo
        sta chDlo
        lda #0
        sbc chDhi
        sta chDhi
ch_xpos
        lda chDhi
        bne ch_enext            ; |dX| >= 256 -> no hit
        lda chDlo
        cmp #HITW
        bcs ch_enext            ; |dX| >= HITW -> no hit
        ; --- 8-bit |dY| = |enemyY - bulletY| ---
        lda vsY,y
        sec
        sbc vsY,x
        bpl ch_ypos
        eor #$ff
        clc
        adc #1                  ; two's complement abs
ch_ypos
        cmp #HITH
        bcs ch_enext            ; |dY| >= HITH -> no hit
        ; --- HIT ---
        lda bossState
        beq ch_enemy
        jsr boss_hit            ; damage by weak point; uses up the bullet
        jmp ch_bnext
ch_enemy
        jsr new_hit
        bcc ch_kill
        beq ch_enext
        lda #0
        beq ch_used
ch_kill
        jsr kill_enemy_y        ; explode enemy Y + score
        lda vsExpand,x
        bne ch_enext
ch_used sta vsActive,x
        lda #255
        sta vsY,x
        jmp ch_bnext            ; this bullet consumed -> next bullet
ch_enext
        iny
        jmp ch_eloop
ch_bnext
        inx
        jmp ch_bloop
ch_done
        rts

; kill_enemy_y: Y = enemy slot. Explode + SFX, then combo_kill (points, pickup).
; Preserves X and Y.
kill_enemy_y
        lda #1
        sta vsState,y
        lda #EXPLODE_FRAMES
        sta vsExplodeTimer,y
        lda #EXPLODE_COLOR
        sta vsColor,y
        jsr ne_burn
        lda vsPattern,y
        jsr ne_bang
        jmp combo_kill

; =====================================================================
;  SCROLL STEP  (once per frame)
;  - always: build a slice of the back buffer
;  - fine_x 7..1: just decrement and set $D016
;  - fine_x 0:    flip buffers, reset fine to 7, reset build_row
; =====================================================================
scroll_step
        jsr build_back_slice        ; spread the heavy work every frame

        dec fine_x
        bpl just_set_fine           ; fine_x still 0..6 -> set $D016

        ; --- coarse frame: flip to freshly-built back buffer ----------
        jsr flip_buffers
        jsr shift_color_ram         ; bring color RAM in line (sliced below*)
        jsr inject_color_column     ; new right-edge color column
        jsr advance_map             ; consume one map column

        lda #7
        sta fine_x
        lda #2
        sta build_row

just_set_fine
        rts

; =====================================================================
;  BUILD BACK SLICE
;  Build ROWS_PER_FRAME rows of the back buffer as:
;     back[row][0..38] = front[row][1..39]      (shift left one col)
;     back[row][39]    = map column tile for row (fresh right edge)
;  build_row tracks progress 0..24 across the char-step.
; =====================================================================
build_back_slice
        lda #ROWS_PER_FRAME
        sta rpf_left
bbs_loop
        ldx build_row
        cpx #25
        bcs bbs_done                ; all 25 rows built this char-step

        ; zp_fsrc = front row base, zp_bdst = back row base
        jsr front_row_addr          ; uses X = build_row
        jsr back_row_addr           ; uses X = build_row

        ; back[0..38] = front[1..39]
        ldx #0
bbs_col
        ldy bbs_srcidx,x            ; y = col+1  (1..39)
        lda (zp_fsrc),y
        ldy bbs_dstidx,x            ; y = col    (0..38)
        sta (zp_bdst),y
        inx
        cpx #39
        bne bbs_col

        ; back[39] = cached right-edge tile for this row
        ldx build_row
        lda map_rightcol_cache,x
        ldy #39
        sta (zp_bdst),y

        inc build_row
        dec rpf_left
        bne bbs_loop
bbs_done
        rts

rpf_left !byte ROWS_PER_FRAME

; index tables for the column copy (avoids inx/iny juggling above)
bbs_srcidx !for c,0,38 { !byte c+1 }
bbs_dstidx !for c,0,38 { !byte c }

; =====================================================================
;  FLIP BUFFERS: point VIC at the back buffer, swap front/back flag
; =====================================================================
flip_buffers
        lda front_is_a
        beq fb_make_a_front         ; currently B front -> make A front
        ; A is front -> show B
        lda #D18_B
        sta VICMEM
        lda #0
        sta front_is_a
        rts
fb_make_a_front
        lda #D18_A
        sta VICMEM
        lda #1
        sta front_is_a
        rts

; =====================================================================
;  ADDRESS HELPERS
;  front_row_addr: zp_fsrc = (front buffer) + row*40, row in X
;  back_row_addr:  zp_bdst = (back  buffer) + row*40, row in X
; =====================================================================
front_row_addr
        lda front_is_a
        bne fra_a
        ; front = B
        lda bufb_lo,x
        sta zp_fsrc
        lda bufb_hi,x
        sta zp_fsrc+1
        rts
fra_a
        lda bufa_lo,x
        sta zp_fsrc
        lda bufa_hi,x
        sta zp_fsrc+1
        rts

back_row_addr
        lda front_is_a
        bne bra_back_is_b
        ; front = B -> back = A
        lda bufa_lo,x
        sta zp_bdst
        lda bufa_hi,x
        sta zp_bdst+1
        rts
bra_back_is_b
        lda bufb_lo,x
        sta zp_bdst
        lda bufb_hi,x
        sta zp_bdst+1
        rts

; =====================================================================
;  COLOR RAM SHIFT  (sliced)  -- not needed: colors are fixed per row, rock uses only BGCOL1/2
;  For now color is uniform per tile, so we don't truly need to shift;
;  we keep a stub that maintains a static colored floor/sky split.
; =====================================================================
shift_color_ram
        rts                         ; (stage 1.5: color handled statically)

inject_color_column
        rts

; =====================================================================
;  MAP ADVANCE + RIGHT-COLUMN CACHE
;  We cache the 25 tiles of the column that will appear on the right edge
;  so build_back_slice can read them by row index cheaply.
; =====================================================================
advance_map
        jsr terr_visible
        jsr tu_draw
        ; advance zp_map by 25 (one column), wrap at map_end
        clc
        lda zp_map
        adc #25
        sta zp_map
        lda zp_map+1
        adc #0
        sta zp_map+1
        lda zp_map+1
        cmp #>map_end
        bcc am_cache
        bne am_wrap
        lda zp_map
        cmp #<map_end
        bcc am_cache
am_wrap
        lda #<map_data
        sta zp_map
        lda #>map_data
        sta zp_map+1
am_cache
        jsr cache_right_column
        rts

cache_right_column
        ldy #24
crc_loop
        lda (zp_map),y
        sta map_rightcol_cache,y
        dey
        bpl crc_loop
        jmp terr_column

map_rightcol_cache
        !fill 25, 0

; =====================================================================
;  INITIAL FILL: BUF_A from first 40 map columns; cache col 40
; =====================================================================
fill_front_from_map
        jsr terr_reset
        lda #<map_data
        sta zp_map
        lda #>map_data
        sta zp_map+1

        lda #0
        sta ff_col
ff_col_loop
        lda #0
        sta ff_row
ff_row_loop
        ldx ff_row
        lda bufa_lo,x
        sta zp_dst
        lda bufa_hi,x
        sta zp_dst+1
        lda zp_dst
        clc
        adc ff_col
        sta zp_dst
        bcc ff_nohi
        inc zp_dst+1
ff_nohi
        ldy ff_row
        lda (zp_map),y
        ldy #0
        sta (zp_dst),y

        ; color RAM: static sky/floor split
        ldx ff_row
        lda crow_lo,x
        sta zp_dst
        lda crow_hi,x
        sta zp_dst+1
        lda zp_dst
        clc
        adc ff_col
        sta zp_dst
        bcc ff_cnohi
        inc zp_dst+1
ff_cnohi
        ldx ff_row
        lda floor_color_tbl,x
        ldy #0
        sta (zp_dst),y

        inc ff_row
        lda ff_row
        cmp #25
        bne ff_row_loop

        clc
        lda zp_map
        adc #25
        sta zp_map
        lda zp_map+1
        adc #0
        sta zp_map+1

        inc ff_col
        lda ff_col
        cmp #40
        bne ff_col_loop

        jsr cache_right_column      ; cache column 40 for first right edge
        rts
ff_col !byte 0
ff_row !byte 0

; =====================================================================
;  COPY BUFFER A -> BUFFER B  (one-time at init so both start equal)
; =====================================================================
copy_a_to_b
        lda #<BUF_A
        sta zp_fsrc
        lda #>BUF_A
        sta zp_fsrc+1
        lda #<BUF_B
        sta zp_bdst
        lda #>BUF_B
        sta zp_bdst+1
        ldx #4                      ; 4 pages covers 1000 bytes (+pad)
        ldy #0
cab_loop
        lda (zp_fsrc),y
        sta (zp_bdst),y
        iny
        bne cab_loop
        inc zp_fsrc+1
        inc zp_bdst+1
        dex
        bne cab_loop
        rts

; =====================================================================
;  SPRITE INIT  (one-time)
;   sprite 0 = player ship (multicolor), sprites 1-7 = the multiplexer (multicolor)
;   pointers MUST be set in BOTH screen buffers.
; =====================================================================
SPENA   = $d015              ; sprite enable
SPMC    = $d01c              ; sprite multicolor select
XXPAND  = $d01d              ; sprite X expand
YXPAND  = $d017              ; sprite Y expand
SPBGPR  = $d01b              ; sprite-background priority
SPMC0   = $d025              ; shared sprite multicolor 0
SPMC1   = $d026              ; shared sprite multicolor 1
SP0COL  = $d027              ; sprite 0 color
SP1COL  = $d028              ; sprite 1 color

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

init_sprites
        ; --- sprite 0 (player) pointer in both buffers ---
        lda #PLAYER_PTR             ; 208 = $3400/64
        sta BUF_A+$3f8
        sta BUF_B+$3f8
        ; --- sprites 1..7 start on a valid shape, both buffers ---
        lda #SPR_SHOT
        ldx #1
ip_loop
        sta BUF_A+$3f8,x
        sta BUF_B+$3f8,x
        inx
        cpx #8
        bne ip_loop

        lda #%11111111              ; enable all 8 sprites
        sta SPENA
        lda #%11111111              ; all sprites multicolor
        sta SPMC
        ; --- no expansion, sprites in front of background ---
        lda #0
        sta XXPAND
        sta YXPAND
        sta SPBGPR

        ; --- colors (terr_colors sets BGCOL1/2 again for each stage) ---
        lda #1               ; hull = white
        sta SP0COL
        lda #7               ; shared MC0 = yellow (engine)
        sta SPMC0
        lda #2               ; shared MC1 = red (cockpit)
        sta SPMC1
        lda #7               ; sprite 1 default color (yellow)
        sta SP1COL

        ; --- CIA1 data direction for keyboard scan (defensive) ---
        lda #$ff
        sta $dc02            ; port A all output (row select)
        lda #$00
        sta $dc03            ; port B all input (column read)

        ; --- start position comes from player_x/player_y vars ---
        jsr write_player_sprite
        rts

; =====================================================================
;  COLORS
; =====================================================================
set_colors
        lda #6
        sta BGCOL0
        lda #14
        sta BGCOL1
        lda #11
        sta BGCOL2
        rts

; =====================================================================
;  CHARSET (tiles 0-3, digits, letters, HUD signs, rock)
; =====================================================================
build_charset
        lda #<CHARSET
        sta zp_dst
        lda #>CHARSET
        sta zp_dst+1
        ldx #8
        ldy #0
bc_clear
        lda #0
        sta (zp_dst),y
        iny
        bne bc_clear
        inc zp_dst+1
        dex
        bne bc_clear

        lda #%00010000
        sta CHARSET + 1*8 + 3

        ldx #0
bc_block
        lda #%11111111
        sta CHARSET + 2*8, x
        inx
        cpx #8
        bne bc_block

        lda #%10101010
        sta CHARSET + 3*8 + 0
        sta CHARSET + 3*8 + 1
        sta CHARSET + 3*8 + 2
        sta CHARSET + 3*8 + 3
        lda #%11111111
        sta CHARSET + 3*8 + 4
        sta CHARSET + 3*8 + 5
        sta CHARSET + 3*8 + 6
        sta CHARSET + 3*8 + 7

        ; --- digit glyphs 0-9 at screen codes 16..25 ---
        ldx #0
bc_dig
        lda digit_glyphs,x
        sta CHARSET + DIGIT_BASE*8, x
        inx
        cpx #80
        bne bc_dig
        ; --- letter glyphs at screen codes 26.. (S c o r e h i p s l f t :) ---
        ldx #0
bc_let
        lda letter_glyphs,x
        sta CHARSET + 26*8, x
        inx
        cpx #104
        bne bc_let
        ; --- uppercase glyphs at codes 39..52 (A E F G I M O P R T V C B, bar) ---
        ldx #0
bc_upper
        lda upper_glyphs,x
        sta CHARSET + 39*8, x
        inx
        cpx #144
        bne bc_upper
        jmp terr_tiles

; sid_init: master volume max, all gates off, clear sfx timers
sid_init
        lda #$0f
        sta $d418               ; volume 15, no filter
        lda #0
        sta $d404               ; V1 control (gate off)
        sta $d40b               ; V2 control
        sta $d412               ; V3 control
        sta sfxTimer+0
        sta sfxTimer+1
        sta sfxTimer+2
        sta sfxNow
        rts

; sound_voice: advance one voice (X = 0,1,2). Sweep freq, write SID, gate
; off when the timer expires. Uses $fd/$fe as the SID voice pointer.
sound_voice
        lda sfxTimer,x
        bne sv_active
        rts                     ; idle
sv_active
        lda sidbase_lo,x
        sta $fd
        lda #$d4
        sta $fe
        clc
        lda sfxFreqLo,x
        adc sfxSweepLo,x
        sta sfxFreqLo,x
        ldy #0
        sta ($fd),y             ; SID freq lo
        lda sfxFreqHi,x
        adc sfxSweepHi,x
        sta sfxFreqHi,x
        ldy #1
        sta ($fd),y             ; SID freq hi
        dec sfxTimer,x
        bne sv_ret
        lda sfxRelease,x        ; timer hit 0 -> gate off (release)
        ldy #4
        sta ($fd),y
sv_ret
        rts

; sound_update: music tick + the single shared SFX voice (V3).
; (All SFX live on V3 since the music owns V1/V2 — see music block.)
sound_update
        jsr music_tick
        ldx #2
        jsr sound_voice
        jmp sfx_next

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
        stx sfxSaveX
        sty sfxSaveY
        tay
        lda sfPrio,y
        cmp sfxNow
        bcc sp_out
        sta sfxNow
        ldx sfFirst,y
        jsr sfx_step
sp_out  ldx sfxSaveX
        ldy sfxSaveY
        rts

; sfx_next: every frame. When a step is over, start the next one.
sfx_next
        lda sfxTimer+2
        bne sn_ret
        lda sfxNow
        beq sn_ret
        ldx sfxPos
        inx
        lda stLen,x
        bne sfx_step
        sta sfxNow
sn_ret  rts

; sfx_step: start step X.
sfx_step
        stx sfxPos
        lda stSwLo,x
        sta sfxSweepLo+2
        lda stSwHi,x
        sta sfxSweepHi+2
        lda #0
        sta sfxFreqLo+2
        sta $d40e
        lda stFreq,x
        sta sfxFreqHi+2
        sta $d40f
        lda stLen,x
        sta sfxTimer+2
        lda stEnv,x
        cmp #SF_ON
        beq ss_on
        sta $d413
        lda #0
        sta $d414
        sta $d410
        lda #8
        sta $d411
        lda stWave,x
        sta $d412
ss_on   ldy stEnv+1,x
        lda stWave,x
        cpy #SF_ON
        bne ss_rel
        ora #1
ss_rel  sta sfxRelease+2
        ora #1
        sta $d412
        rts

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
bufa_lo  !for row,0,24 { !byte <(BUF_A + row*40) }
bufa_hi  !for row,0,24 { !byte >(BUF_A + row*40) }
bufb_lo  !for row,0,24 { !byte <(BUF_B + row*40) }
bufb_hi  !for row,0,24 { !byte >(BUF_B + row*40) }
crow_lo  !for row,0,24 { !byte <(COLORRAM + row*40) }
crow_hi  !for row,0,24 { !byte >(COLORRAM + row*40) }

; static color per row: glow of pods and lamps, yellow blocks, ground
floor_color_tbl
        !for row,0,24 {
            !if row >= 23 { !byte 8 } else {
                !if row = 22 { !byte 15 } else { !if row < 12 { !byte 10 } else { !byte 13 } }
            }
        }

digit_glyphs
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
letter_glyphs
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

; uppercase glyphs at codes 39..52 : A E F G I M O P R T V C B, bar
upper_glyphs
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
label_score !byte 26,27,28,29,30,38,0              ; "Score: "
label_ships !byte 26,31,32,33,34,0,35,30,36,37,38,0  ; "Ships left: "
; screen codes; space = 0. S reuses existing code 26.
label_press    !byte 46,47,40,26,26,0,41,43,47,40,0,48,45,0,26,48,39,47,48,$ff  ; "PRESS FIRE TO START" ($ff terminator; interior 0=space)
label_gameover !byte 42,39,44,40,0,45,49,40,47,$ff                              ; "GAME OVER" ($ff terminator)
label_topscores !byte 48,45,46,0,26,50,45,47,40,26,$ff                        ; "TOP SCORES" ($ff terminator)
; BUF_A addresses of the 5 table entry rows (rows 10,12,14,16,18, col 15).
; BUF_B = same + $3400 (add $34 to the high byte); COLORRAM = same + $D400.
hs_row_lo !for i,0,4 { !byte <(BUF_A + (10+i*2)*40 + 15) }
hs_row_hi !for i,0,4 { !byte >(BUF_A + (10+i*2)*40 + 15) }
HS_HEAD_OFF = 8*40 + 15    ; heading "TOP SCORES" at row 8, col 15

; =====================================================================
;  MAP DATA (column-major, 25 bytes/column), same generator as stage 1
;  Relocated to $2800 (above charset) so it never overlaps BUF_B.
; =====================================================================
!if * > $1c80 { !error "main program runs into the variables" }
* = $2800
map_data
        !for col, 0, 63 {
            !for r, 0, 21 {
                !if (((col*7 + r*13) & 31) = 0) { !byte 1 } else { !byte 0 }
            }
            !if ((col & 7) = 0) { !byte 2 } else { !byte 0 }
            !byte 3
            !byte 3
        }
map_end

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
* = $3400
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
spawnTimer !byte 30
enemyFireTimer !byte 30
enemyFireIndex !byte 6
ef_scan        !byte 0
chDlo      !byte 0        ; check_hits scratch: dX low byte
chDhi      !byte 0        ; check_hits scratch: dX high byte
sineTable
        !byte $00,$02,$03,$05,$06,$08,$09,$0a,$0b,$0c,$0d,$0e,$0f,$0f,$10,$10
        !byte $10,$10,$10,$0f,$0f,$0e,$0d,$0c,$0b,$0a,$09,$08,$06,$05,$03,$02
        !byte $00,$fe,$fd,$fb,$fa,$f8,$f7,$f6,$f5,$f4,$f3,$f2,$f1,$f1,$f0,$f0
        !byte $f0,$f0,$f0,$f1,$f1,$f2,$f3,$f4,$f5,$f6,$f7,$f8,$fa,$fb,$fd,$fe
sortIdx  !byte 0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15   ; slot order by Y (persists, re-sorted)
; schedule double buffer: buffer 0 = entries 0..15, buffer 1 = entries 16..31
schY     !fill NSLOTS*2,0
schXlo   !fill NSLOTS*2,0
schXhi   !fill NSLOTS*2,0
schColor !fill NSLOTS*2,0
schPtr   !fill NSLOTS*2,SPR_SHOT       ; per-schedule-entry shape (parallels schColor)
schCount !byte 0,0        ; [buffer] live count
schFront !byte 0          ; buffer the IRQ reads (0/1)
; multiplex IRQ state
muxIdx   !byte 0          ; current schedule array index (already buffer-offset)
muxEnd   !byte 0          ; stop index (base+count)
muxHW    !byte 1          ; next hardware sprite (1..7, round robin)
spArm    !byte 0          ; split_irq scratch: first mux arm line (schY-MUX_LEAD)
; bullet fire cooldown
fireCool !byte 0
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
sortKey  !byte 0
sortJ    !byte 0
tmpSlot  !byte 0
schBack  !byte 0
schBackBase !byte 0
bsBase   !byte 0
bsTry    !byte 0          ; build_schedule scratch: entries left to look at
bsNth       !byte 0             ; scratch: bs_drop
bsHit       !byte 0
ss_x     !byte 1
; bit masks indexed by hardware sprite number 0..7
msbset   !byte $01,$02,$04,$08,$10,$20,$40,$80
msbclr   !byte $fe,$fd,$fb,$f7,$ef,$df,$bf,$7f
; title logo tables
logoHomeX   !byte 104,124,144,164,184,204,224,244  ; home X per letter (A R E - T Y P E)
logoPtrs    !byte 240,241,242,243,244,245,246,242  ; sprite block numbers (A R E - T Y P E)
logoPalette !byte 1,7,8,2,4,3,5,14                ; rainbow cycle colors (Task 4)
cphW        !byte 0        ; cph_overlap: hit box half-width
cphH        !byte 0        ; cph_overlap: hit box half-height
playerState !byte 0        ; 0 alive, 1 exploding, 2 invulnerable
gameState   !byte GS_TITLE     ; GS_TITLE / GS_PLAY / GS_OVER / GS_SCORES
playerTimer !byte 0
lives       !byte 3
flashTimer  !byte 0        ; border flash countdown (game over)
overTimer   !byte 0        ; GAME OVER display countdown (OVER_FRAMES -> 0)
hiScores    !fill 15,0     ; top-5 scores, 3-byte BCD each (lo,mid,hi), entry 0 = rank 1
newRank     !byte $ff      ; rank (0-4) the last run entered at; $ff = didn't place
hsEntry     !byte 0        ; draw_score_table: current entry 0..4
hsChar      !byte 0        ; hs_put scratch: char being written
hsHi        !byte 0        ; hs_put scratch: saved BUF_A page
hsColor     !byte HS_COLOR ; hs_put: color of the cell
attractTimer !byte 0       ; title screen: frames until logo and scores swap
siStop      !byte 0        ; score_insert scratch: byte offset of the insertion slot
score       !byte 0,0,0   ; 3-byte BCD, low byte first (6 digits)
bossState   !byte 0
bossHP      !byte 0
bossXlo     !byte 0
bossXhi     !byte 0
bossY       !byte 0
bossYCenter !byte 0
bossPhase   !byte 0
bossFireTimer !byte 0
bossFlash   !byte 0
bossDeathTimer !byte 0
sfxTimer    !fill 3,0          ; frames remaining per voice (0 = idle)
sfxFreqLo   !fill 3,0
sfxFreqHi   !fill 3,0
sfxSweepLo  !fill 3,0          ; signed 16-bit per-frame freq delta
sfxSweepHi  !fill 3,0
sfxRelease  !fill 3,0          ; control-reg value with gate cleared (note-off)
sidbase_lo  !byte $00,$07,$0e  ; SID voice base low bytes (high byte $d4)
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
* = $3c00
glyph_A     ; block 240 (21 rows × 3 + 1 pad = 64 bytes)
        !byte $00,$00,$00, $00,$00,$00, $00,$00,$00             ; rows  0- 2 blank
        !byte $0f,$c0,$00, $1f,$e0,$00, $38,$1c,$00, $38,$1c,$00  ; rows  3- 6 apex+sides
        !byte $3f,$fc,$00, $3f,$fc,$00, $38,$1c,$00, $38,$1c,$00  ; rows  7-10 bar+sides
        !byte $38,$1c,$00, $38,$1c,$00, $38,$1c,$00, $38,$1c,$00  ; rows 11-14 sides
        !byte $38,$1c,$00, $38,$1c,$00, $00,$00,$00              ; rows 15-17 sides+blank
        !byte $00,$00,$00, $00,$00,$00, $00,$00,$00              ; rows 18-20 blank
        !byte $00                                                 ; pad
glyph_R     ; block 241 (21 rows × 3 + 1 pad = 64 bytes)
        !byte $00,$00,$00, $00,$00,$00, $00,$00,$00             ; rows  0- 2 blank
        !byte $3f,$fc,$00, $3f,$fc,$00, $38,$1c,$00, $38,$1c,$00  ; rows  3- 6 top+sides
        !byte $38,$1c,$00, $3f,$fc,$00, $3f,$fc,$00, $38,$e0,$00  ; rows  7-10 mid bar, leg starts
        !byte $38,$70,$00, $38,$38,$00, $38,$1c,$00, $38,$1c,$00  ; rows 11-14 diagonal leg
        !byte $38,$0e,$00, $38,$0e,$00, $00,$00,$00              ; rows 15-17 leg kicks out+blank
        !byte $00,$00,$00, $00,$00,$00, $00,$00,$00              ; rows 18-20 blank
        !byte $00                                                 ; pad
glyph_E     ; block 242 (21 rows × 3 + 1 pad = 64 bytes)
        !byte $00,$00,$00, $00,$00,$00, $00,$00,$00             ; rows  0- 2 blank
        !byte $3f,$fc,$00, $3f,$fc,$00, $38,$00,$00, $38,$00,$00  ; rows  3- 6 top+left
        !byte $3f,$fc,$00, $3f,$fc,$00, $38,$00,$00, $38,$00,$00  ; rows  7-10 mid+left
        !byte $38,$00,$00, $3f,$fc,$00, $3f,$fc,$00, $00,$00,$00  ; rows 11-14 bot bar
        !byte $00,$00,$00, $00,$00,$00, $00,$00,$00              ; rows 15-17 blank
        !byte $00,$00,$00, $00,$00,$00, $00,$00,$00              ; rows 18-20 blank
        !byte $00                                                 ; pad
glyph_dash  ; block 243 (21 rows × 3 + 1 pad = 64 bytes)
        !byte $00,$00,$00, $00,$00,$00, $00,$00,$00             ; rows  0- 2 blank
        !byte $00,$00,$00, $00,$00,$00, $00,$00,$00, $00,$00,$00  ; rows  3- 6 blank
        !byte $0f,$f0,$00, $0f,$f0,$00, $00,$00,$00, $00,$00,$00  ; rows  7-10 dash
        !byte $00,$00,$00, $00,$00,$00, $00,$00,$00, $00,$00,$00  ; rows 11-14 blank
        !byte $00,$00,$00, $00,$00,$00, $00,$00,$00              ; rows 15-17 blank
        !byte $00,$00,$00, $00,$00,$00, $00,$00,$00              ; rows 18-20 blank
        !byte $00                                                 ; pad
glyph_T     ; block 244 (21 rows × 3 + 1 pad = 64 bytes)
        !byte $00,$00,$00, $00,$00,$00, $00,$00,$00             ; rows  0- 2 blank
        !byte $3f,$fc,$00, $3f,$fc,$00, $03,$c0,$00, $03,$c0,$00  ; rows  3- 6 top bar+stem
        !byte $03,$c0,$00, $03,$c0,$00, $03,$c0,$00, $03,$c0,$00  ; rows  7-10 stem
        !byte $03,$c0,$00, $03,$c0,$00, $03,$c0,$00, $00,$00,$00  ; rows 11-14 stem
        !byte $00,$00,$00, $00,$00,$00, $00,$00,$00              ; rows 15-17 blank
        !byte $00,$00,$00, $00,$00,$00, $00,$00,$00              ; rows 18-20 blank
        !byte $00                                                 ; pad
glyph_Y     ; block 245 (21 rows × 3 + 1 pad = 64 bytes)
        !byte $00,$00,$00, $00,$00,$00, $00,$00,$00             ; rows  0- 2 blank
        !byte $38,$1c,$00, $38,$1c,$00, $1c,$38,$00, $0e,$70,$00  ; rows  3- 6 arms spread
        !byte $07,$e0,$00, $03,$c0,$00, $03,$c0,$00, $03,$c0,$00  ; rows  7-10 merge+stem
        !byte $03,$c0,$00, $03,$c0,$00, $03,$c0,$00, $00,$00,$00  ; rows 11-14 stem
        !byte $00,$00,$00, $00,$00,$00, $00,$00,$00              ; rows 15-17 blank
        !byte $00,$00,$00, $00,$00,$00, $00,$00,$00              ; rows 18-20 blank
        !byte $00                                                 ; pad
glyph_P     ; block 246 (21 rows × 3 + 1 pad = 64 bytes)
        !byte $00,$00,$00, $00,$00,$00, $00,$00,$00             ; rows  0- 2 blank
        !byte $3f,$fc,$00, $3f,$fc,$00, $38,$1c,$00, $38,$1c,$00  ; rows  3- 6 top+sides
        !byte $3f,$fc,$00, $3f,$fc,$00, $38,$00,$00, $38,$00,$00  ; rows  7-10 mid bar
        !byte $38,$00,$00, $38,$00,$00, $38,$00,$00, $00,$00,$00  ; rows 11-14 left stem
        !byte $00,$00,$00, $00,$00,$00, $00,$00,$00              ; rows 15-17 blank
        !byte $00,$00,$00, $00,$00,$00, $00,$00,$00              ; rows 18-20 blank
        !byte $00                                                 ; pad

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

* = $4000

; music_init: stream pointers + the music-owned V1/V2 voice setup.
; Called once at boot after sid_init. Does NOT touch $d418 (sid_init owns it).
music_init
        ; voice 1 (lead) pulse 50%, punchy-singing envelope
        lda #$00
        sta $d402               ; V1 pulse width lo
        lda #$08
        sta $d403               ; V1 pulse width hi
        lda #$1a
        sta $d405               ; V1 AD: atk1 dec10
        lda #$a8
        sta $d406               ; V1 SR: sus10 rel8
        ; voice 2 (bass) pulse, plucky
        lda #$00
        sta $d409
        lda #$08
        sta $d40a
        lda #$0a
        sta $d40c               ; V2 AD: atk0 dec10
        lda #$06
        sta $d40d               ; V2 SR: sus0 rel6
        ; stream pointers + countdowns (0 -> load on first tick)
        lda #<mus_lead_data
        sta mus_lead_ptr
        lda #>mus_lead_data
        sta mus_lead_ptr+1
        lda #<mus_bass_data
        sta mus_bass_ptr
        lda #>mus_bass_data
        sta mus_bass_ptr+1
        lda #<mus_drum_data
        sta mus_drum_ptr
        lda #>mus_drum_data
        sta mus_drum_ptr+1
        lda #0
        sta mus_lead_cd
        sta mus_bass_cd
        sta mus_drum_cd
        rts

; music_tick: advance all three voices one frame (50 Hz).
music_tick
        jsr mtick_lead
        jsr mtick_bass
        jsr mtick_drums
        rts

; ---- LEAD (voice 1, pulse) -----------------------------------------
mtick_lead
        lda mus_lead_cd
        bne mtl_dec
        ldy #0
        lda (mus_lead_ptr),y
        cmp #$ff
        bne mtl_g
        lda #<mus_lead_data : sta mus_lead_ptr
        lda #>mus_lead_data : sta mus_lead_ptr+1
        ldy #0
        lda (mus_lead_ptr),y
mtl_g   sta mus_tmp
        iny
        lda (mus_lead_ptr),y
        sta mus_lead_cd
        lda mus_lead_ptr : clc : adc #2 : sta mus_lead_ptr
        bcc mtl_t : inc mus_lead_ptr+1
mtl_t   lda mus_tmp
        bne mtl_on
        lda #$40 : sta $d404            ; rest -> gate off
        jmp mtl_dec
mtl_on  tax
        lda mus_freqLo,x : sta $d400
        lda mus_freqHi,x : sta $d401
        lda #$40 : sta $d404            ; pulse, gate off (retrigger)
        lda #$41 : sta $d404            ; pulse, gate on
mtl_dec dec mus_lead_cd
        rts

; ---- BASS (voice 2, pulse) -----------------------------------------
mtick_bass
        lda mus_bass_cd
        bne mtb_dec
        ldy #0
        lda (mus_bass_ptr),y
        cmp #$ff
        bne mtb_g
        lda #<mus_bass_data : sta mus_bass_ptr
        lda #>mus_bass_data : sta mus_bass_ptr+1
        ldy #0
        lda (mus_bass_ptr),y
mtb_g   sta mus_tmp
        iny
        lda (mus_bass_ptr),y
        sta mus_bass_cd
        lda mus_bass_ptr : clc : adc #2 : sta mus_bass_ptr
        bcc mtb_t : inc mus_bass_ptr+1
mtb_t   lda mus_tmp
        bne mtb_on
        lda #$40 : sta $d40b
        jmp mtb_dec
mtb_on  tax
        lda mus_freqLo,x : sta $d407
        lda mus_freqHi,x : sta $d408
        lda #$40 : sta $d40b
        lda #$41 : sta $d40b
mtb_dec dec mus_bass_cd
        rts

; ---- DRUMS (voice 3, noise/triangle) -------------------------------
mtick_drums
        lda mus_drum_cd
        beq mtd_load
        dec mus_drum_cd
        rts
mtd_load ldy #0
        lda (mus_drum_ptr),y
        cmp #$ff
        bne mtd_g
        lda #<mus_drum_data : sta mus_drum_ptr
        lda #>mus_drum_data : sta mus_drum_ptr+1
        ldy #0
        lda (mus_drum_ptr),y
mtd_g   sta mus_tmp
        iny
        lda (mus_drum_ptr),y
        sta mus_drum_cd
        lda mus_drum_ptr : clc : adc #2 : sta mus_drum_ptr
        bcc mtd_t : inc mus_drum_ptr+1
mtd_t   lda mus_tmp
        bne mtd_hit                     ; nonzero -> a drum hit
        jmp mtd_dec                     ; 0 -> rest (let prev decay)
mtd_hit ; SFX steal: while an effect owns V3, advance silently (beat stays
        ; in time) but write no V3 registers; drums resume next hit after.
        lda sfxTimer+2
        beq mtd_free
        jmp mtd_dec              ; stolen: skip kick/snare/hat writes
mtd_free
        lda mus_tmp              ; reload hit type (sfxTimer+2 check clobbered A)
        cmp #1
        bne mtd_sn
        ; kick: low triangle, fast decay
        lda #$06 : sta $d413
        lda #$00 : sta $d414
        lda #$80 : sta $d40e
        lda #$04 : sta $d40f
        lda #$10 : sta $d412
        lda #$11 : sta $d412
        jmp mtd_dec
mtd_sn  cmp #2
        bne mtd_hat
        ; snare: mid noise
        lda #$06 : sta $d413
        lda #$00 : sta $d414
        lda #$00 : sta $d40e
        lda #$20 : sta $d40f
        lda #$80 : sta $d412
        lda #$81 : sta $d412
        jmp mtd_dec
mtd_hat ; hi-hat: high noise, very fast decay
        lda #$02 : sta $d413
        lda #$00 : sta $d414
        lda #$00 : sta $d40e
        lda #$70 : sta $d40f
        lda #$80 : sta $d412
        lda #$81 : sta $d412
mtd_dec dec mus_drum_cd
        rts

; =====================================================================
;  MUSIC DATA (verbatim from musical_score.asm, labels mus_-prefixed)
; =====================================================================
mus_freqLo
         !byte 0,90,156,226,45,123,207,39,133,232,81,193,55,180,56,196,89,247,157,78,10,208,162,129,109,103,112,137,178,237,59,156,19,160,69,2,218,206,224,17,100,218,118,57,38,64,137,4,180,156
mus_freqHi
         !byte 0,4,4,4,5,5,5,6,6,6,7,7,8,8,9,9,10,10,11,12,13,13,14,15,16,17,18,19,20,21,23,24,26,27,29,31,32,34,36,39,41,43,46,49,52,55,58,62,65,69

; --- streams: pairs of (value, duration-in-frames); $ff = loop ---
mus_lead_data
         !byte 0,80,0,80,0,80,0,40,34,10,35,10,37,10,39,10
         !byte 30,10,30,10,29,10,30,10,27,10,25,10,27,10,27,10
         !byte 30,10,34,10,32,10,30,10,32,10,29,10,27,10,27,10
         !byte 30,10,30,10,29,10,30,10,27,10,25,10,27,10,27,10
         !byte 30,10,34,10,32,10,30,10,32,10,29,10,27,10,27,10
         !byte 42,10,42,10,41,10,42,10,39,10,37,10,39,10,39,10
         !byte 42,10,46,10,44,10,42,10,44,10,41,10,39,10,39,10
         !byte 42,10,42,10,41,10,42,10,39,10,37,10,39,10,39,10
         !byte 42,10,46,10,44,10,42,10,44,10,41,10,39,10,39,10
         !byte 30,10,30,10,29,10,30,10,27,10,25,10,27,10,27,10
         !byte 30,10,34,10,32,10,30,10,32,10,29,10,27,10,27,10
         !byte 30,10,30,10,29,10,30,10,27,10,25,10,27,10,27,10
         !byte 39,5,37,5,35,5,34,5,32,5,30,5,29,5,27,5
         !byte 27,40,255
mus_bass_data
         !byte 15,10,15,10,15,10,15,10,15,10,15,10,15,10,15,10
         !byte 13,10,13,10,13,10,13,10,13,10,13,10,13,10,13,10
         !byte 11,10,11,10,11,10,11,10,11,10,11,10,11,10,11,10
         !byte 10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10
         !byte 15,10,15,10,15,10,15,10,15,10,15,10,15,10,15,10
         !byte 13,10,13,10,13,10,13,10,13,10,13,10,13,10,13,10
         !byte 11,10,11,10,11,10,11,10,11,10,11,10,11,10,11,10
         !byte 10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10
         !byte 15,10,15,10,15,10,15,10,15,10,15,10,15,10,15,10
         !byte 13,10,13,10,13,10,13,10,13,10,13,10,13,10,13,10
         !byte 11,10,11,10,11,10,11,10,11,10,11,10,11,10,11,10
         !byte 10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10
         !byte 15,10,15,10,27,10,15,10,15,10,27,10,15,10,15,10
         !byte 13,10,13,10,25,10,13,10,13,10,25,10,13,10,13,10
         !byte 11,10,11,10,23,10,11,10,11,10,23,10,11,10,11,10
         !byte 10,10,10,10,22,10,10,10,10,10,22,10,10,10,10,10
         !byte 255
mus_drum_data
         !byte 1,5,0,5,3,5,0,5,2,5,0,5,1,5,0,5
         !byte 1,5,0,5,3,5,0,5,2,5,0,5,1,5,3,5
         !byte 1,5,0,5,3,5,0,5,2,5,0,5,1,5,0,5
         !byte 1,5,0,5,3,5,0,5,2,5,0,5,1,5,3,5
         !byte 1,5,0,5,3,5,0,5,2,5,0,5,1,5,0,5
         !byte 1,5,0,5,3,5,0,5,2,5,0,5,1,5,3,5
         !byte 1,5,0,5,3,5,0,5,2,5,0,5,1,5,0,5
         !byte 1,5,0,5,3,5,0,5,2,5,0,5,1,5,3,5
         !byte 1,5,0,5,3,5,0,5,2,5,0,5,1,5,0,5
         !byte 1,5,0,5,3,5,0,5,2,5,0,5,1,5,3,5
         !byte 1,5,0,5,3,5,0,5,2,5,0,5,1,5,0,5
         !byte 1,5,0,5,3,5,0,5,2,5,0,5,1,5,3,5
         !byte 1,5,0,5,3,5,0,5,2,5,0,5,1,5,0,5
         !byte 1,5,0,5,3,5,0,5,2,5,0,5,1,5,3,5
         !byte 1,5,0,5,3,5,0,5,2,5,0,5,1,5,0,5
         !byte 1,5,0,5,3,5,0,5,2,5,2,5,2,5,2,5
         !byte 1,5,0,5,3,5,0,5,2,5,0,5,1,5,0,5
         !byte 1,5,0,5,3,5,0,5,2,5,0,5,1,5,3,5
         !byte 1,5,0,5,3,5,0,5,2,5,0,5,1,5,0,5
         !byte 1,5,0,5,3,5,0,5,2,5,0,5,1,5,3,5
         !byte 1,5,0,5,3,5,0,5,2,5,0,5,1,5,0,5
         !byte 1,5,0,5,3,5,0,5,2,5,0,5,1,5,3,5
         !byte 1,5,0,5,3,5,0,5,2,5,0,5,1,5,0,5
         !byte 1,5,0,5,3,5,0,5,2,5,0,5,1,5,3,5
         !byte 1,5,0,5,3,5,0,5,2,5,0,5,1,5,0,5
         !byte 1,5,0,5,3,5,0,5,2,5,0,5,1,5,3,5
         !byte 1,5,0,5,3,5,0,5,2,5,0,5,1,5,0,5
         !byte 1,5,0,5,3,5,0,5,2,5,0,5,1,5,3,5
         !byte 1,5,0,5,3,5,0,5,2,5,0,5,1,5,0,5
         !byte 1,5,0,5,3,5,0,5,2,5,0,5,1,5,3,5
         !byte 1,5,0,5,3,5,0,5,2,5,0,5,1,5,0,5
         !byte 1,5,0,5,3,5,0,5,2,5,2,5,2,5,2,5
         !byte 255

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
        jsr run_reset
        lda #0
        sta level
        sta bossKind
        sta frameCnt
        lda #1
        sta stageNum
        lda titleFrame          ; seed from how long the title was up
        eor $dc04               ; ...and the free-running CIA timer
        ora #1                  ; 0 would lock the generator
        sta rngSeed
stage_begin
        jsr ne_stage
        lda #6
        sta bossLoad
        jsr terr_stage
        lda #255
        sta comboTimer
        ldy level
        lda lvWaves,y
        sta wavesLeft
        lda lvGap,y
        sta spawnTimer
        lda lvFire,y
        sta enemyFireTimer
        lda #6
        sta enemyFireIndex
        lda #0
        sta waveCount
        lda #STAGE_FLASH
        sta stageFlash
        ldx #5
sb_txt  lda label_stage,x
        sta BUF_A+STAGE_COL,x
        sta BUF_B+STAGE_COL,x
        dex
        bpl sb_txt
        lda stageNum
        jsr dh_split            ; -> dhHi/dhLo digit codes
        lda dhHi
        cmp #DIGIT_BASE         ; blank a leading zero
        bne sb_tens
        lda #0
sb_tens sta BUF_A+STAGE_COL+6
        sta BUF_B+STAGE_COL+6
        lda dhLo
        sta BUF_A+STAGE_COL+7
        sta BUF_B+STAGE_COL+7
        rts

; stage_hud: blink the STAGE label for STAGE_FLASH frames, end on white.
stage_hud
        lda stageFlash
        beq sh_ret
        dec stageFlash
        lda stageFlash
        and #8
        beq sh_white
        lda #7
        bne sh_set
sh_white
        lda #HUD_COLOR
sh_set  ldx #7
sh_lp   sta COLORRAM+STAGE_COL,x
        dex
        bpl sh_lp
sh_ret  rts

; rng: 8-bit Galois LFSR (period 255). Returns A = rngSeed. Keeps X, Y.
rng     lda rngSeed
        asl
        bcc rn_ok
        eor #$1d
rn_ok   sta rngSeed
        rts

; ---------------------------------------------------------------------
; spawn_enemies: send formations. A new one starts only when there are
; free slots for all of it, so clearing the screen brings it on sooner.
; ---------------------------------------------------------------------
spawn_enemies
        jsr rng                 ; step every frame: player timing changes the order
        lda bossState
        bne se_off
        dec spawnTimer
        bne se_off
        lda waveCount
        bne se_member
        lda wavesLeft
        bne se_pick
        lda #1                  ; none: boss_update takes over once the screen is clear
        sta spawnTimer
se_off  rts
        ; --- pick a wave from this stage's 8, never the same twice in a row ---
se_pick jsr ne_pick
        bcs se_new
        ldy level
        lda rngSeed
        and #7
        tax
        clc
        adc lvWaveLo,y
        cmp waveId
        bne se_new
        txa
        eor #1
        clc
        adc lvWaveLo,y
se_new  sta waveId
        tax
        lda wvCount,x
        sta waveCount
        tay
        lda waveTag
        clc
        adc #1
        and #7
        sta waveTag
        tax
        tya
        sta waveAlive,x
        lda #0
        sta waveMember
se_member
        ; --- count free enemy slots (Y), remember one (seSlot) ---
        ldy #0
        ldx #10
se_cnt  lda vsActive,x
        bne se_used
        iny
        stx seSlot
        jmp se_dex
se_used lda vsPattern,x
        cmp #PAT_SPLIT
        bne se_dex
        dey
se_dex  dex
        cpx #6
        bcs se_cnt
        cpy #0
        beq se_wait
        bmi se_wait
        lda waveMember
        bne se_spawn
        jsr ne_room
        bcc se_wait
se_spawn
        ldx seSlot
        ldy waveId
        lda wvPattern,y
        sta vsPattern,x
        tay
        lda patColor,y
        sta vsColor,x
        ldy waveId
        lda wvShape,y
        clc
        adc waveMember
        tay
        lda shDelay,y
        sta spawnTimer
        lda shDY,y
        ldy waveId
        clc
        adc wvY,y
        sta vsY,x
        sta vsBaseY,x
        lda #$54
        sta vsXlo,x
        lda #1
        sta vsXhi,x
        sta vsVY,x
        sta vsActive,x
        lda #0
        sta vsPhase,x
        sta vsState,x
        lda waveTag
        sta vsWave-6,x
        jsr ne_spawn
        jsr terr_fit
        inc waveMember
        dec waveCount
        bne se_ret
        dec wavesLeft
        jsr terr_waves
        ldy level
        lda lvGap,y
        sta spawnTimer
        rts
se_wait lda #1
        sta spawnTimer
se_ret  rts

; ---------------------------------------------------------------------
; update_enemies: slots 6..10. Exploding -> count down & despawn.
; Alive -> move left at the stage's speed, then steer by pattern.
; ---------------------------------------------------------------------
update_enemies
        lda bossState
        beq ue_go
        rts
ue_go
        ; step = (lvSpeed + odd/even frame) / 2 -> speeds in half pixels
        inc frameCnt
        lda frameCnt
        and #1
        ldy level
        clc
        adc lvSpeed,y
        lsr
        sta enemyStep
        ldx #6
ue_loop
        lda vsActive,x
        bne ue_used
        jmp ue_next
ue_used
        lda vsState,x
        beq ue_alive
        dec vsExplodeTimer,x
        bne ue_burn
        jsr ue_despawn
        jmp ue_next
ue_burn lda vsExplodeTimer,x
        jsr blast_shape
        sta vsPtr,x
        jmp ue_next
ue_alive
        ldy vsPattern,x
        cpy #PAT_SPLIT
        bcc ue_old
        jmp new_enemy
ue_old  lda frameCnt
        lsr
        lsr
        lsr
        and #1
        clc
        adc patShape,y
        sta vsPtr,x
        tya
        cmp #PAT_CHARGER
        beq ue_charger
        lda enemyStep
        jsr ue_left
        bcs ue_next
        lda vsPattern,x
        beq ue_next             ; 0 = straight -> no vertical
        cmp #PAT_SINE
        beq ue_sine
        cmp #PAT_HOMING
        beq ue_homing
        ; --- zigzag (Y += vsVY, bounce between 70 and 210) ---
        lda vsY,x
        clc
        adc vsVY,x
        sta vsY,x
        cmp #70
        bcs ue_zz_top
        lda #70
        sta vsY,x
        jsr ue_negVY
        jmp ue_next
ue_zz_top
        cmp #211
        bcc ue_next
        lda #210
        sta vsY,x
        jsr ue_negVY
        jmp ue_next
ue_sine
        ; phase = (phase+1)&63; Y = vsBaseY + sineTable[phase]
        lda vsPhase,x
        clc
        adc #1
        and #63
        sta vsPhase,x
        tay
        lda sineTable,y
        clc
        adc vsBaseY,x
        sta vsY,x
        jmp ue_next
ue_homing
        jsr ue_seek
ue_next
        jsr terr_steer
ue_skip
        inx
        cpx #11
        bcs ue_end
        jmp ue_loop
ue_end  rts

; charger: vsPhase 0 = flying in, 1..CHG_PAUSE = lining up, $ff = rushing
ue_charger
        lda vsPhase,x
        beq uc_in
        bmi uc_rush
        dec vsPhase,x
        beq uc_go
        jsr ue_seek
        lda vsPhase,x
        and #4
        beq uc_dim
        lda #1
        bne uc_col
uc_dim  lda patColor+PAT_CHARGER
uc_col  sta vsColor,x
        jmp ue_next
uc_go   lda #$ff
        sta vsPhase,x
        lda patColor+PAT_CHARGER
        sta vsColor,x
        jmp ue_next
uc_in   lda enemyStep
        jsr ue_left
        lda vsXhi,x
        beq uc_stop
        lda vsXlo,x
        cmp #$18                ; reached X = 280?
        bcs ue_next
uc_stop lda #CHG_PAUSE
        sta vsPhase,x
        bne ue_next
uc_rush lda #CHG_SPEED
        jsr ue_left
        jmp ue_next

; ue_left: move enemy X left by A pixels. C set = left the screen (despawned).
ue_left sta ueStep
        lda vsXlo,x
        sec
        sbc ueStep
        sta vsXlo,x
        bcs ul_edge
        dec vsXhi,x
        bmi ul_gone
ul_edge lda vsXhi,x
        bne ul_ok
        lda vsXlo,x
        cmp #8
        bcs ul_ok
ul_gone jsr ue_despawn
        sec
        rts
ul_ok   clc
        rts

; blast_shape: A = frames left (1..12) -> A = explosion shape. Keeps X, Y.
blast_shape
        sec
        sbc #1
        lsr
        lsr
        eor #$ff
        sec
        adc #SPR_EXP+2
        rts

; ue_seek: move sprite X one pixel toward the player's height.
ue_seek lda vsY,x
        cmp player_y
        beq us_ret
        bcc us_down
        dec vsY,x
        rts
us_down inc vsY,x
us_ret  rts

; despawn sprite in X: inactive + park Y off-screen
ue_despawn
        lda #0
        sta vsActive,x
        lda #255
        sta vsY,x
        rts

; negate vsVY[x] (zigzag bounce)
ue_negVY
        lda #0
        sec
        sbc vsVY,x
        sta vsVY,x
        rts

; ---------------------------------------------------------------------
; enemy_fire: every lvFire frames the next enemy fires at the player, also
; one that has already passed. Too close (FIRE_MIN, FIRE_BACK): no shot.
; ---------------------------------------------------------------------
enemy_fire
        lda #0
        sta aimBusy
        lda bossState
        bne ef_ret
        dec enemyFireTimer
        bne ef_ret
        ldy level
        lda lvFire,y
        sta enemyFireTimer
        jsr eb_alloc
        bcs ef_ret
        ldy enemyFireIndex
        lda #5
        sta ef_scan
ef_find cpy #11
        bcc ef_yok
        ldy #6
ef_yok  lda vsActive,y
        beq ef_skip
        lda vsState,y
        bne ef_skip
        lda vsPattern,y
        cmp #PAT_BARGE
        beq ef_gun
        cmp #PAT_HALF
        bcs ef_skip
ef_gun
        lda vsXhi,y
        bne ef_aim
        lda vsXlo,y
        cmp #24
        bcc ef_skip
ef_aim  sty ef_who
        jsr eb_spawn
        jsr aim_dist
        bcc ef_fire
        jsr ue_despawn
        ldy ef_who
ef_skip iny
        dec ef_scan
        bne ef_find
ef_ret  rts
ef_fire ldy ef_who
        iny
        sty enemyFireIndex
        jmp aim_go

; eb_alloc: X = first free enemy-bullet slot (11..14), C set = none free.
eb_alloc
        ldx #11
ea_lp   lda vsActive,x
        beq ea_ok
        inx
        cpx #15
        bcc ea_lp
        rts
ea_ok   clc
        rts

; eb_spawn: start bullet X at sprite Y's position. aim_shot gives it its speed.
eb_spawn
        lda vsXlo,y
        sta vsXlo,x
        lda vsXhi,y
        sta vsXhi,x
        lda vsY,y
        sta vsY,x
        lda #EBULLET_COLOR
        sta vsColor,x
        lda #SPR_EBUL
        sta vsPtr,x
        lda #1
        sta vsActive,x
        lda #0
        sta vsXf,x
        sta vsYf,x
        sta vsState,x
        rts

; ---------------------------------------------------------------------
; aim_shot: send bullet X straight at the place where the player is now, in
; any direction. The longer distance (X or Y) gets the full speed of the stage,
; the shorter one its share; a slanted shot is slowed to 3/4, or it would be
; faster than a straight one. Speeds are whole.fraction (8.8). Keeps X.
; aim_dist: only the distances; C set = too close, both ways.
; ---------------------------------------------------------------------
aim_shot
        jsr aim_dist
        jmp aim_go
aim_dist
        ldy #0
        lda vsXlo,x
        sec
        sbc player_x
        sta aDxLo
        lda vsXhi,x
        sbc player_x_hi
        sta aDxHi
        bpl ad_x
        iny
        lda #0
        sec
        sbc aDxLo
        sta aDxLo
        lda #0
        sbc aDxHi
        sta aDxHi
ad_x    sty aRight
        ldy #0
        lda player_y
        sec
        sbc vsY,x
        bcs ad_y
        eor #$ff
        adc #1
        iny
ad_y    sta aDy
        sty aSign
        ldy #FIRE_MIN
        lda aRight
        beq ad_min
        ldy #FIRE_BACK
ad_min  sty aNear
        lda aDxHi
        bne ad_far
        lda aDxLo
        cmp aNear
        bcs ad_far
        lda aDy
        cmp aNear
        bcs ad_far
        sec
        rts
ad_far  clc
        rts

aim_go  inc aimBusy
        ; --- longer distance into aDx, shorter one into aDy ---
        ldy #0
        lda aDxHi
        bne ag_maj
        lda aDxLo
        cmp aDy
        bcs ag_min
        ldy aDy
        sta aDy
        sty aDxLo
        ldy #1
ag_min  lda aDxLo
        cmp #32
        bcs ag_maj
        lda #32
        sta aDxLo
ag_maj  sty aSwap
        ; --- slanted? (shorter one at least half of the longer) ---
        ldy #0
        lda aDy
        asl
        sta aTmp
        lda #0
        rol
        cmp aDxHi
        bcc ag_flat
        bne ag_dia
        lda aTmp
        cmp aDxLo
        bcc ag_flat
ag_dia  iny
ag_flat sty aSlant
        ; --- short distance * speed ---
        ldy level
        lda aimSpd
        bne ag_spd
        lda aRight
        beq ag_fast
        lda #BACK_SPD
        bne ag_spd
ag_fast lda lvBulSpd,y
ag_spd
        sta aMajHi
        tay
        lda #0
        sta aMajLo
        sta aNumLo
        sta aNumHi
as_mul  lda aNumLo
        clc
        adc aDy
        sta aNumLo
        bcc as_mnc
        inc aNumHi
as_mnc  dey
        bne as_mul
        ; --- divided by the long distance: whole part (at most the speed) ---
as_int  jsr as_sub
        bcc as_frac
        iny
        bne as_int
        ; --- fraction: 8 rounds of shift-and-subtract ---
as_frac lda #1
        sta aFrac
as_bit  asl aNumLo
        rol aNumHi
        jsr as_sub
        rol aFrac
        bcc as_bit
        sty aMinHi
        ldy aSlant
        beq as_put
        ; --- three quarters of both ---
        lda aMajHi
        lsr
        ror aMajLo
        lsr
        ror aMajLo
        sta aTmp
        lda #0
        sec
        sbc aMajLo
        sta aMajLo
        lda aMajHi
        sbc aTmp
        sta aMajHi
        lda aFrac
        sta aNumLo
        lda aMinHi
        lsr
        ror aNumLo
        lsr
        ror aNumLo
        sta aTmp
        lda aFrac
        sec
        sbc aNumLo
        sta aFrac
        lda aMinHi
        sbc aTmp
        sta aMinHi
        ; --- hand them out ---
as_put  lda aSwap
        bne as_ylong
        lda aMajLo
        sta vsVXf,x
        lda aMajHi
        sta vsVX,x
        lda aFrac
        sta vsVYf,x
        lda aMinHi
        sta vsVY,x
        jmp as_sign
as_ylong
        lda aMajLo
        sta vsVYf,x
        lda aMajHi
        sta vsVY,x
        lda aFrac
        sta vsVXf,x
        lda aMinHi
        sta vsVX,x
as_sign lda aSign
        beq as_x
        lda #0
        sec
        sbc vsVYf,x
        sta vsVYf,x
        lda #0
        sbc vsVY,x
        sta vsVY,x
as_x    lda aRight
        bne as_ret
        lda #0
        sec
        sbc vsVXf,x
        sta vsVXf,x
        lda #0
        sbc vsVX,x
        sta vsVX,x
as_ret  rts

; as_sub: if aNum >= aDx, subtract it. C set = it fitted.
as_sub  lda aNumLo
        sec
        sbc aDxLo
        sta aTmp
        lda aNumHi
        sbc aDxHi
        bcc ab_no
        sta aNumHi
        lda aTmp
        sta aNumLo
ab_no   rts

; ---------------------------------------------------------------------
; update_enemy_bullets: slots 11..14 fly on at their own speed (vsVX, vsVY);
; they end at any edge of the playfield.
; ---------------------------------------------------------------------
update_enemy_bullets
        ldx #11
ueb_loop
        lda vsActive,x
        beq ueb_next
        lda vsXf,x
        clc
        adc vsVXf,x
        sta vsXf,x
        lda vsXlo,x
        adc vsVX,x
        sta vsXlo,x
        ldy #0
        lda vsVX,x
        bpl ueb_x
        dey
ueb_x   tya
        adc vsXhi,x
        sta vsXhi,x
        bmi ueb_kill
        beq ueb_l
        lda vsXlo,x
        cmp #$58
        bcs ueb_kill
        bcc ueb_vert
ueb_l   lda vsXlo,x
        cmp #8
        bcc ueb_kill
ueb_vert
        lda vsYf,x
        clc
        adc vsVYf,x
        sta vsYf,x
        lda vsY,x
        adc vsVY,x
        sta vsY,x
        cmp #68
        bcc ueb_kill
        cmp #238
        bcc ueb_next
ueb_kill
        jsr ue_despawn
ueb_next
        inx
        cpx #15
        bcc ueb_loop
        rts

; =====================================================================
;  BOSS: up to five pieces in slots 6..10. Only the CORE
;  takes full damage; the armor stops shots. Below half HP it is enraged:
;  it attacks harder. This is the claw and what all bosses share; the vault and
;  the carrier have their own movement further down (BOSSES 2 AND 3).
; =====================================================================

; boss_update: state machine, called each frame from main_loop.
boss_update
        lda bossState
        bne bu_active
        ; inactive: comes in when every wave is sent and the screen is clear
        lda bossLoad
        beq bu_wait
        jmp boss_load
bu_wait
        lda wavesLeft
        ora waveCount
        bne bu_ret
        ldx #10
bu_clr  lda vsActive,x
        bne bu_ret
        dex
        cpx #6
        bcs bu_clr
        lda trClear
        cmp #TERR_OPEN
        bcc bu_ret
        jmp warn_start
bu_ret  rts
bu_active
        cmp #BS_FIGHT
        beq bu_fight
        cmp #BS_ENTER
        beq bu_enter
        cmp #BS_CLEAR
        bne bu_boom
        jmp stage_clear
bu_boom cmp #BS_WARN
        bne bu_bang
        jmp boss_warn
bu_bang jmp bu_dying
bu_enter
        ldy bossKind
        lda bossXlo
        sec
        sbc #BOSS_ENTER_SPEED
        sta bossXlo
        bcs bu_nb
        dec bossXhi
bu_nb   cmp bkHomeLo,y
        bne bu_place
        lda bossXhi
        cmp bkHomeHi,y
        bne bu_place
        lda #BS_FIGHT
        sta bossState
bu_place
        jmp boss_place_pieces
bu_fight
        lda bossFlash
        beq bf_move
        dec bossFlash
bf_move ldx bossKind
        beq bf_claw
        dex
        bne bf_carr
        jmp vault
bf_carr jmp carrier
bf_claw ldx bossMove
        beq bf_hover
        dex
        beq bf_tell
        dex
        beq bf_dash
        ; --- going home ---
        lda bossXlo
        clc
        adc #BOSS_BACK
        sta bossXlo
        lda bossXhi
        adc #0
        sta bossXhi
        beq bu_place
        lda bossXlo
        cmp #BOSS_HOME_LO
        bcc bu_place
        lda #BOSS_HOME_LO
        sta bossXlo
        lda #BM_HOVER
        sta bossMove
        ldy level
        lda lvBossRate,y
        sta bossFireTimer
        bne bu_place
bf_tell dec bossMoveT
        bne bu_place
        inc bossMove
        bne bu_place
bf_dash lda bossXlo
        sec
        sbc #BOSS_DASH
        sta bossXlo
        bcs bf_dlim
        dec bossXhi
bf_dlim lda bossXhi
        bne bu_place
        lda bossXlo
        cmp #BOSS_DASH_X
        bcs bu_place
        inc bossMove
        bne bu_place
bf_hover
        jsr boss_bob
        jsr boss_attack
        jmp boss_place_pieces

; boss_raging: C set = enraged (HP at or below half). Keeps X, Y.
boss_raging
        lda bossHalf
        cmp bossHP
        rts

; boss_bob: Y = center + sine. Enraged: the center follows the player.
boss_bob
        ldy bossKind
        cpy #1
        beq bb_foll
        jsr boss_raging
        bcc bb_sine
bb_foll
        lda bossPhase
        lsr
        bcs bb_sine
        lda bossYCenter
        cmp player_y
        beq bb_sine
        bcs bb_up
        cmp bkLow,y
        bcs bb_sine
        inc bossYCenter
        bne bb_sine
bb_up   cmp #111                ; ...and below the HUD
        bcc bb_sine
        dec bossYCenter
bb_sine inc bossPhase
        lda bossPhase
        and #63
        sta bossPhase
        tay
        lda sineTable,y
        clc
        adc bossYCenter
        sta bossY
        rts

; boss_attack: every lvBossRate frames start the next attack in baSeq.
; If too few bullet slots are free, wait and retry.
boss_attack
        lda #0
        sta baFrom
        dec bossFireTimer
        bne ba_ret
        jsr boss_raging
        lda bossAtk
        and #7
        bcc ba_calm             ; (carry still from boss_raging)
        ora #8
ba_calm sta aTmp
        lda bossKind
        asl
        asl
        asl
        asl
        ora aTmp
        tay
        lda baSeq,y
        cmp #BA_CHARGE
        bne ba_fire
        jmp ba_charge
ba_fire
        cmp #BA_LAUNCH
        bne ba_guns
        jmp ba_launch
ba_guns sta baType
        tay
        lda baShots,y
        sta baN
        ; --- enough free bullet slots? ---
        ldy #0
        ldx #14
ba_cnt  lda vsActive,x
        bne ba_cn
        iny
ba_cn   dex
        cpx #11
        bcs ba_cnt
        cpy baN
        bcs ba_shoot
        lda #2
        sta bossFireTimer
ba_ret  rts
ba_shoot
        jsr eb_alloc
        ldy #8
        jsr eb_spawn
        ldy baFrom
        bne ba_copy
        jsr aim_shot
        stx baFrom
        lda vsVX,x
        sta baVX
        lda vsVXf,x
        sta baVXf
        lda vsVY,x
        sta baVY
        lda vsVYf,x
        sta baVYf
ba_copy lda baVX
        sta vsVX,x
        lda baVXf
        sta vsVXf,x
        lda baVY
        sta vsVY,x
        lda baVYf
        sta vsVYf,x
        dec baN
        ldy baN
        lda baType
        beq ba_vol
        cmp #BA_PAIR
        beq ba_vol
        lda aSwap
        bne ba_fanx
        lda vsVYf,x
        clc
        adc fanLo,y
        sta vsVYf,x
        lda vsVY,x
        adc fanHi,y
        sta vsVY,x
        jmp ba_more
ba_fanx lda vsVXf,x
        clc
        adc fanLo,y
        sta vsVXf,x
        lda vsVX,x
        adc fanHi,y
        sta vsVX,x
        jmp ba_more
ba_vol  tya
        clc
        adc bossKind
        adc bossKind
        adc bossKind
        tay
        lda baPiece,y
        tay
        lda vsXlo,y
        sta vsXlo,x
        lda vsXhi,y
        sta vsXhi,x
        lda vsY,y
        sta vsY,x
ba_more lda baN
        beq ba_done
        jmp ba_shoot
ba_done inc bossAtk
        ldy level
        lda lvBossRate,y
        sta bossFireTimer
        rts
ba_charge
        lda #BM_TELL
        sta bossMove
        lda #BOSS_TELL
        sta bossMoveT
        jsr sfx_boss
        jmp ba_done

; boss_place_pieces: write slots 6..10 from the anchor plus bossOffX
; and bossOffY. White = just hit, yellow blink = about to charge.
boss_place_pieces
        ldy bossKind
        lda bkColor,y
        sta aTmp
        jsr boss_raging
        bcc bp_tell
        lda #2
        sta aTmp
bp_tell lda bossMove
        cmp #BM_TELL
        bne bp_go
        lda bossMoveT
        and #4
        beq bp_go
        lda #7
        sta aTmp
bp_go   ldy bossKind
        lda bkLast,y
        tay
        ldx #4
bp_loop lda bossXlo
        clc
        adc bossOffX,y
        sta vsXlo+6,x
        lda bossXhi
        adc #0
        sta vsXhi+6,x
        lda bossShape,x
        sta vsPtr+6,x
        lda bossY
        clc
        adc bossOffY,y
        sta vsY+6,x
        lda bossFlash
        beq bp_norm
        lda #1
        bne bp_col
bp_norm lda aTmp
        cpx #2
        bne bp_col
        lda #CORE_COLOR
bp_col  sta vsColor+6,x
        lda #1
        sta vsActive+6,x
        lda #0
        sta vsState+6,x
        dey
        dex
        bpl bp_loop
        lda vsY+6
        sec
        sbc bossGap
        sta vsY+6
        lda vsY+10
        clc
        adc bossGap
        sta vsY+10
        lda bossKind
        cmp #2
        beq bp_four
        lda bossPhase
        and #8
        beq bp_ret
        inc vsPtr+8
bp_ret  rts
bp_four lda #0
        sta vsActive+10
        lda #255
        sta vsY+10
        rts

; boss_hit: player bullet X touched the boss. The bullet is always used
; up, beams too, so one beam can hit only once. Keeps X.
boss_hit
        sty bhSlot
        lda vsY,x
        sec
        sbc bossY
        bcs bh_abs
        eor #$ff
        adc #1                  ; (carry is clear here)
bh_abs  ldy #0
        cmp #CORE_HALF
        bcs bh_arm
        lda bhSlot
        cmp #8
        bne bh_arm
        iny
bh_arm  lda vsExpand,x
        beq bh_look
        iny
        iny
bh_look lda bhDamage,y
        sta bhDmg
        lda #0
        sta vsActive,x
        sta vsExpand,x
        lda #255
        sta vsY,x
        lda bossState
        cmp #BS_FIGHT
        bne bh_ret
        lda bhDmg
        bne bh_hurt
        jmp sfx_clink
bh_hurt lda #BOSS_FLASH_FRAMES
        sta bossFlash
        lda bossHP
        sec
        sbc bhDmg
        beq bh_dead
        bcc bh_dead
        sta bossHP
        jsr sfx_core
        jmp boss_bar
bh_dead lda #0
        sta bossHP
        sta bdNext
        lda #BS_DYING
        sta bossState
        lda #BOSS_DEATH_FRAMES
        sta bossDeathTimer
        lda #11
        sta bdTick
        ldy #4
bh_ex   lda #1
        sta vsState+6,y
        dey
        bpl bh_ex
        lda #0                  ; its bullets vanish with it
        sta vsActive+11
        sta vsActive+12
        sta vsActive+13
        sta vsActive+14
        lda #255
        sta vsY+11
        sta vsY+12
        sta vsY+13
        sta vsY+14
        jsr sfx_explosion
        jmp boss_bar
bh_ret  rts

; boss_spawn: initialise an entering boss
boss_spawn
        lda #BS_ENTER
        sta bossState
        ldy level
        lda lvBossHP,y
        sta aTmp
        lsr
        lsr
        sta bossHalf
        ldy bossKind
        ldx bkHP,y
        lda aTmp
bs_hp   dex
        bmi bs_hpok
        sec
        sbc bossHalf
        bne bs_hp
bs_hpok sta bossHP
        lsr
        sta bossHalf
        ldy level
        lda lvBossRate,y
        sta bossFireTimer
        lda #$54                ; X = 340 (hi=1, lo=$54)
        sta bossXlo
        lda #1
        sta bossXhi
        lda #130
        sta bossY
        sta bossYCenter
        lda #0
        sta bossPhase
        sta bossFlash
        sta bossGap
        sta aimSpd
        sta bossMove            ; BM_HOVER
        sta bossAtk
        lda #VAULT_SHUT
        sta bossMoveT
        lda #1
        sta crDir
        ldx #3
bs_txt  lda label_boss,x
        sta BUF_A+60,x          ; HUD row 1, col 20
        sta BUF_B+60,x
        dex
        bpl bs_txt
        jsr boss_bar
        jmp boss_place_pieces

; boss_bar: HUD row 1, cols 25-38: one red block per 2 HP.
boss_bar
        lda bossHP
        clc
        adc #1
        lsr
        sta aTmp
        ldy #0
bbr_lp  lda #2
        sta COLORRAM+65,y
        lda #52
        cpy aTmp
        bcc bbr_put
        lda #0
bbr_put sta BUF_A+65,y
        sta BUF_B+65,y
        iny
        cpy #14
        bcc bbr_lp
        rts

; bu_dying: pieces flicker and blow up one by one, then the next stage.
bu_dying
        dec bossDeathTimer
        beq bd_done
        lda bossDeathTimer
        ldx #1
        and #2
        beq bd_col
        ldx #7
bd_col  txa
        ldx #4
bd_clp  sta vsColor+6,x
        dex
        bpl bd_clp
        dec bdTick
        beq bd_bang
        ldy bdNext
        cpy #5
        bcs bd_ret
        ldx bdOrder,y
        lda bdTick
        jsr blast_shape
        sta vsPtr,x
bd_ret  rts
bd_bang
        lda #11
        sta bdTick
        ldy bdNext
        ldx bdOrder,y
        jsr ue_despawn
        inc bdNext
        lda #FX_BANG
        sta fxTimer
        jmp sfx_explosion
bd_done
        jsr sfx_finale
        lda #0
        ldy #BOSS_BONUS
        jsr add_score
        jmp clear_start

; stage_next: STAGE CLEAR is over (from stage_clear).
stage_next
        php
        sei
        sed
        lda stageNum
        cmp #$99
        beq bd_max
        clc
        adc #1
        sta stageNum
bd_max  plp
        lda level
        cmp #LV_MAX
        bcs bd_next
        inc level
bd_next jsr boss_next
        jmp stage_begin

; =====================================================================
;  BOSS WARNING
;  The way is clear for the boss: WARNING flies in from the right, blinks in
;  the color of this boss and leaves to the left. Then the boss comes. Same
;  letters as STAGE CLEAR (cl_char), painted into the blocks of the title
;  letters. Slots 6-10, free because no enemy is left.
; =====================================================================
WA_HOLD     = 64
WA_CHARS    = 7

; warn_start: instead of an immediate boss_spawn.
warn_start
        lda #BS_WARN
        sta bossState
        jsr boss_alarm
        ldx #15
ws_ch   lda waGlyphs,x
        sta CHARSET+CL_L*8,x
        dex
        bpl ws_ch
        ldx #6
        lda #$aa
ws_row  sta clRow,x
        dex
        bpl ws_row
        lda #WA_HOLD
        sta clHold
        lda #CL_FAR
        sta clDist
        ldx #0
        stx clStep
        txa
ws_wipe sta CL_WORD3,x
        sta CL_WORD3+64,x
        inx
        bne ws_wipe
        rts

; boss_warn: one frame of it (from boss_update).
boss_warn
        ldx clStep
        cpx #WA_CHARS
        bcs wa_fly
        inc clStep
        txa
        adc #CL_CHARS+1
        tax
        jmp cl_char
wa_fly  jsr cl_move
        bcc wa_put
        jmp boss_spawn
wa_put  ldx #4
wa_lp   lda clHold
        beq wa_left
        lda waX,x
        clc
        adc clDist
        sta vsXlo+6,x
        lda #0
        rol
        bpl wa_hi
wa_left lda waX,x
        sec
        sbc clDist
        bcs wa_l
        lda #0
wa_l    sta vsXlo+6,x
        lda #0
wa_hi   sta vsXhi+6,x
        lda #WA_Y
        sta vsY+6,x
        txa
        clc
        adc #CL_WORD3/64
        sta vsPtr+6,x
        lda #1
        sta vsState+6,x
        sta vsActive+6,x
        ldy bossKind
        lda clHold
        and #8
        beq wa_col
        ldy #3
wa_col  lda waColor,y
        sta vsColor+6,x
        dex
        bpl wa_lp
        rts
WA_Y        = 112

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
        lda #LIFE_FIRST
        sta nextLife
        lda #0
        sta lifeFlash
        sta pkPend
        ldx #PICKUP_SLOT
        jsr ue_despawn
power_loss
        lda #0
        sta pwSpread
        sta pwSpeed
        sta pwShield
        sta pkNext
        lda #SHIP_SLOW
        sta shipSpeed
combo_reset
        lda #1
        sta comboMult
        lda #COMBO_STEP
        sta comboNeed
        rts

; ---------------------------------------------------------------------
; combo_kill: end of kill_enemy_y, Y = enemy slot. Raises the combo, adds
; the points and drops a pickup if this was the last of its formation.
; Enemies that ram you or fly past don't count. Keeps X and Y.
; ---------------------------------------------------------------------
combo_kill
        stx ckX
        sty ckY
        jsr ck_count
        lda #SCORE_PER_KILL
        ldy #0
        jsr add_score
        ldy ckY
        ldx vsWave-6,y
        dec waveAlive,x
        bne ck_ret
        lda vsActive+PICKUP_SLOT
        bne ck_wait
        lda vsXlo,y
        sta vsXlo+PICKUP_SLOT
        lda vsXhi,y
        sta vsXhi+PICKUP_SLOT
        lda vsY,y
        jsr pick_put
        jmp ck_ret
ck_wait lda vsY,y
        sta pkPend
ck_ret  ldx ckX
        ldy ckY
        rts

; ck_count: one more kill for the combo. Keeps X, Y.
ck_count
        lda #COMBO_TIME
        sta comboTimer
        lda comboMult
        cmp #COMBO_MAX
        bcs cc_ret
        dec comboNeed
        bne cc_ret
        lda #COMBO_STEP
        sta comboNeed
        inc comboMult
cc_ret  rts

; add_score: add A (BCD tens) and Y (BCD hundreds) x the multiplier. Stops at
; 999999. Interrupts are off for one addition at a time: they must not run in
; decimal mode, and the sprite multiplexer can't wait for all five.
add_score
        sta ptLo
        sty ptHi
        ldx comboMult
ps_lp   php
        sei
        sed
        clc
        lda score
        adc ptLo
        sta score
        lda score+1
        adc ptHi
        sta score+1
        lda score+2
        adc #0
        bcc ps_ok
        lda #$99
        sta score
        sta score+1
ps_ok   sta score+2
        plp
        dex
        bne ps_lp
        rts

; ---------------------------------------------------------------------
; pick_put: show the next pickup at height A; its X is already set.
; ---------------------------------------------------------------------
pick_put
        cmp #74
        bcs pp_low
        lda #74
pp_low  cmp #222
        bcc pp_y
        lda #221
pp_y    sta vsY+PICKUP_SLOT
        lda pkNext
        tax
        clc
        adc #1
        and #3
        sta pkNext
        cpx #PK_BONUS
        beq pp_type
        lda pwSpread,x
        beq pp_type
        ldx #PK_BONUS
pp_type stx pkType
        txa
        clc
        adc #SPR_PICK
        sta vsPtr+PICKUP_SLOT
        lda #PICK_COLOR
        sta vsColor+PICKUP_SLOT
        lda #1
        sta vsActive+PICKUP_SLOT
        ldx #PICKUP_SLOT
        jmp terr_fit

; pickup_update: drift left with the stars, blink, and be collected.
pickup_update
        inc pkTick
        lda vsActive+PICKUP_SLOT
        beq pk_none
        lda vsXlo+PICKUP_SLOT
        bne pk_left
        lda vsXhi+PICKUP_SLOT
        beq pk_off
        dec vsXhi+PICKUP_SLOT
pk_left dec vsXlo+PICKUP_SLOT
        lda vsXhi+PICKUP_SLOT
        bne pk_on
        lda vsXlo+PICKUP_SLOT
        cmp #8
        bcs pk_on
pk_off  ldx #PICKUP_SLOT
        jmp ue_despawn
pk_on   ldx #PICKUP_SLOT
        jsr terr_steer
        ldy #PICK_COLOR
        lda pkTick
        and #8
        beq pk_col
        ldy #1
pk_col  sty vsColor+PICKUP_SLOT
        lda playerState
        cmp #PS_EXPLODE
        beq pk_ret
        lda #PICK_HITW
        sta cphW
        lda #PICK_HITH
        sta cphH
        ldx #PICKUP_SLOT
        jsr cph_overlap
        bcc pk_ret
        jsr ue_despawn
        ldx pkType
        cpx #PK_BONUS
        beq pk_pts
        lda #1
        sta pwSpread,x
        cpx #PK_SPEED
        bne pk_ship
        lda #SHIP_FAST
        sta shipSpeed
pk_ship jsr ship_shape
        jmp sfx_pickup
pk_pts  lda #0
        ldy #PICK_BONUS
        jsr add_score
        jmp sfx_pickup
pk_none lda pkPend
        beq pk_ret
        ldx bossState
        bne pk_ret
        stx pkPend
        ldx #$54
        stx vsXlo+PICKUP_SLOT
        ldx #1
        stx vsXhi+PICKUP_SLOT
        jmp pick_put
pk_ret  rts

; shield_break: from player_hit. The shield takes the hit; you keep the ship,
; your powers and the combo, and can't be hit for a moment.
shield_break
        lda #0
        sta pwShield
        lda #PS_INVULN
        sta playerState
        lda #SHIELD_GRACE
        sta playerTimer
        jsr ship_shape
        jmp sfx_shield

; spread_shots: after a normal shot, add two that fan out. The straight shot
; always comes first. Slots that are free or hold older side shots will do;
; with just one of them (fast tapping) a single side shot flies, up and down
; in turn.
spread_shots
        lda pwSpread
        beq sps_ret
        ldy #0
        ldx #5
sps_cnt lda vsActive,x
        beq sps_use
        lda vsVY,x
        beq sps_nx
sps_use iny
sps_nx  dex
        bpl sps_cnt
        cpy #2
        bcs sps_two
        tya
        beq sps_ret
        lda spAlt
        eor #SPREAD_VY xor (256-SPREAD_VY)
        sta spAlt
        jmp sps_one
sps_two
        lda #256-SPREAD_VY
        jsr sps_one
        lda #SPREAD_VY
sps_one sta spVY
        jsr spawn_player_bullet
        lda spVY
        sta vsVY,x
        lda #SPR_SIDE
        sta vsPtr,x
        lda #SPREAD_LIFE
        sta vsExplodeTimer,x
sps_ret rts

; take_side: from spawn_player_bullet when all six slots are in use. The side
; shot with the least time left gives up its slot, so a spread never costs you
; a straight shot or a beam.
take_side
        lda #$ff
        sta spOld
        ldx #5
ts_lp   lda vsVY,x
        beq ts_nx
        lda vsExplodeTimer,x
        cmp spOld
        bcs ts_nx
        sta spOld
        stx spSlot
ts_nx   dex
        bpl ts_lp
        lda spOld
        bmi ts_ret
        ldx spSlot
        jmp spb_do
ts_ret  rts

; ---------------------------------------------------------------------
; combo_hud: once per frame: combo countdown, extra ships, and the HUD
; cells for both (row 0: cols 14-15 multiplier, 17, 19 and 21 powers).
; ---------------------------------------------------------------------
combo_hud
        lda bossState
        bne cb_life
        lda comboTimer
        beq cb_life
        dec comboTimer
        bne cb_life
        jsr combo_reset
        ; --- extra ship? ---
cb_life lda score+2
        cmp nextLife
        bcc cb_flash
        php
        sei
        sed
        lda nextLife
        clc
        adc #LIFE_STEP
        bcc cb_goal
        lda #$ff
cb_goal sta nextLife
        plp
        lda lives
        cmp #9
        bcs cb_flash
        inc lives
        lda #LIFE_FLASH
        sta lifeFlash
        jsr sfx_life
cb_flash
        lda lifeFlash
        beq cb_mult
        dec lifeFlash
        ldy #HUD_COLOR
        lda lifeFlash
        and #8
        beq cb_lcol
        ldy #5
cb_lcol sty COLORRAM+52
        ; --- multiplier ---
cb_mult ldx #0
        ldy #0
        lda comboMult
        cmp #2
        bcc cb_mput
        lda bossState
        bne cb_mshow
        lda comboTimer
        cmp #COMBO_WARN
        bcs cb_mshow
        and #4
        beq cb_mput
cb_mshow
        ldx #CH_X
        lda comboMult
        clc
        adc #DIGIT_BASE
        tay
cb_mput stx BUF_A+14
        stx BUF_B+14
        sty BUF_A+15
        sty BUF_B+15
        lda #7
        sta COLORRAM+14
        sta COLORRAM+15
        ; --- powers ---
        ldx #2
cb_pw   txa
        asl
        tay
        lda pwSpread,x
        beq cb_pput
        txa
        clc
        adc #CH_ICON
cb_pput sta BUF_A+17,y
        sta BUF_B+17,y
        lda #3
        sta COLORRAM+17,y
        dex
        bpl cb_pw
        rts


!if * > $5800 { !error "stage code runs into the splash data at $5800" }

; =====================================================================
;  BOOT SPLASH DATA (VIC bank 1) — aretype.kla, Koala format:
;  2-byte load address, 8000B bitmap, 1000B screen, 1000B colram, 1B bg.
;  Regenerate with: npx retropixels -c yuv -r 16 -d bayer8x8 \
;                       -o aretype.kla aretype.png
;  Screen RAM must be $0400-aligned and the bitmap $2000-aligned inside
;  the bank; $4000 holds the music, so the bitmap takes $6000.
; =====================================================================
* = $5800
splash_colram   !binary "aretype.kla",1000,9002
* = $5c00
splash_screen   !binary "aretype.kla",1000,8002
* = $6000
splash_bitmap   !binary "aretype.kla",8000,2
splash_bg       !binary "aretype.kla",1,10002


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
        ldx #0
tt_lp   !for k, 0, 7 {
        lda rock_glyphs+k*ROCK_TILES,x
        sta CHARSET+TILE_ROCK*8+k*ROCK_TILES,x
        }
        inx
        cpx #ROCK_TILES
        bne tt_lp
        jsr cl_save
        jmp tu_tiles

; terr_reset: open sky everywhere (from fill_front_from_map, interrupts off).
terr_reset
        ldx #63
tz_lp   lda #0
        sta trTop,x
        lda #255
        sta trBot,x
        dex
        bpl tz_lp
        sta trNewB
        ldx #63
        lda #0
tz_tu   sta trTur,x
        dex
        bpl tz_tu
        sta tuOn
        sta tuOn+1
        sta tuOn+2
        sta tuOn+3
        sta trTNext
        sta trNewTu
        ldx #1
        stx trLen
        stx trOff
        dex
        stx trNewT
        stx trHead
        stx trCCur
        stx trCNext
        stx trFCur
        stx trFNext
        stx trKNext
        lda #10
        sta trCol
        lda #TERR_OPEN
        sta trClear
terr_colors
        lda lvRockHi,x
        sta BGCOL1
        lda lvRockLo,x
        sta BGCOL2
        rts

; terr_stage: start the script of this stage (from stage_begin; the screen is
; clear then). trOff goes last: the interrupt may come at any point.
terr_stage
        ldx level
        lda tsStart,x
        sta trPos
        lda #1
        sta trLen
        jsr terr_colors
        lda #0
        sta trOff
        rts

; terr_title: rocks along the bottom of the title screen (from enter_title, the
; playfield is freshly built; colors are those of stage 1).
terr_title
        lda #tsTitle-tsData
        sta trPos
        lda #1
        sta trLen
        lda #0
        sta trOff
        rts

; terr_waves: a formation has been sent. Near the end of the stage the terrain
; levels out, so that the sky is open when the boss comes.
terr_waves
        lda #TERR_LAST
        cmp wavesLeft
        bcc tw_ret
        lda #1
        sta trOff
tw_ret  rts

; ---------------------------------------------------------------------
; terr_visible: from advance_map (interrupt), just after the buffer flip: the
; column from the cache is now screen column 39.
; ---------------------------------------------------------------------
terr_visible
        ldx trHead
        inx
        txa
        and #63
        sta trHead
        clc
        adc #39
        and #63
        tax
        lda trNewT
        sta trTop,x
        lda trNewB
        sta trBot,x
        jsr tu_visible
        lda trNewB
        eor #255
        ora trNewT
        beq tv_flat
        lda #0
        sta trClear
        rts
tv_flat lda trClear
        cmp #TERR_OPEN
        bcs tv_ret
        inc trClear
tv_ret  rts

; ---------------------------------------------------------------------
; terr_column: next column. The stars are already in map_rightcol_cache;
; put the rock over them and work out the limits (interrupt).
; ---------------------------------------------------------------------
terr_column
        jsr tk_main
        jmp tu_column
tk_main
        lda trCCur
        sta trCPrev
        lda trCNext
        sta trCCur
        lda trFCur
        sta trFPrev
        lda trFNext
        sta trFCur
        lda trKNext
        sta trKCur
        lda trTNext
        sta trTCur
        lda #0
        sta trTNext
        ldx trPhase
        inx
        cpx #6
        bcc tk_ph
        ldx #0
tk_ph   stx trPhase
        ; --- what does the script want? ---
        lda trOff
        beq tk_step
        lda trCol
        cmp #10
        bcc tk_step
        lda #0
        sta trCTgt
        sta trFTgt
        beq tk_move
tk_step dec trLen
        bne tk_move
        ldx trPos
        lda tsData,x
        bne tk_seg
        lda tsData+1,x
        tax
        lda tsData,x
tk_seg  sta trFlag
        ldy #10
        cmp #TURR
        bcc tk_sl
        ldy #0
tk_sl   sty trCol
        and #31
        sta trLen
        lda tsData+1,x
        and #15
        sta trFTgt
        lda tsData+1,x
        lsr
        lsr
        lsr
        lsr
        sta trCTgt
        inx
        inx
        stx trPos
        ; --- one row toward it ---
tk_move ldy trCol
        lda #0
        cpy #10
        bcs tk_k
        inc trCol
        lda trFlag
        and #TURR
        beq tk_nt
        lda trTurr,y
        sta trTNext
tk_nt   lda trKind,y
        bit trFlag
        bmi tk_k
        lda trKind+10,y
        bvs tk_k
        lda #0
tk_k    sta trKNext
        ldx trCCur
        cpx trCTgt
        beq tk_c
        bcs tk_cm
        inx
        bcc tk_c
tk_cm   dex
tk_c    stx trCNext
        ldx trFCur
        cpx trFTgt
        beq tk_f
        bcs tk_fm
        inx
        bcc tk_f
tk_fm   dex
tk_f    stx trFNext
        ; --- ceiling: rows 2 .. height+1 ---
        ldx trCCur
        inx
        ldy trKCur
        lda mcBody,y
        beq tk_cr
        bne tk_cmx
tk_cml  sta map_rightcol_cache,x
        dex
tk_cmx  cpx #2
        bcs tk_cml
        ldx trCCur
        beq tk_cno
        lda mcLow,y
        sta map_rightcol_cache+1,x
        jmp tk_ceil
tk_cl   lda rowTile,x
        clc
        adc trPhase
        sta map_rightcol_cache,x
        dex
tk_cr   cpx #2
        bcs tk_cl
        ldx trCCur
        ldy #ROCK_CDOWN
        lda trCNext
        cmp trCCur
        beq tk_cp
        bcs tk_cs
tk_cp   ldy #ROCK_CUP
        lda trCCur
        cmp trCPrev
        bcc tk_cs
        txa
        beq tk_ct
        lda rowTile+1,x
        clc
        adc trPhase
        adc #ROCK_CFLAT
        sta map_rightcol_cache+1,x
        lda trKCur
        cmp #9
        bcc tk_ceil
        cpx #2
        bcc tk_ceil
        adc #TILE_PODC-10
        sta map_rightcol_cache,x
        adc #3
        sta map_rightcol_cache+1,x
tk_ceil txa
        asl
        asl
        asl
        adc #TERR_TOP
        bne tk_ct
tk_cs   tya
        clc
        adc rowTile+2,x
        adc trPhase
        sta map_rightcol_cache+2,x
        txa
        asl
        asl
        asl
        adc #TERR_TOP+4
        bne tk_ct
tk_cno  lda #0
tk_ct   sta trNewT
        ; --- floor: rows 23-height .. 22 ---
tk_floor
        lda #23
        sec
        sbc trFCur
        tax
        sta tkCnt
        ldy trKCur
        lda mcBody,y
        beq tk_fr
        bne tk_fmx
tk_fml  sta map_rightcol_cache,x
        inx
tk_fmx  cpx #23
        bcc tk_fml
        ldx tkCnt
        cpx #23
        bcs tk_fnone
        lda mcUp,y
        sta map_rightcol_cache,x
        jmp tk_flim
tk_fl   lda rowTile,x
        adc trPhase
        sta map_rightcol_cache,x
        inx
tk_fr   cpx #23
        bcc tk_fl
        ldx tkCnt
        ldy #ROCK_FUP
        lda trFNext
        cmp trFCur
        beq tk_fp
        bcs tk_fs
tk_fp   ldy #ROCK_FDOWN
        lda trFCur
        cmp trFPrev
        bcc tk_fs
        tay
        beq tk_fnone
        lda rowTile,x
        clc
        adc trPhase
        adc #ROCK_FFLAT
        sta map_rightcol_cache,x
        lda trKCur
        cmp #9
        bcc tk_flim
        cpy #3
        bcc tk_flim
        adc #TILE_PODF-10
        sta map_rightcol_cache,x
        adc #3
        sta map_rightcol_cache+1,x
tk_flim lda trFCur
        asl
        asl
        asl
        eor #255
        sec
        adc #TERR_BOT
        sta trNewB
        rts
tk_fs   tya
        clc
        adc rowTile-1,x
        adc trPhase
        sta map_rightcol_cache-1,x
        lda trFCur
        asl
        asl
        asl
        eor #255
        sec
        adc #TERR_BOT-4
        sta trNewB
        rts
tk_fnone
        lda #255
        sta trNewB
        rts
tkCnt       !byte 0             ; scratch: first solid row of the floor

; ---------------------------------------------------------------------
; terr_frame: once per frame, before anything asks tr_at: take scroll position
; and ring start together, so the interrupt can't change one in between.
; ---------------------------------------------------------------------
terr_frame
        sei
        lda trHead
        sta trHd
        lda fine_x
        cli
        clc
        adc #24
        sta trOfs
        rts

; tr_at: A = sprite X low, Y = X high -> Y = ring index of that column.
; Keeps X.
tr_at   sec
        sbc trOfs
        sta tcLo
        tya
        sbc #0
        bmi ta_left
        lsr
        lda tcLo
        ror
        lsr
        lsr
        cmp #40
        bcc ta_ok
        lda #39
        bne ta_ok
ta_left lda #0
ta_ok   clc
        adc trHd
        and #63
        tay
        rts

; terr_hits: does the ship or a bullet touch rock? The ship is tested at its
; tail (10 lines high) and near the nose (3 lines).
terr_hits
        lda trClear
        cmp #TERR_OPEN
        bcc th_go
        rts
th_go
        lda playerState
        bne th_shots
        lda player_x_hi
        sta tcT
        lda player_x
        clc
        adc #2
        bcc th_t1
        inc tcT
th_t1   ldy tcT
        jsr tr_at
        lda player_y
        clc
        adc #7
        cmp trTop,y
        bcc th_crash
        adc #7
        cmp trBot,y
        bcs th_crash
        lda player_x_hi
        sta tcT
        lda player_x
        clc
        adc #20
        bcc th_n1
        inc tcT
th_n1   ldy tcT
        jsr tr_at
        lda player_y
        clc
        adc #9
        cmp trTop,y
        bcc th_crash
        adc #1
        cmp trBot,y
        bcc th_shots
th_crash
        jsr player_hit
        ; --- all bullets, yours and theirs: slots 14..11 and 5..0 ---
th_shots
        ldx #14
th_lp   lda vsActive,x
        beq th_next
        ldy vsXhi,x
        lda vsXlo,x
        clc
        adc #12
        bcc th_x
        iny
th_x    jsr tr_at
        lda vsY,x
        clc
        adc #11
        cmp trTop,y
        bcc th_top
        cmp trBot,y
        bcc th_next
        lda #2
        bne th_side
th_top  lda #1
th_side cpx #6
        bcs th_gone
        jsr tu_hit
th_gone jsr ue_despawn
th_next dex
        bmi th_ret
        cpx #10
        bne th_lp
        ldx #5
        bne th_lp
th_ret  rts

; ---------------------------------------------------------------------
; terr_steer: keep sprite X (enemy or pickup) out of the rock: move it up or
; down by at most trStep. Looks a little ahead of it. terr_fit: at once, for
; things that appear. Both keep X.
; ---------------------------------------------------------------------
terr_fit
        lda #255
        sta trStep
        jsr ts_all
        lda #TERR_STEP
        sta trStep
        rts
terr_steer
        txa
        eor trOfs
        lsr
        bcc ts_no
ts_all  lda trClear
        cmp #TERR_OPEN
        bcs ts_no
        lda vsActive,x
        beq ts_no
        lda vsState,x
        beq ts_go1
ts_no   rts
ts_go1
        ldy vsXhi,x
        lda vsXlo,x
        sec
        sbc #8
        bcs ts_x
        dey
ts_x    jsr tr_at
        lda trTop,y
        sta tcT
        lda trBot,y
        sta tcB
        ldy vsXhi,x
        lda vsXlo,x
        clc
        adc #20
        bcc ts_x2
        iny
ts_x2   jsr tr_at
        lda trTop,y
        cmp tcT
        bcc ts_b
        sta tcT
ts_b    lda trBot,y
        cmp tcB
        bcs ts_c
        sta tcB
ts_c    lda vsY,x
        clc
        adc #3
        sta tcLo
        lda tcT
        sec
        sbc tcLo
        bcc ts_low
        beq ts_low
        cmp trStep
        bcc ts_dn
        lda trStep
ts_dn   sta tcLo
        lda #1
        bne ts_go
ts_low  lda vsY,x
        clc
        adc #17
        bcs ts_ret2
        sec
        sbc tcB
        bcc ts_ret2
        beq ts_ret2
        cmp trStep
        bcc ts_up
        lda trStep
ts_up   eor #255
        clc
        adc #1
        sta tcLo
        lda #255
ts_go   sta vsVY,x
        lda vsY,x
        clc
        adc tcLo
        sta vsY,x
        lda vsBaseY,x
        clc
        adc tcLo
        sta vsBaseY,x
ts_ret2 rts

; terr_middle: put a new ship in the middle of the gap (player_respawn).
terr_middle
        lda trClear
        cmp #TERR_OPEN
        bcs tm_ret
        lda player_x
        ldy player_x_hi
        jsr tr_at
        lda trTop,y
        bne tm_t
        lda #TERR_TOP
tm_t    sta tcT
        lda trBot,y
        cmp #TERR_BOT
        bcc tm_b
        lda #TERR_BOT
tm_b    clc
        adc tcT
        ror
        sec
        sbc #10
        sta player_y
tm_ret  rts

; terr_box: clear the place of the score table if there is rock behind it.
terr_box
        lda trClear
        cmp #TERR_OPEN
        bcs tm_ret
        lda #<(BUF_A+7*40+13)
        sta zp_dst
        lda #>(BUF_A+7*40+13)
        sta zp_dst+1
        ldx #13
tb_row  txa
        eor #255
        sec
        adc #20
        tay
        lda floor_color_tbl,y
        sta hsColor
        ldy #13
tb_col  lda #0
        jsr hs_put
        dey
        bpl tb_col
        lda zp_dst
        clc
        adc #40
        sta zp_dst
        bcc tb_nc
        inc zp_dst+1
tb_nc   dex
        bne tb_row
        rts
; =====================================================================
;  THE SHIP: tilts when it climbs or dives, and its engine flame flickers
; =====================================================================
; ship_shape: pick the shape from the keys and the shield. Every frame while
; you fly it (player_update), and when it or the shield appears. Keeps X.
ship_shape
        ldy #0
        lda keyrow4
        and #%00100010
        cmp #%00100000
        bne shs_nu
        ldy #2
shs_nu  cmp #%00000010
        bne shs_nd
        ldy #4
shs_nd  lda pwShield
        beq shs_set
        iny
shs_set lda shipPtr,y
        sta BUF_A+$3f8
        sta BUF_B+$3f8
; ship_flame: one frame of the engine flame (the title screen uses it too). Keeps X.
ship_flame
        inc shipTick
        lda shipTick
        and #3
        bne shs_ret
        lda shipTick
        lsr
        lsr
        and #3
        tay
        lda flameTop,y
        sta player_sprite+30
        sta ship_shield+30
        sta ship_up+30
        sta ship_up_s+30
        sta ship_down+30
        sta ship_down_s+30
        lda flameLow,y
        sta player_sprite+33
        sta ship_shield+33
        sta ship_up+33
        sta ship_up_s+33
        sta ship_down+33
        sta ship_down_s+33
shs_ret rts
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
        lda #0
        sta SPMC
        sta $d010
        lda #255
        sta YXPAND
        lda #7
        sta SPMC0
        lda #2
        sta SPMC1
        lda logoPtrs
        sta BUF_A+$3f8
        sta BUF_B+$3f8
        lda tsOn
        bne tsh_fly
        dec tsWait
        bne tsh_ret
        lda #0
        sta tsXlo
        sta tsXhi
        inc tsOn
tsh_fly lda tsXlo
        clc
        adc #2
        sta tsXlo
        bcc tsh_x
        inc tsXhi
tsh_x   lda tsXhi
        beq tsh_y
        lda tsXlo
        cmp #<344
        bcc tsh_y
        lda #TS_PAUSE
        sta tsWait
        dec tsOn
        rts
tsh_y   inc tsPhase
        lda tsPhase
        lsr
        and #63
        tax
        clc
        adc #12
        and #63
        lsr
        lsr
        lsr
        tay
        lda sineTable,x
        cmp #$80
        ror
        sta tsY
        cmp #$80
        ror
        clc
        adc tsY
        clc
        adc #TS_Y
        sta tsY
        lda tsTilt,y
        sta tsPtr
        jmp ship_flame
tsh_ret rts

; title_irq: raster interrupt at TS_LINE, only while the ship is under way.
title_irq
        lda VICIRQ
        sta VICIRQ
        lda tsXlo
        sta VIC
        lda tsY
        sta VIC+1
        lda tsXhi
        sta $d010
        lda #%00000001
        sta SPMC
        lda #SHIP_COLOR_NORMAL
        sta SP0COL
        lda #%11111110
        sta YXPAND
        lda tsPtr
        sta BUF_A+$3f8
        sta BUF_B+$3f8
        jmp mux_done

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
        lda #0
        sta trNewTu
        ldy trTCur
        beq tc_ret
        cpy #3
        bcs tc_floor
        ldx trCCur
        beq tc_ret
        lda trKCur
        bne tc_c
        lda rowTile+1,x
        clc
        adc trPhase
        sta map_rightcol_cache+1,x
tc_c    lda tuTiles+8-1,y
        sta map_rightcol_cache+2,x
        lda tuTiles+10-1,y
        sta map_rightcol_cache+3,x
        inx
        inx
        stx trNewRow
        lda trNewT
        clc
        adc #16
        sta trNewT
        sty trNewTu
tc_ret  rts
tc_floor
        lda trFCur
        beq tc_ret
        lda #23
        sec
        sbc trFCur
        tax
        lda trKCur
        bne tc_f
        lda rowTile,x
        clc
        adc trPhase
        sta map_rightcol_cache,x
tc_f    lda tuTiles+6-3,y
        sta map_rightcol_cache-1,x
        lda tuTiles-3,y
        sta map_rightcol_cache-2,x
        dex
        dex
        stx trNewRow
        lda trNewB
        sec
        sbc #16
        sta trNewB
        sty trNewTu
        rts

; tu_visible: from terr_visible (interrupt): the cached column came on screen as
; ring entry X. The left half of a turret starts a new entry. Keeps X.
tu_visible
        lda trNewTu
        sta trTur,x
        lsr
        bcc tv2_ret
        ldy tuNext
        sta tuSide,y
        txa
        sta tuCol,y
        lda trNewRow
        sta tuRow,y
        lda #TU_FIRST
        sta tuTimer,y
        lda #0
        sta tuPose,y
        sta tuShown,y
        lda #1
        sta tuOn,y
        iny
        tya
        and #3
        sta tuNext
tv2_ret rts

; tu_draw: from advance_map (interrupt), right after the flip: the new front
; buffer is complete and the back buffer will be copied from it, so changing the
; front is enough. Wipes a turret that was shot, or turns one barrel.
tu_draw ldx #3
td_find lda tuOn,x
        cmp #2
        beq td_wipe
        dex
        bpl td_find
        ldx tuTurn
        dex
        bpl td_turn
        ldx #3
td_turn stx tuTurn
        lda tuOn,x
        beq td_ret
        ldy tuPose,x
        tya
        cmp tuShown,x
        beq td_ret
        sta tuShown,x
        asl
        sta tdTile
        lda tuSide,x
        bne td_fl
        lda tdTile
        clc
        adc #10
        sta tdTile
        lda tuRow,x
        clc
        adc #1
        bne td_put
td_fl   lda tuRow,x
td_put  jsr td_addr
        bcs td_ret
        ldx tdTile
        lda tuTiles,x
        sta (zp_fsrc),y
        iny
        lda tuTiles+1,x
        sta (zp_fsrc),y
td_ret  rts
td_wipe lda #0
        sta tuOn,x
        lda tuRow,x
        clc
        adc #1
        jsr td_none
        lda tuRow,x
td_none jsr td_addr
        bcs td_ret
        lda #0
        sta (zp_fsrc),y
        iny
        sta (zp_fsrc),y
        rts

; td_addr: A = row, X = entry -> zp_fsrc, Y = screen column. C set = not
; completely on screen. Keeps X.
td_addr stx tdKeep
        tax
        jsr front_row_addr
        ldx tdKeep
        lda tuCol,x
        sec
        sbc trHead
        and #63
        tay
        cpy #39
        rts

; ---------------------------------------------------------------------
; turrets: every frame. Each one turns its barrel toward the player and fires
; every lvTurret frames, but never in a frame in which an enemy has aimed.
; ---------------------------------------------------------------------
turrets lda trClear
        cmp #TERR_OPEN
        bcc tu_some
        rts
tu_some
        ldx #3
tu_lp   lda tuOn,x
        cmp #1
        beq tu_live
tu_skip jmp tu_next
tu_live jsr tu_place
        cpy #48
        bcc tu_on
        lda #0
        sta tuOn,x
        beq tu_skip
tu_on   cpy #38
        bcs tu_skip
        ; --- barrel: left, up or right? ---
        ldy #0
        lda player_x
        sec
        sbc tuXlo
        sta tuTmp
        lda player_x_hi
        sbc tuXhi
        bmi tu_near
        ldy #2
        bne tu_pose
tu_near cmp #$ff
        bne tu_pose
        lda tuTmp
        cmp #256-28
        bcc tu_pose
        iny
tu_pose cpy #2
        bne tu_set
        lda player_x_hi
        cmp tuXhi
        bne tu_set
        lda tuTmp
        cmp #20
        bcs tu_set
        dey
tu_set  tya
        sta tuPose,x
        ; --- fire? ---
        dec tuTimer,x
        bne tu_next
        inc tuTimer,x
        lda aimBusy
        bne tu_next
        stx tuWho
        jsr eb_alloc
        bcs tu_back
        jsr tu_shoot
        bcs tu_back
        ldx tuWho
        ldy level
        lda lvTurret,y
        sta tuTimer,x
tu_back ldx tuWho
tu_next dex
        bmi tu_ret
        jmp tu_lp
tu_ret  rts

; tu_place: X = entry -> tuXlo/hi = sprite X of its left edge, Y = screen column.
tu_place  lda tuCol,x
        sec
        sbc trHd
        and #63
        tay
        asl
        asl
        sta tuXlo
        lda #0
        asl tuXlo
        rol
        sta tuXhi
        lda tuXlo
        clc
        adc trOfs
        sta tuXlo
        bcc tp_ret
        inc tuXhi
tp_ret  rts

; tu_shoot: bullet X leaves the barrel of turret tuWho. C set = player too close.
tu_shoot
        ldy #6
        jsr eb_spawn
        ldy tuWho
        lda tuPose,y
        tay
        lda tuXlo
        clc
        adc tuTipX,y
        sta vsXlo,x
        lda tuXhi
        adc tuTipXh,y
        sta vsXhi,x
        ldy tuWho
        lda tuSide,y
        beq ts2_c
        lda tuCol,y
        tay
        lda trBot,y
        sec
        sbc #15
        bne ts2_y
ts2_c   lda tuCol,y
        tay
        lda trTop,y
        sec
        sbc #7
ts2_y   sta vsY,x
        jsr aim_dist
        bcs ts2_no
        jsr aim_go
        clc
        rts
ts2_no  jsr ue_despawn
        sec
        rts

; tu_hit: from terr_hits: player shot X ended at ring entry Y, A = 1 at the
; ceiling, 2 at the floor. Is a turret there? Keeps X.
tu_hit  sta tuTmp
        lda trTur,y
        beq tu_miss
        clc
        adc #1
        lsr
        cmp tuTmp
        bne tu_miss
        lda trTur,y
        lsr
        tya
        bcs th2_l
        sbc #0
        and #63
th2_l   ldy #3
th2_lp  cmp tuCol,y
        bne th2_n
        pha
        lda tuOn,y
        cmp #1
        beq th2_hit
        pla
th2_n   dey
        bpl th2_lp
tu_miss rts
th2_hit pla
        pha
        sec
        sbc trHd
        and #63
        cmp #38
        bcc th2_ok
        pla
        rts
th2_ok  lda #2
        sta tuOn,y
        pla
        stx tuShot
        sty tuWho
        ; --- the rock is back to its own height ---
        tay
        jsr tu_level
        iny
        tya
        and #63
        tay
        jsr tu_level
        ; --- explosion, in an enemy slot if one is free ---
        ldx tuWho
        jsr tu_place
        ldy tuCol,x
        lda trTop,y
        sec
        sbc #2
        sta tuTmp
        lda tuSide,x
        beq th2_y
        lda trBot,y
        sec
        sbc #20
        sta tuTmp
th2_y   ldx #10
th2_f   lda vsActive,x
        beq th2_x
        dex
        cpx #6
        bcs th2_f
        bcc th2_pts
th2_x   lda tuXlo
        sec
        sbc #4
        sta vsXlo,x
        lda tuXhi
        sbc #0
        sta vsXhi,x
        lda tuTmp
        sta vsY,x
        lda #1
        sta vsState,x
        sta vsActive,x
        lda #EXPLODE_FRAMES
        sta vsExplodeTimer,x
        lda #EXPLODE_COLOR
        sta vsColor,x
        lda #SPR_EXP
        sta vsPtr,x
th2_pts jsr sfx_explosion
        jsr ck_count
        lda #TU_POINTS
        ldy #0
        jsr add_score
        ldx tuShot
        rts

; tu_level: take the turret out of ring entry Y.
tu_level
        lda trTur,y
        cmp #3
        lda #0
        sta trTur,y
        bcs tl_f
        lda trTop,y
        sec
        sbc #16
        sta trTop,y
        rts
tl_f    lda trBot,y
        clc
        adc #16
        sta trBot,y
        rts

; tu_tiles: copy the turret into free characters (at boot, from terr_tiles).
tu_tiles
        ldx #95
tt2_a   lda tu_glyphs,x
        sta CHARSET+TILE_TUR*8,x
        dex
        bpl tt2_a
        ldx #31
tt2_b   lda tu_glyphs+96,x
        sta CHARSET+TILE_TUR2*8,x
        dex
        bpl tt2_b
        rts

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
        dec bossLoad
        lda bossKind
        asl
        adc bossKind
        asl
        adc bossLoad
        tay
        lda bkArtLo,y
        sta bl_from+1
        lda bkArtHi,y
        sta bl_from+2
        ldy bossLoad
        lda bkBlkLo,y
        sta bl_to+1
        lda bkBlkHi,y
        sta bl_to+2
        ldx #63
bl_from lda bossArt,x
bl_to   sta spr_btop,x
        dex
        bpl bl_from
        rts

; boss_next: the boss is beaten, another one waits at the end of the next stage.
boss_next
        ldx bossKind
        inx
        cpx #3
        bcc bn_ok
        ldx #0
bn_ok   stx bossKind
        rts

; ---------------------------------------------------------------------
; vault: follows your height while shut, blinks, stops, opens, and fires as
; long as it is open. The core is behind the jaws: they stop your shots.
; ---------------------------------------------------------------------
vault   ldx bossMove
        beq va_shut
        dex
        beq va_tell
        dex
        beq va_open
        ; --- closing ---
        dec bossGap
        bne va_draw
        jsr sfx_shut
        lda #BM_HOVER
        sta bossMove
        lda #VAULT_SHUT
        sta bossMoveT
        ldy level
        lda lvBossRate,y
        sta bossFireTimer
va_draw jmp boss_place_pieces
va_shut jsr boss_bob
        jsr boss_attack
        dec bossMoveT
        bne va_draw
        inc bossMove
        lda #VAULT_TELL
        sta bossMoveT
        jsr sfx_clink
        jmp va_draw
va_tell dec bossMoveT
        bne va_draw
        inc bossMove
        lda #VAULT_OPEN
        sta bossMoveT
        jsr sfx_open
        lda #20
        sta bossFireTimer
        jmp va_draw
va_open lda bossGap
        cmp #VAULT_GAP
        bcs va_wide
        inc bossGap
va_wide dec bossMoveT
        bne va_fire
        inc bossMove
        bne va_draw
va_fire dec bossFireTimer
        bne va_draw
        lda #0
        sta baFrom
        jsr boss_raging
        lda #BA_AIMED
        bcc va_shot
        lda bossAtk
        lsr
        lda #BA_AIMED
        bcc va_shot
        lda #BA_FAN
va_shot jsr ba_fire
        ldy level
        lda lvBossRate,y
        lsr
        lsr
        lsr
        clc
        adc #12
        sta bossFireTimer
        jmp va_draw

; ---------------------------------------------------------------------
; carrier: sweeps up and down the whole screen and sends small ships.
; ---------------------------------------------------------------------
carrier lda bossPhase
        lsr
        bcs ca_bob
        lda bossYCenter
        clc
        adc crDir
        sta bossYCenter
        ldy #1
        cmp #112
        bcc ca_turn
        ldy #255
        cmp #192
        bcc ca_bob
ca_turn sty crDir
ca_bob  jsr bb_sine
        jsr boss_attack
        jsr minis
        jmp boss_place_pieces

; ba_launch: attack BA_LAUNCH: a small ship leaves the bow, or an aimed shot if
; enough of them are out.
ba_launch
        ldy #0
        ldx #14
bx_cnt  lda vsActive,x
        beq bx_nx
        lda vsPtr,x
        cmp #SPR_EBUL
        beq bx_nx
        iny
bx_nx   dex
        cpx #11
        bcs bx_cnt
        jsr boss_raging
        tya
        bcc bx_max
        sbc #1
        bcc bx_go
bx_max  cmp #MINI_MAX
        bcc bx_go
        lda #BA_AIMED
        jmp ba_fire
bx_go   jsr eb_alloc
        bcs bx_wait
        ldy #6
        jsr eb_spawn
        lda #SPR_MINI
        sta vsPtr,x
        lda #MINI_COLOR
        sta vsColor,x
        lda #0
        sta vsVY,x
        sta vsVYf,x
        sta vsVXf,x
        lda #256-MINI_SPD
        sta vsVX,x
        lda #MINI_AIM
        sta vsExplodeTimer,x
        jsr sfx_launch
        jsr ba_done
        lsr bossFireTimer
        rts
bx_wait lda #2
        sta bossFireTimer
        rts

; minis: small ships in slots 11..14, after boss_attack. update_enemy_bullets
; moves them and check_player_hit lets them hit you, like bullets. Here they
; turn toward you, shoot, get shot, and burn out.
minis   ldx #14
mi_lp   lda vsActive,x
        beq mi_skip
        lda vsPtr,x
        cmp #SPR_EBUL
        beq mi_skip
        lda vsState,x
        beq mi_live
        dec vsExplodeTimer,x
        bne mi_burn
        jsr ue_despawn
mi_skip jmp mi_next
mi_burn lda vsExplodeTimer,x
        jsr blast_shape
        sta vsPtr,x
        jmp mi_next
mi_live jsr mini_shot
        bcs mi_next
        lda vsExplodeTimer,x
        beq mi_ready
        dec vsExplodeTimer,x
mi_ready
        lda baFrom
        bne mi_next
        txa
        asl
        adc bossPhase
        and #7
        bne mi_fire
        jsr aim_dist
        lda aRight
        bne mi_next
        lda #MINI_SPD
        sta aimSpd
        jsr aim_go
        lda #0
        sta aimSpd
        stx baFrom
        jmp mi_next
mi_fire lda vsExplodeTimer,x
        bne mi_next
        jsr aim_dist
        bcs mi_next
        lda aRight
        bne mi_next
        stx msKeep
        jsr eb_alloc
        bcs mi_back
        ldy msKeep
        jsr eb_spawn
        jsr aim_shot
        stx baFrom
        ldx msKeep
        lda #MINI_FIRE
        sta vsExplodeTimer,x
mi_back ldx msKeep
mi_next dex
        cpx #11
        bcc mi_ret
        jmp mi_lp
mi_ret  rts

; mini_shot: is small ship X hit by a player shot? C set = yes. Keeps X.
mini_shot
        ldy #5
ms_lp   lda vsActive,y
        beq ms_next
        lda vsY,y
        sec
        sbc vsY,x
        bcs ms_dy
        eor #$ff
        adc #1
ms_dy   cmp #HITH
        bcs ms_next
        lda vsXlo,y
        sec
        sbc vsXlo,x
        sta aTmp
        lda vsXhi,y
        sbc vsXhi,x
        beq ms_pos
        cmp #$ff
        bne ms_next
        lda #0
        sec
        sbc aTmp
        beq ms_next
        bne ms_dx
ms_pos  lda aTmp
ms_dx   cmp #HITW
        bcs ms_next
        lda vsExpand,y
        bne ms_hit
        sta vsActive,y
        lda #255
        sta vsY,y
ms_hit  lda #1
        sta vsState,x
        sta vsColor,x
        lda #EXPLODE_FRAMES
        sta vsExplodeTimer,x
        lda #SPR_EXP
        sta vsPtr,x
        lda #0
        sta vsVX,x
        sta vsVXf,x
        sta vsVY,x
        sta vsVYf,x
        stx msKeep
        jsr ck_count
        lda #SCORE_PER_KILL
        ldy #0
        jsr add_score
        jsr sfx_explosion
        ldx msKeep
        sec
        rts
ms_next dey
        bmi ms_none
        jmp ms_lp
ms_none
        clc
        rts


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
        lda #1
        sta neWait
        lda level
        sec
        sbc #NE_LEVEL
        bcc ns_ret
        cmp #3
        bcs ns_ret
        sta neKind
ns_ret  rts

; ne_pick: is the next formation one of the new kinds? C set = yes, A = formation.
ne_pick lda level
        cmp #NE_LEVEL
        bcc np_no
        dec neWait
        bne np_no
        lda #NE_EVERY
        sta neWait
        lda level
        sec
        sbc #NE_LEVEL-1
        cmp #3
        bcc np_max
        lda #3
np_max  sta neTmp
        ldx neKind
        inx
        cpx neTmp
        bcc np_kind
        ldx #0
np_kind lda neKind
        stx neKind
        cmp #2
        bne np_yes
        ldx level
        cpx #6
        bcc np_yes
        lda #3
np_yes  clc
        adc #NE_WAVE
        sec
        rts
np_no   clc
        rts

; ne_room: Y = free slots. C set = enough for formation waveId.
ne_room lda waveId
        cmp #NE_WAVE
        bcs nr_new
        cpy waveCount
        rts
nr_new  tax
        tya
        cmp neRoom-NE_WAVE,x
        rts

; ne_spawn: a member has appeared in slot X. Sets its timer; a minelayer gets
; its height and its front half. Keeps X.
ne_spawn
        lda #0
        sta vsExplodeTimer,x
        lda vsPattern,x
        cmp #PAT_BARGE
        bne nw_ret
        lda #MINE_FIRST
        sta vsExplodeTimer,x
        lda rngSeed
        and #63
        clc
        adc #100
        sta vsY,x
        sta vsBaseY,x
        jsr ne_slot
        bcs nw_ret
        sty bgNose
        lda #BARGE_HITS
        sta bgHits
        lda #0
        sta bgFlash
        jsr ne_copy
        lda #PAT_NOSE
        sta vsPattern,y
        lda #SPR_NOSE
        sta vsPtr,y
        lda vsXlo,x
        clc
        adc #24
        sta vsXlo,x
nw_ret  rts

; ne_slot: Y = free enemy slot, C set = none. Keeps X.
ne_slot ldy #10
nl_lp   lda vsActive,y
        beq nl_ok
        dey
        cpy #6
        bcs nl_lp
        sec
        rts
nl_ok   clc
        rts

; ne_copy: start sprite Y at the place of X, same color and formation.
ne_copy lda vsXlo,x
        sta vsXlo,y
        lda vsXhi,x
        sta vsXhi,y
        lda vsY,x
        sta vsY,y
        sta vsBaseY,y
        lda vsColor,x
        sta vsColor,y
        lda vsWave-6,x
        sta vsWave-6,y
        lda #0
        sta vsState,y
        sta vsPhase,y
        sta vsVY,y
        sta vsExplodeTimer,y
        lda #1
        sta vsActive,y
        rts

; new_enemy: movement, from update_enemies. X = slot, Y = its pattern.
new_enemy
        lda vsExplodeTimer,x
        beq ne_time
        dec vsExplodeTimer,x
ne_time cpy #PAT_NOSE
        bne ne_draw
        jmp ue_skip
ne_draw lda patShape,y
        cpy #PAT_HALF
        beq ne_var
        lda frameCnt
        lsr
        lsr
        lsr
        and #1
        clc
        adc patShape,y
ne_var  clc
        cpy #PAT_BARGE
        beq ne_ptr
        clc
        adc vsPhase,x
ne_ptr  sta vsPtr,x
        cpy #PAT_MINE
        beq ne_mine
        cpy #PAT_BARGE
        beq ne_barge
        cpy #PAT_SPLIT
        beq ne_split
        lda enemyStep
        jsr ue_left
        bcs ne_out
        lda vsPattern,x
        cmp #PAT_HALF
        bne ne_out
        lda vsY,x
        clc
        adc vsVY,x
        sta vsY,x
        cmp #62
        bcc ne_off
        cmp #216
        bcc ne_out
ne_off  jsr ue_despawn
        jmp ue_next
ne_split
        lda enemyStep
        sec
        sbc #1
        jsr ue_left
        bcs ne_out
        lda frameCnt
        and #1
        beq ne_out
        jsr ue_seek
ne_out  jmp ue_next
ne_mine lda #1
        jsr ue_left
        bcs ne_out
        lda frameCnt
        and #MINE_SEEK
        bne ne_out
        jsr ue_seek
        jmp ue_next

; --- minelayer: the rear flies, the front is put 24 pixels ahead of it ---
ne_barge
        lda frameCnt
        and #1
        clc
        adc #1
        jsr ue_left
        bcs ne_out
        lda vsPhase,x
        clc
        adc #1
        and #63
        sta vsPhase,x
        tay
        lda sineTable,y
        clc
        adc vsBaseY,x
        sta vsY,x
        jsr terr_steer
        ldy #15
        lda bgFlash
        beq bg_col
        dec bgFlash
        ldy #1
bg_col  tya
        sta vsColor,x
        ldy bgNose
        bmi ne_drop
        lda vsXlo,x
        sec
        sbc #24
        sta vsXlo,y
        lda vsXhi,x
        sbc #0
        sta vsXhi,y
        bmi bg_gone
        bne bg_on
        lda vsXlo,y
        cmp #8
        bcs bg_on
bg_gone lda #0
        sta vsActive,y
        lda #255
        sta vsY,y
        sta bgNose
        bne ne_drop
bg_on   lda vsY,x
        sta vsY,y
        sta bgY
        lda vsColor,x
        sta vsColor,y
        stx bgRear
        tya
        tax
        jsr terr_steer
        lda vsY,x
        sec
        sbc bgY
        sta bgY
        ldx bgRear
        clc
        adc vsY,x
        sta vsY,x
        lda bgY
        clc
        adc vsBaseY,x
        sta vsBaseY,x
ne_drop lda vsExplodeTimer,x
        bne bg_out
        lda vsXhi,x
        bne bg_far
        lda vsXlo,x
        cmp #130
        bcc bg_out
        bcs bg_mine
bg_far  lda vsXlo,x
        cmp #$50
        bcs bg_out
bg_mine jsr ne_slot
        bcs bg_out
        lda #MINE_EVERY
        sta vsExplodeTimer,x
        jsr ne_copy
        lda #PAT_MINE
        sta vsPattern,y
        lda #SPR_MINE
        sta vsPtr,y
        lda patColor+PAT_MINE
        sta vsColor,y
        lda #MINE_TAG
        sta vsWave-6,y
        lda #100
        sta waveAlive+MINE_TAG
        lda vsXlo,x
        sec
        sbc #8
        sta vsXlo,y
        lda vsXhi,x
        sbc #0
        sta vsXhi,y
        lda vsY,x
        clc
        adc #10
        sta vsY,y
        stx bgRear
        tya
        tax
        jsr terr_fit
        ldx bgRear
        jsr sfx_mine
bg_out  jmp ue_skip

; new_hit: shot X hits enemy Y. C clear = it dies. C set = it doesn't, and
; A = 0: the shot flies on, else the shot is used up. Keeps X and Y.
new_hit lda vsPattern,y
        cmp #PAT_SPLIT
        bcc nh_kill
        cmp #PAT_MINE
        bcs nh_kill
        lda vsExpand,x
        bne nh_kill
        lda vsPattern,y
        cmp #PAT_BARGE
        bcs nh_barge
        lda vsExplodeTimer,y
        bne nh_pass
        lda vsPattern,y
        cmp #PAT_SPLIT
        beq nh_split
        cmp #PAT_GUARD
        bne nh_kill
        lda vsPhase,y
        bne nh_kill
        stx nhShot
        sty nhWho
        lda #2
        sta vsPhase,y
        lda #GRACE
        sta vsExplodeTimer,y
        jsr sfx_clang
        jmp nh_used
nh_barge
        dec bgHits
        beq nh_kill
        stx nhShot
        sty nhWho
        lda #4
        sta bgFlash
        jsr sfx_clunk
        jmp nh_used
nh_pass lda #0
        sec
        rts
nh_kill clc
        rts
nh_split
        stx nhShot
        sty nhWho
        lda #PAT_HALF
        sta vsPattern,y
        lda vsY,y
        sec
        sbc #6
        sta vsY,y
        tya
        tax
        lda #0
        sta vsPhase,x
        jsr ne_slot
        bcs nh_one
        jsr ne_copy
        lda #PAT_HALF
        sta vsPattern,y
        lda #1
        sta vsPhase,y
        lda #SPR_HALF+1
        sta vsPtr,y
        lda vsY,x
        clc
        adc #12
        sta vsY,y
        lda #HALF_SPD
        sta vsVY,y
        lda #GRACE
        sta vsExplodeTimer,y
        ldy vsWave-6,x
        lda waveAlive,y
        clc
        adc #1
        sta waveAlive,y
nh_one  lda #SPR_HALF
        sta vsPtr,x
        lda #256-HALF_SPD
        sta vsVY,x
        lda #GRACE
        sta vsExplodeTimer,x
        jsr ck_count
        lda #SCORE_PER_KILL
        ldy #0
        jsr add_score
        jsr sfx_crack
nh_used ldx nhShot
        ldy nhWho
        lda #1
        sec
        rts

; ne_burn: enemy Y explodes. The other half of a minelayer goes with it. Keeps X, Y.
ne_burn lda vsPattern,y
        cmp #PAT_BARGE
        bcc nb_ret
        cmp #PAT_MINE
        bcs nb_ret
        stx nhShot
        ldx #10
nb_lp   lda vsActive,x
        beq nb_next
        lda vsState,x
        bne nb_next
        lda vsPattern,x
        cmp #PAT_BARGE
        bcc nb_next
        cmp #PAT_MINE
        bcs nb_next
        lda #1
        sta vsState,x
        sta vsColor,x
        lda #EXPLODE_FRAMES
        sta vsExplodeTimer,x
nb_next dex
        cpx #6
        bcs nb_lp
        ldx nhShot
nb_ret  rts


; ne_bang: explosion of an enemy with pattern A. Keeps X, Y.
ne_bang cmp #PAT_BARGE
        bcc nb_norm
        cmp #PAT_MINE
        beq nb_mine
        jmp sfx_wreck
nb_mine jmp sfx_pop
nb_norm jmp sfx_explosion

; boss_alarm: the boss of this stage is coming.
boss_alarm
        lda bossKind
        beq bl_claw
        cmp #1
        beq bl_vlt
        jmp sfx_siren
bl_vlt  jmp sfx_klaxon
bl_claw jmp sfx_boss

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
FX_BANG     = 6
FX_BIG      = 24
CL_HOLD     = 110
CL_FAR      = 208
CL_CHARS    = 15
CL_SAVE     = $c000
CL_L        = 254
CL_PLUS     = 255
CL_WORD3    = glyph_A
!if BOSS_BONUS != $10 { !error "the STAGE CLEAR text shows a bonus of 1000 x multiplier" }

; fx_irq: from scroll_irq, below the picture, in every game state.
fx_irq  ldx fxTimer
        beq fx_ret
        dex
        stx fxTimer
        lda fxShake,x
        sta SCROLY
        lda fxFlash,x
        sta BGCOL0
        sta BORDER
fx_ret  rts
fxShake     !byte $1b,$1a,$1b,$1a,$1b,$1a,$1b,$1b,$1a,$1a,$1b,$1b
            !byte $1a,$1a,$18,$18,$1b,$1b,$18,$18,$1b,$1b,$18,$18
fxFlash     !byte 0,0,0,0,0,0,0,0,0,0,0,0,0,9,9,8,8,8,10,7,7,1,1,1

; clear_start: the boss is gone and the bonus is in the score.
clear_start
        lda #BS_CLEAR
        sta bossState
        lda #FX_BIG
        sta fxTimer
        lda #CL_HOLD
        sta clHold
        lda #CL_FAR
        sta clDist
        lda comboMult
        ora #DIGIT_BASE
        sta clText+11
        sta clHud+6
        ldx #6
cs_hud  lda clHud,x
        sta BUF_A+65,x
        sta BUF_B+65,x
        lda #7
        sta COLORRAM+65,x
        lda clRowT,x
        sta clRow,x
        dex
        bpl cs_hud
        lda #0
        sta clStep
        rts

; stage_clear: one frame of it (from boss_update).
stage_clear
        ldx clStep
        cpx #CL_CHARS+1
        bcs cl_fly
        inc clStep
        txa
        beq cl_wipe
        jmp cl_char
cl_wipe tax
cw_lp   sta spr_btop,x
        sta spr_btop+128,x
        sta CL_WORD3,x
        inx
        bne cw_lp
        ldx #15
cw_ch   lda clGlyphs,x
        sta CHARSET+CL_L*8,x
        dex
        bpl cw_ch
        ldx #8
cw_sl   lda clPtr,x
        sta vsPtr+6,x
        lda #8
        sta vsColor+6,x
        lda #1
        sta vsState+6,x
        lda #0
        sta vsVX+6,x
        sta vsVXf+6,x
        sta vsVY+6,x
        sta vsVYf+6,x
        dex
        bpl cw_sl
        rts

        ; --- the words ---
cl_fly  jsr cl_move
        bcs cl_end
cl_put  ldx #8
cp_lp   lda clY,x
        sta vsY+6,x
        ldy #1
        cpx #6
        bcs cp_num
        cpx #3
        bcs cp_right
        lda clX,x
        sec
        sbc clDist
        bcs cp_l
        lda #0
cp_l    sta vsXlo+6,x
        lda #0
        beq cp_hi
cp_right
        lda clX,x
        clc
        adc clDist
        sta vsXlo+6,x
        lda #0
        rol
        bpl cp_hi
cp_num  lda clDist
        beq cp_n
        dey
cp_n    lda clHold
        and #8
        beq cp_c
        lda #9
cp_c    eor #8
        sta vsColor+6,x
        lda clX,x
        sta vsXlo+6,x
        lda #0
cp_hi   sta vsXhi+6,x
        tya
        sta vsActive+6,x
        dex
        bpl cp_lp
        rts
cl_end  ldx #14
ce_lp   jsr ue_despawn
        dex
        cpx #6
        bcs ce_lp
        ldx #11
        lda #0
ce_txt  sta BUF_A+60,x
        sta BUF_B+60,x
        dex
        bpl ce_txt
        sta bossState
        jmp stage_next

; cl_move: let clDist go to 0, wait clHold frames, let it grow again.
; C set = gone. Also for the boss warning.
cl_move lda clDist
        lsr
        lsr
        lsr
        ldy clHold
        beq cl_out
        ldy clDist
        bne cl_in
        dec clHold
        clc
        rts
cl_in   eor #$ff
        clc
        adc clDist
        sta clDist
        clc
        rts
cl_out  sec
        adc clDist
        sta clDist
        cmp #CL_FAR
        rts

; cl_char: paint character X-1. A pixel of the 8x8 character becomes two pixels
; wide and three lines high; characters are 7 pixels apart, so five of them
; fit into three sprites. Yellow at the top, then the sprite's color, then red.
cl_char dex
        lda clDstLo,x
        sta zp_dst
        lda clDstHi,x
        sta zp_dst+1
        lda clMask,x
        sta clPair
        lda #0
        sta cc_rd+2
        lda clText,x
        asl
        rol cc_rd+2
        asl
        rol cc_rd+2
        asl
        rol cc_rd+2
        sta cc_rd+1
        lda cc_rd+2
        adc #>CHARSET
        sta cc_rd+2
        lda #$40
        sta clBit
cc_col  ldx #0
        ldy #0
cc_rd   lda CHARSET,x
        and clBit
        beq cc_pix
        lda clRow,x
        and clPair
cc_pix  sta clPix
        lda #3
        sta clLines
cc_ln   lda (zp_dst),y
        ora clPix
        sta (zp_dst),y
        iny
        iny
        iny
        dec clLines
        bne cc_ln
        inx
        cpx #7
        bcc cc_rd
        lsr clPair
        lsr clPair
        bne cc_next
        lda #$c0
        sta clPair
        inc zp_dst
        lda zp_dst
        and #63
        cmp #3
        bcc cc_next
        lda zp_dst
        adc #60
        sta zp_dst
        bcc cc_next
        inc zp_dst+1
cc_next lsr clBit
        bne cc_col
        rts

; cl_save: keep the title letters (at boot). cl_letters: put them back.
cl_save ldx #0
ck_lp   lda CL_WORD3,x
        sta CL_SAVE,x
        lda CL_WORD3+64,x
        sta CL_SAVE+64,x
        inx
        bne ck_lp
        rts
cl_letters
        ldx #0
cr_lp   lda CL_SAVE,x
        sta CL_WORD3,x
        lda CL_SAVE+64,x
        sta CL_WORD3+64,x
        inx
        bne cr_lp
        rts

clText      !byte 26,48,39,42,40, 50,CL_L,40,39,47, CL_PLUS,16,16,16,16
            !byte CL_L,39,47,CL_PLUS,43,CL_PLUS,42
clHud       !byte 17,16,16,16,0,53,16
clRowT      !byte $55,$55,$aa,$aa,$aa,$ff,$ff
clRow       !fill 7,0
waX         !byte 135,159,183,207,231
waColor     !byte 4,8,3,1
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
clGlyphs    !byte %01100000,%01100000,%01100000,%01100000,%01100000,%01100000,%01111110,0
            !byte 0,%00011000,%00011000,%01111110,%00011000,%00011000,0,0
waGlyphs    !byte %01100011,%01100011,%01100011,%01101011,%01111111,%01110111,%01100011,0
            !byte %01100110,%01110110,%01111110,%01111110,%01101110,%01100110,%01100110,0
fxTimer     !byte 0
clStep      !byte 0
clHold      !byte 0
clDist      !byte 0
clPair      !byte 0
clBit       !byte 0
clPix       !byte 0
clLines     !byte 0
!if * > $a000 { !error "terrain, boss and enemy code too long" }
