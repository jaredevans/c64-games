; Nuclear Land - saving the game: S while walking writes the file SAVEGAME to the disk the game came from, and the
; start offers to go on from it
;
; The file is one block of memory, sv_magic to SV_END: a header, the squad (which place, room and cell, who leads,
; health), the shared words it knows and state_store with what was done in every place (state.asm). The place's
; file on the disk gives the rest. Words, flags, people and topics are kept by number, so a save only fits files
; that number them the same way: tools/build_game.py stamp() makes a number of that for each place, and the ones
; the squad has been to must agree.
;
; The new save is written as SAVE NEW. Only when the drive says that went well does it take the old one's
; place, and the start looks for both names. If SAVE NEW is the good one (the last save was cut short), it gets its
; name before the next save drops anything. So whatever goes wrong, one good save is left, short of a power cut
; in the 1/40 of a second in which a 1541 writes the directory sector itself. (Its addresses: main.asm.)

SAVE_VERSION = 1
SAVE         = $ffd8
OPEN         = $ffc0
CLOSE        = $ffc3
CHKIN        = $ffc6
CLRCHN       = $ffcc
CHRIN        = $ffcf
LISTEN       = $ffb1
SECOND       = $ff93
UNLSN        = $ffae

; act_save: the squad saves the game (S)
!zone act_save
act_save
        sei
        lda #0
        sta VIC_SPREN
        lda #D011_OFF
        sta VIC_CTRL1
        lda #>TALK_TEXT
        jsr clear_screen
        lda #<(TALK_TEXT + ROW_LOADING*40 + 15)
        ldx #>(TALK_TEXT + ROW_LOADING*40 + 15)
        jsr text_at
        lda #<txt_saving
        ldx #>txt_saving
        jsr text_put
        jsr loading_on
!ifdef NODRIVE {                ; tests/test_save.py: the drive has been switched off
        lda #9
        sta KDEVICE
}
        jsr state_save          ; the place the squad is in, too
        jsr save_fill
        jsr disk_quiet
        jsr save_settle
        bcs .keep
        ldx #cmd_drop_new - cmd_first   ; one that was left half written
        jsr disk_command
        jsr save_write
        bcs .fail
        ldx #cmd_drop_old - cmd_first
        jsr disk_command
        lda #1                  ; until it has its name SAVE NEW is the good one
        sta save_only_new
        ldx #cmd_rename - cmd_first
        jsr disk_command
        bcs .keep
        lda #0
        sta save_only_new
        lda #<msg_saved
        ldx #>msg_saved
        bne .back
.fail   jsr .why
        ldx #cmd_drop_new - cmd_first
        jsr disk_command
        jmp .say
.why    lda dk_code
        sta dk_why
        lda dk_code+1
        sta dk_why+1
        rts
.keep   jsr .why                ; SAVE NEW is the good one: it stays
.say    ldy dk_why+1
        lda dk_why
        cmp #'2'                ; 26: write protect on
        bne +
        cpy #'6'
        bne ++
        lda #<msg_protected
        ldx #>msg_protected
        bne .back
+       cmp #'7'                ; 72: disk full
        bne +
        cpy #'2'
        beq .full
+       cmp #'6'                ; 67, no such block: what VICE's own drive says then
        bne ++
        cpy #'7'
        bne ++
.full   lda #<msg_full
        ldx #>msg_full
        bne .back
++      lda #<msg_no_save
        ldx #>msg_no_save
.back   pha
        txa
        pha
        sei                     ; (the KERNAL's serial routines CLI)
        lda #1
        sta VIC_IRQ
        sta VIC_IRQEN
        jsr town_back
        lda spr_enable
        sta VIC_SPREN
        pla
        tax
        pla
        jsr msg_set
        jsr town_on
save_done                       ; (tests/test_save.py breaks here)
        rts

; save_settle (before a save): if SAVE NEW is the good save on the disk (save_only_new), give it its name. C=0: SAVE NEW isn't needed any
; more, C=1: it still is, and dk_code is the drive's reason.
!zone save_settle
save_settle
        lda save_only_new
        beq .ok
        cmp #2                  ; there is a SAVEGAME, a bad one
        bne +
        lda #<name_new          ; (not if this is another disk by now)
        ldx #>name_new
        jsr save_name
        jsr disk_there
        bcs .no
        ldx #cmd_drop_old - cmd_first
        jsr disk_command
        dec save_only_new
+       ldx #cmd_rename - cmd_first
        jsr disk_command
        bcc .done
.no     lda dk_code             ; 62: there is no SAVE NEW, 63: there is a SAVEGAME: another disk
        cmp #'6'
        bne .bad
        lda dk_code+1
        cmp #'2'
        beq .done
        cmp #'3'
        beq .done
.bad    sec
        rts
.done   lda #0
        sta save_only_new
.ok     clc
        rts

; save_name: the file name A/X (lo/hi) for disk_there and disk_load
!zone save_name
save_name
        sta zp_src
        stx zp_src+1
        ldy #SAVE_NAME_LEN-1
        sty disk_name_len
-       lda (zp_src),y
        sta disk_name,y
        dey
        bpl -
        inc disk_name_len
        rts

; save_fill: the header and the squad into the block
!zone save_fill
save_fill
        lda #'S'
        sta sv_magic
        lda #'V'
        sta sv_magic+1
        lda #SAVE_VERSION
        sta sv_version
        ldx #2*PLACES_MAX-1
-       lda save_stamps,x
        sta sv_stamps,x
        dex
        bpl -
        lda state_place
        sta sv_place
        lda cur_room
        sta sv_room
        lda leader_x
        sta sv_x
        lda leader_y
        sta sv_y
        lda leader
        sta sv_leader
        lda heal_cool
        sta sv_cool
        lda maren_rec
        sta sv_rec
        ldx #3
-       lda squad_hp,x
        sta sv_hp,x
        dex
        bpl -
        jsr save_sum
        lda zp_tmp
        sta sv_sum
        lda zp_row
        sta sv_sum+1
        rts

; save_sum: zp_tmp, zp_row = the checksum of the block. Clobbers A, Y, zp_src.
!zone save_sum
save_sum
        lda #<sv_stamps
        sta zp_src
        lda #>sv_stamps
        sta zp_src+1
        ldy #0
        sty zp_tmp
        sty zp_row
.byte   lda (zp_src),y
        clc
        adc zp_tmp
        sta zp_tmp
        clc
        adc zp_row
        sta zp_row
        inc zp_src
        bne +
        inc zp_src+1
+       lda zp_src
        cmp #<SV_END
        bne .byte
        lda zp_src+1
        cmp #>SV_END
        bne .byte
        rts

; save_write: the block to the disk as SAVE NEW. C=0 if it is there; else dk_code is the drive's reason.
!zone save_write
save_write
        jsr disk_device
        lda #1
        ldy #0
        jsr SETLFS
        lda #SAVE_NAME_LEN
        ldx #<name_new
        ldy #>name_new
        jsr SETNAM
        lda #<sv_magic
        sta zp_src
        lda #>sv_magic
        sta zp_src+1
        lda #zp_src
        ldx #<SV_END
        ldy #>SV_END
        jsr SAVE
        lda #0
        rol                     ; the KERNAL's error flag
        sta dk_fail
        lda KSTATUS
        and #%10000011          ; device not present, timeouts
        ora dk_fail
        sta dk_fail
        ldx #cmd_none - cmd_first
        jsr disk_command        ; what the drive says about it (KERNAL SAVE doesn't notice a full disk)
        bcs +
        lda #0
        cmp dk_fail             ; C=1 only if there was no error...
        lda #0
        rol
        eor #1                  ; ...and the caller wants it the other way round
        lsr
+       rts

; disk_command: send the command at cmd_first + X (its length, then its text) and read the drive's answer into dk_code (two
; digits). C=0 if it is 00 to 19: no error. For a steady text screen, as disk_load.
!zone disk_command
disk_command
        stx dk_cmd
        lda #0
        sta dk_code
        sta dk_code+1
        sta KSTATUS
        jsr disk_device         ; is there a drive at all? (The KERNAL waits forever for one that isn't to talk.)
        txa
        jsr LISTEN
        lda #$6f
        jsr SECOND
        jsr UNLSN
        lda KSTATUS
        bmi .bad
        jsr disk_device
        lda #15
        ldy #15
        jsr SETLFS
        ldy dk_cmd
        lda cmd_first,y
        pha
        tya
        clc
        adc #<(cmd_first+1)
        tax
        lda #0
        adc #>(cmd_first+1)
        tay
        pla
        jsr SETNAM
        jsr OPEN
        bcs .out
        ldx #15
        jsr CHKIN
        bcs .out
        jsr CHRIN
        sta dk_code
        jsr CHRIN
        sta dk_code+1
-       lda KSTATUS             ; the rest of the line
        bne .out
        jsr CHRIN
        cmp #13
        bne -
.out    jsr CLRCHN
        lda #15
        jsr CLOSE
        lda dk_code
        cmp #'0'
        bcc .bad                ; no answer at all
        cmp #'2'
        rts
.bad    sec
        rts

; disk_there: C=0 if the file disk_name is on the disk; else dk_code is the drive's reason (62: it isn't). KERNAL LOAD
; can't be used to find out: a 1541 without the file only pulls the clock line for a moment when it is told to talk. If
; the VIC has the bus just then, the KERNAL misses it and waits forever. The command channel always has an answer.
!zone disk_there
disk_there
        jsr disk_quiet
        jsr disk_device
        lda #2
        ldy #0                  ; as LOAD opens it
        jsr SETLFS
        lda disk_name_len
        ldx #<disk_name
        ldy #>disk_name
        jsr SETNAM
        jsr OPEN
        ldx #cmd_none - cmd_first
        jsr disk_command
        php
        lda #2
        jsr CLOSE
        plp
        rts

; save_offer (at start): if there is a save on the disk, ask. C=1: go on (save_resume), C=0: a new game, with
; the state clear. After the ending's F1 nothing is asked.
!zone save_offer
save_offer
        lda restarted
        beq +
        clc
        rts
+       lda #0
        sta VIC_SPREN
        sta save_asked
        sta sv_why
!ifdef START_DELAY {            ; tests/test_save.py: the drive is asked a little later (about 22 cycles each)
        ldx #START_DELAY
-       ldy #3
--      dey
        bne --
        dex
        bne -
}
        jsr loading_text        ; place.asm
        lda #<name_save
        ldx #>name_save
        jsr .read
        beq .ask
        lda #<name_new          ; it may lack only its last step
        ldx #>name_new
        jsr .read
        bne +
        ldx sv_why              ; it is the good one: 1 if there is no SAVEGAME, 2 if there is a bad one
        beq ++
        ldx #1
++      inx
        stx save_only_new
        lda #0
        beq .ask
+       lda sv_why
        beq .new                ; there is none
.ask    sta sv_why              ; 0: one that fits
        inc save_asked
        asl
        tay
        lda ask_texts+1,y
        pha
        lda ask_texts,y
        pha
        lda #>TALK_TEXT
        jsr clear_screen
        lda #<(TALK_TEXT + ROW_LOADING*40)
        ldx #>(TALK_TEXT + ROW_LOADING*40)
        jsr text_at
        pla
        tay
        pla
        tax
        tya
        jsr text_put
        lda #<(TALK_TEXT + (ROW_LOADING+2)*40)
        ldx #>(TALK_TEXT + (ROW_LOADING+2)*40)
        jsr text_at
        lda #<ask_keys
        ldx #>ask_keys
        ldy sv_why
        beq +
        lda #<ask_key
        ldx #>ask_key
+       jsr text_put
        lda #0                  ; (GETIN enables interrupts)
        sta VIC_IRQEN
        jsr loading_on
save_key                        ; (tests/test_save.py breaks here)
.held   jsr .scan               ; the RETURN that started the game doesn't count
        lda SFDX
        cmp #64
        bne .held
        lda #0
        sta KEYBUF_N
.key    jsr .scan
        jsr GETIN
        cmp #KEY_F1
        beq .new
        cmp #13
        bne .key
        lda sv_why
        bne .key
        sei
        lda #D011_OFF
        sta VIC_CTRL1
        sec
        rts
.new    sei
        lda #D011_OFF
        sta VIC_CTRL1
        jsr state_clear_all     ; what has been read isn't this game's
        clc
        rts
.scan   jsr SCNKEY              ; (no interrupts: scan the keyboard here)
!ifdef START_KEY {              ; tests/test_save.py: this key is pressed
        lda #START_KEY
        sta KEYBUF
        lda #1
        sta KEYBUF_N
}
        rts
; the save file with the name X:A into the block. A=0 if it can be played, else sv_why says why not: 1 damaged, 2 it
; doesn't fit (0: there is no such file). Z as A.
.read   jsr save_name
        jsr disk_there          ; not LOAD for a file that may be missing: see there
        bcs .no
        ldx #<sv_magic
        ldy #>sv_magic
        jsr disk_load
        jsr loading_on
        lda dl_err
        beq .check
        jsr disk_quiet
        ldx #cmd_none - cmd_first       ; what does the drive say? (That also stops its light blinking.)
        jsr disk_command
.no     lda dk_code
        beq .none               ; there is no drive: place_load says so
        cmp #'6'                ; 62: file not found
        bne .bad
        lda dk_code+1
        cmp #'2'
        bne .bad
.none   lda #1
        rts
.check  jsr save_check
        beq +
.why    sta sv_why
+       rts
.bad    lda #1
        bne .why

; save_check: A = 0 if the block is a save for this game, 1: it is damaged, 2: it was made with places that number
; things in another way. Z as A.
!zone save_check
save_check
        lda sv_magic
        cmp #'S'
        bne .damaged
        lda sv_magic+1
        cmp #'V'
        bne .damaged
        lda sv_version
        cmp #SAVE_VERSION
        bne .other
        jsr save_sum
        lda zp_tmp
        cmp sv_sum
        bne .damaged
        lda zp_row
        cmp sv_sum+1
        bne .damaged
        ldx #PLACES_MAX-1
.place  jsr state_ptr
        ldy #0
        lda (zp_dst),y          ; (visited)
        beq .next
        txa
        asl
        tay
        lda sv_stamps,y
        cmp save_stamps,y
        bne .other
        lda sv_stamps+1,y
        cmp save_stamps+1,y
        bne .other
.next   dex
        bpl .place
        lda #0
        rts
.damaged
        lda #1
        rts
.other  lda #2
        rts

; save_resume: the game as it was saved, from the block: instead of place_enter with the start cell
!zone save_resume
save_resume
        ldx #3
-       lda sv_hp,x
        sta squad_hp,x
        dex
        bpl -
        lda sv_leader
        sta leader
        jsr leader_colour
        lda sv_cool
        sta heal_cool
        lda sv_rec
        sta maren_rec
        lda sv_place
        ldx #$ff
        jsr place_enter
        lda sv_room
        jsr room_enter
        lda sv_x
        sta zp_tmp
        lda sv_y
        sta zp_row
        jsr map_cell_ptr        ; the map may have changed since: nobody comes back inside a wall
        ldy #0
        lda (zp_src),y
        cmp #BLOCK_BASE
        bcs .start
        lda sv_x
        sta leader_x
        lda sv_y
        sta leader_y
        jmp .there
.start  lda #0                  ; place_enter's cell
        jsr room_enter
.there  jsr cam_set
        jsr town_back
        lda #<msg_goes_on
        ldx #>msg_goes_on
        jmp msg_set

; ---- data ----
save_stamps
!ifndef STAMP0 { STAMP0 = 0 }
!ifndef STAMP1 { STAMP1 = 0 }
!ifndef STAMP2 { STAMP2 = 0 }
!ifndef STAMP3 { STAMP3 = 0 }
!ifndef STAMP4 { STAMP4 = 0 }
!ifndef STAMP5 { STAMP5 = 0 }
!ifndef STAMP6 { STAMP6 = 0 }
!ifndef STAMP7 { STAMP7 = 0 }
        !word STAMP0, STAMP1, STAMP2, STAMP3, STAMP4, STAMP5, STAMP6, STAMP7
name_save   !text "SAVEGAME"            ; two names of one length
name_new    !text "SAVE NEW"
SAVE_NAME_LEN = 8
cmd_first
cmd_none    !byte 0
cmd_drop_new !byte 11
            !text "S0:SAVE NEW"
cmd_drop_old !byte 11
            !text "S0:SAVEGAME"
cmd_rename  !byte 20
!ifndef RENAME_FAILS {
            !text "R0:SAVEGAME=SAVE NEW"
} else {                                ; tests/test_save.py
            !text "R0:SAVEGAME=NOT HERE"
}
dk_cmd      !byte 0
dk_code     !byte 0, 0                  ; the drive's answer, two digits (0: none)
dk_fail     !byte 0
dk_why      !byte 0, 0                  ; ... to what went wrong
sv_why      !byte 0
save_only_new !byte 0                   ; 1: SAVE NEW is the good save on the disk, 2: and there is a bad SAVEGAME
save_asked  !byte 0                     ; 1: the question was on the screen (tests)
ask_texts   !word ask_fits, ask_damaged, ask_other
ask_fits    !scr "      a saved game is on this disk.", 0
ask_damaged !scr "     the saved game can't be read.", 0
ask_other   !scr "  the saved game is from an old version.", 0
ask_keys    !scr "    return: go on     f1: a new game", 0
ask_key     !scr "            f1: a new game", 0
txt_saving  !scr "saving...", 0
msg_saved     !scr "game saved.", 0
msg_goes_on   !scr "the game goes on.", 0
msg_protected !scr "this disk is write protected.", 0
msg_full      !scr "this disk is full.", 0
msg_no_save   !scr "the game can't be saved. try again.", 0
