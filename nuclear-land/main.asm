; Nuclear Land - C64 prototype (walking engine)
; Build: python3 tools/build_game.py   (the program, its data and the game disk)

!cpu 6502
!source "hw.inc"
!source "gen/tiles.inc"
!source "locfmt.inc"
!ifndef HURT {
HURT = 0
}
!ifndef START_PLACE {
START_PLACE = 0                 ; places/list.txt (tests start in places of their own)
}
!ifdef AUTOWALK {
!source "gen/cinderhill_ids.inc"        ; names for the test hooks below
}

* = $0801
        !word basic_end, 10
        !byte $9e
        !text "2061"
        !byte 0
basic_end
        !word 0

* = $080d
start
        sei
        lda #$36                ; BASIC ROM out (RAM up to $BFFF), KERNAL+I/O in
        sta $01
        lda #COL_BORDER
        sta VIC_BORDER
        lda #COL_BLACK
        sta VIC_BG0
        lda CIA2_PRA            ; VIC bank 3 (bits 0-1 = %00)
        and #%11111100
        sta CIA2_PRA
        lda #D018_A
        sta VIC_MEM
        lda #%00011011          ; DEN, RSEL, YSCROLL 3
        sta VIC_CTRL1
        lda #%00001000          ; CSEL (40 cols), XSCROLL 0
        sta VIC_CTRL2
        jsr charset_init
        jsr font_init
        lda #>SCREEN_A
        jsr clear_screen
        lda #>SCREEN_B
        jsr clear_screen
        jsr clear_colram
        jsr reu_detect          ; disk.asm: an REU caches talk files
        jsr game_reset          ; squad.asm: a new game (the first, or after the ending)
        jsr sprite_init
        lda #FINE_REST_X
        sta fine_x
        lda #FINE_REST_Y
        sta fine_y
        lda #0
        sta vis_buf
        sta frame_ready
        sta frame_count
        sta frame_count+1
        lda #MODE_WALK
        sta game_mode
        jsr walk_init
        jsr squad_init
!if HURT = 1 {                  ; tests/test_travel.py: 20, 21, 22 and 23 health
        ldx #3
-       txa
        clc
        adc #20
        sta squad_hp,x
        dex
        bpl -
}
!if HURT = 3 {                  ; tests/test_asides.py: Maren is sick
        lda #0
        sta squad_hp+2
}
!if HURT = 4 {                  ; tests/test_confront.py: Vesna is sick
        lda #0
        sta squad_hp
}
!if HURT = 2 {                  ; tests/test_examine.py: 4 each, so one treatment isn't enough
        lda #4
        ldx #3
-       sta squad_hp,x
        dex
        bpl -
}
        jsr save_offer          ; save.asm: go on with the game saved on this disk?
        bcc +
        jsr save_resume
        jmp start_on
+       lda #START_PLACE
        ldx #$ff                ; on its start cell
        jsr place_enter         ; place.asm: loads it
!ifdef START_ROOM {             ; tests: straight to this room and cell (0: the town)
        lda #START_ROOM
        jsr room_enter
        lda #START_X
        sta leader_x
        lda #START_Y + (START_ROOM != 0) * MAP_H
        sta leader_y
        jsr cam_set
        jsr town_back
}
!ifdef SET_FLAGS {              ; tests: these flags are set (a bit each, the location's first 16)
        lda #<SET_FLAGS
        sta loc_flags
        lda #>SET_FLAGS
        sta loc_flags+1
        jsr place_refresh       ; (a scene may be on)
        jsr town_back
}
!ifdef KNOW_ID {                ; tests: the squad knows this word
        lda #KNOW_ID
        jsr known_add
}
!ifdef KNOW_HATCH {             ; tests/test_skills.py: the squad already knows Pip's word
        lda #KW_HATCH
        jsr known_add
}
!ifdef KNOW_FINDS {             ; tests about something else: the squad has made every find here
        ldy #0
-       lda find_word,y
        jsr known_add           ; (keeps Y)
        iny
        cpy find_n
        bne -
}
!ifdef KNOW_TRACKS {            ; tests/test_talk_rules.py: Brandt held back on VOSS, then Rook found the tracks
        lda #KW_TRACKS
        jsr known_add
        lda #1 << (TOPIC_B_VOSS & 7)
        sta held + CAST_B*4 + (TOPIC_B_VOSS >> 3)
}
!ifdef KNOW_IDS {               ; tests: ... and these, three to a number (a byte each)
        lda #KNOW_IDS & 255
        jsr known_add
        lda #(KNOW_IDS >> 8) & 255
        jsr known_add
        lda #(KNOW_IDS >> 16) & 255
        jsr known_add
}
!ifdef KNOW_IDS2 {
        lda #KNOW_IDS2 & 255
        jsr known_add
        lda #(KNOW_IDS2 >> 8) & 255
        jsr known_add
        lda #(KNOW_IDS2 >> 16) & 255
        jsr known_add
}
start_on
        jsr hud_draw
!ifdef RADTEST {
        jsr radtest_run
}
!ifdef STRESS {                 ; test mode: 7 more sprites whose DMA covers lines 212-213
        ldx #1
-       lda #SPR_LEADER_PTR
        sta SCREEN_A + $3f8,x
        sta SCREEN_B + $3f8,x
        lda #COL_YELLOW
        sta VIC_SPR0COL,x
        txa
        asl
        tay
        lda stress_x,x
        sta VIC_SPR0X,y
        lda #193                ; active (DMA) on lines 193-213, pixels on 196-208
        sta VIC_SPR0Y,y
        inx
        cpx #8
        bne -
        lda #$ff
        sta VIC_SPREN
}
!ifdef KEYTEST {
        jsr keytest_run
        jsr acttest_run
}
!ifdef AUTOWALK {
        lda restarted           ; a new game after the ending carries on with the script
        bne +
        jsr script_init
+       jsr tod_start
}
boot_done                       ; (tests/test_restart.py breaks here: start-up is complete)
        jsr irq_init
main_loop
        lda frame_ready
        beq main_loop
        lda #0
        sta frame_ready
        lda game_mode
        beq +
        jsr talk_frame
        jmp main_loop
+
        jsr input_read
        jsr squad_act
        lda game_mode           ; T just opened the talking screen: no walking this frame
        beq +                   ; (a held direction key would start a step behind it)
        jmp main_loop
+       jsr walk_update
        jsr people_update
        jsr sprite_place
!ifndef STRESS {                ; (STRESS programs sprites 1-7 itself)
        jsr people_place
}
!ifdef TIMING {
        jsr timing_note
}
!ifdef TIMING {
        lda heavy_job
        sta timing_job
}
        jsr walk_heavy          ; long jobs after the sprites are placed
!ifdef TIMING {
        jsr timing_heavy
}
        jsr hud_update
!ifdef AUTOWALK {
        jsr tod_snapshot
}
!ifdef FIXED_FY {               ; test mode: pin the map band's vertical fine offset
        lda #FIXED_FY
        sta fine_y
}
!ifdef FORCE_FINE {             ; test mode: sweep the map band through every fine position
        lda frame_count
        and #7
        sta fine_x
        lda frame_count
        lsr
        lsr
        lsr
        and #7
        sta fine_y
}
        jmp main_loop

; clear_colram: colour RAM -> black
clear_colram
        ldx #0
        lda #COL_BLACK
-       sta COLRAM,x
        sta COLRAM+$100,x
        sta COLRAM+$200,x
        sta COLRAM+$2e8,x
        inx
        bne -
        rts

; sprite_init: leader figure in sprite 0 over band cell (LEADER_COL, LEADER_ROW)
LEADER_SX = 24 + LEADER_COL*8 + FINE_REST_X
LEADER_SY = 50 + (ROW_MAP + LEADER_ROW)*8 - 8 + FINE_REST_Y
sprite_init
        ldx #63
-       lda leader_shape,x
        sta SPRITES,x
        dex
        bpl -
        lda #SPR_LEADER_PTR
        sta SCREEN_A + $3f8
        sta SCREEN_B + $3f8
        lda #<LEADER_SX
        sta VIC_SPR0X
        lda #LEADER_SY
        sta VIC_SPR0Y
        lda #(>LEADER_SX) & 1
        sta VIC_SPRMSB
        lda #COL_WHITE
        sta VIC_SPR0COL
        lda #0
        sta VIC_SPRMC
        lda #1
        sta VIC_SPREN
        jmp hud_line_init       ; irq.asm

leader_shape                    ; 8px figure in the left column, rows 3-15
        !fill 3*3, 0
        !byte %00011000,0,0
        !byte %00111100,0,0
        !byte %00111100,0,0
        !byte %00011000,0,0
        !byte %01111110,0,0
        !byte %10111101,0,0
        !byte %10111101,0,0
        !byte %10111101,0,0
        !byte %00111100,0,0
        !byte %00100100,0,0
        !byte %00100100,0,0
        !byte %00100100,0,0
        !byte %01100110,0,0
        !fill 5*3, 0
        !byte 0

!ifdef STRESS {
stress_x !byte 0, 40, 70, 100, 130, 200, 230, 250      ; all inside the screen (X >= 24)
}
!source "irq.asm"
!source "input.asm"
!source "walk.asm"
!source "charset.asm"
!source "view.asm"
!source "hud.asm"
!source "status.asm"
!source "squad.asm"
!source "disk.asm"
!source "talk.asm"
!source "talktext.asm"
!source "talkrules.asm"
!source "confront.asm"
!source "gen/shared.inc"
!source "spots.asm"
!source "examine.asm"
!source "place.asm"
!source "room.asm"
!source "scene.asm"
!source "state.asm"
!source "save.asm"
!source "people.asm"
!zone timing
!ifdef TIMING {
; Test hook: the latest raster line (wrapped: lines before 219 belong to the next frame, +312) at
; which the main loop finished placing sprites (late_max) and finished a flip frame's colour copy
; (colour_max)
timing_note
        ldx #0
        beq timing_max
timing_heavy
        lda timing_job
        cmp #HEAVY_COLOURS
        bne +
        ldx #2
        bne timing_max
+       rts
; timing_max: timing_vars[x..x+1] = max(itself, wrapped raster line now)
timing_max
-       lda VIC_RASTER          ; read $D012/$D011 bit 7 as one 9-bit line: retry if $D012 moved
        ldy VIC_CTRL1           ; between (straddling 255->256 or 311->0 gave 511 / 367)
        cmp VIC_RASTER
        bne -
        cpy #$80
        bcc +                   ; line >= 256: same frame
        sta zp_tmp
        lda #1
        bne ++
+       cmp #219
        bcs +
        clc                     ; wrapped into the next frame: +312 = +$138
        adc #$38
        sta zp_tmp
        lda #1
        adc #0
        bne ++
+       sta zp_tmp
        lda #0
++      sta zp_row              ; zp_row:zp_tmp = wrapped line
        cmp timing_vars+1,x
        bcc +++
        bne +
        lda zp_tmp
        cmp timing_vars,x
        bcc +++
+       lda zp_row
        sta timing_vars+1,x
        lda zp_tmp
        sta timing_vars,x
+++     rts
timing_vars
late_max   !word 0
colour_max !word 0
timing_job !byte 0
}

PROG_END                        ; memory from here on isn't part of the file
state_cur   = (PROG_END + 255) & $ff00
sv_magic    = state_cur + STATE_SIZE    ; the save file (save.asm), up to SV_END: a header, the squad, and state_store
sv_version  = sv_magic + 2
sv_sum      = sv_version + 1            ; checksum of all that follows (2 bytes)
sv_stamps   = sv_sum + 2                ; a word per place
sv_place    = sv_stamps + 2*PLACES_MAX
sv_room     = sv_place + 1
sv_x        = sv_room + 1
sv_y        = sv_x + 1
sv_leader   = sv_y + 1
sv_hp       = sv_leader + 1
sv_cool     = sv_hp + 4
sv_rec      = sv_cool + 1
shared_known = sv_rec + 1               ; the shared words found so far (state.asm)
state_store = shared_known + SHARED_N
SV_END      = state_store + PLACES_MAX * STATE_SIZE
STATE_END   = (SV_END + 255) & $ff00
!if STATE_END > LOC_BASE {
        !error "the program and the locations' state overran the location (LOC_BASE)"
}
!if LOC_END > map_data or map_below != map_data + MAP_W * MAP_H or map_below + MAP_W * MAP_ROWS > TALK_BUF {
        !error "hw.inc: the parts of a location don't follow each other"
}
!if TALK_EYES != TALK_BUF + 2736 or DLG_BUF != TALK_EYES + 1 + 4 * 68 or DLG_BLOCK != DLG_BUF + 3 {
        !error "hw.inc: the parts of a talk file don't follow each other"
}
