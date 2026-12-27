; Nuclear Land - locations: loading one from disk and setting the squad down in it (format: locfmt.inc)

; place_load: load place A ("PLACE <n>") to LOC_BASE. Returns only when it is there: without its location
; the game can't go on, so if the disk can't be read it says so, waits for a key and tries again.
; Called with the display off and IRQs disabled; leaves them so.
!zone place_load
place_load
        sta pl_place
.try    lda #>TALK_TEXT
        jsr clear_screen
        lda #<(TALK_TEXT + ROW_LOADING*40 + 15)
        ldx #>(TALK_TEXT + ROW_LOADING*40 + 15)
        jsr text_at
        lda #<txt_loading
        ldx #>txt_loading
        jsr text_put
        jsr loading_on
        ldx #PLACE_FILE_LEN-1
-       lda place_file,x
        sta disk_name,x
        dex
        bpl -
        lda pl_place
        ora #'0'
        sta disk_name + PLACE_FILE_LEN - 1
        lda #PLACE_FILE_LEN
        sta disk_name_len
        lda #0                  ; so that an old location can't pass for the new one
        sta loc_magic
        ldx #<LOC_BASE
        ldy #>LOC_BASE
        jsr disk_load
        inc place_loads
!ifdef LOADFAIL {               ; tests/test_place_load.py: the first LOADFAIL loads fail
        lda place_loads
        cmp #LOADFAIL + 1
        bcs +
        sec
        bcs .fail
+       clc
}
        bcs .fail
        lda loc_magic
        cmp #'N'
        bne .fail
        lda loc_magic+1
        cmp #'L'
        bne .fail
        lda loc_version
        cmp #LOC_VERSION
        bne .fail
        lda loc_place
        cmp pl_place
        bne .fail
        rts
.fail   lda #>TALK_TEXT
        jsr clear_screen
        lda #<(TALK_TEXT + ROW_LOADING*40 + 8)
        ldx #>(TALK_TEXT + ROW_LOADING*40 + 8)
        jsr text_at
        lda #<txt_unread
        ldx #>txt_unread
        jsr text_put
        lda #<(TALK_TEXT + (ROW_LOADING+2)*40 + 7)
        ldx #>(TALK_TEXT + (ROW_LOADING+2)*40 + 7)
        jsr text_at
        lda #<txt_retry
        ldx #>txt_retry
        jsr text_put
        lda #0                  ; (GETIN enables interrupts)
        sta VIC_IRQEN
        jsr loading_on
        jsr SCNKEY              ; a key that is still down doesn't count
        lda #0
        sta KEYBUF_N
.key
!ifdef LOADFAIL {               ; tests/test_place_load.py: a key is pressed
        lda #' '
        sta KEYBUF
        lda #1
        sta KEYBUF_N
}
        jsr SCNKEY
        jsr GETIN
        sei
        cmp #0
        beq .key
        jmp .try

; place_enter: load place A and put the squad on its cell (X, Y), or on its start cell if X = $ff: the
; townspeople, the camera, both screens and the message. Leaves the display off and IRQs disabled:
; hud_draw and a raster chain come next (start does it, and town_on).
!zone place_enter
place_enter
        stx pe_x
        sty pe_y
        pha
        sei
        lda #0
        sta VIC_SPREN
        lda #D011_OFF
        sta VIC_CTRL1
        pla
        jsr place_load
        ldx pe_x
        ldy pe_y
        cpx #$ff
        bne +
        ldx map_start_x
        ldy map_start_y
+       stx leader_x
        sty leader_y
        ldy #0                  ; what the squad has heard about this place
-       cpy loc_known_n
        beq +
        lda loc_known,y
        jsr known_add           ; (keeps Y)
        iny
        bne -
+       lda #0
        sta underground
        jsr level_camera
        jsr people_init
        jsr town_back
        lda loc_arrive
        ldx loc_arrive+1
        jmp msg_set

txt_loading !scr "loading...", 0
txt_unread  !scr "the disk can't be read.", 0
txt_retry   !scr "press a key to try again.", 0
place_file  !text "PLACE 0"     ; ... and the place number
PLACE_FILE_LEN = 7
pl_place    !byte 0
pe_x        !byte 0
pe_y        !byte 0
place_loads !byte 0             ; loads tried (tests)
