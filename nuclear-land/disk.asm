; Nuclear Land - loading from disk (disk_load), and the file of the person a conversation is with, kept
; in an REU (locations: place.asm)
;
; A talk file, "TALK <place><cast letter>" (tools/make_disk.py), is loaded to TALK_BUF: the portrait,
; the eye sprites (padded to TALK_EYES_LEN), then three bytes that say whose file it is (TALK_MAGIC,
; place, slot) and that person's dialogue block at DLG_BLOCK (tools/make_dialogue.py). The slot is their
; cast index; FACE_SLOT is the file "FACE <place>", which somebody has from when they are confronted.

REU_CMD      = $df01            ; RAM Expansion Unit (1700/1750/1764, or an emulated one)
REU_C64      = $df02            ; 2 bytes: C64 address
REU_ADDR     = $df04            ; 3 bytes: REU address (lo, hi, bank)
REU_LEN      = $df07            ; 2 bytes: length
REU_CTRL     = $df0a            ; address control: 0 = both addresses count up
REU_STASH    = $90              ; C64 -> REU, now (bit 4: don't wait for a write to $FF00)
REU_FETCH    = $91              ; REU -> C64, now
SETMSG       = $ff90
SETLFS       = $ffba
SETNAM       = $ffbd
LOAD         = $ffd5            ; through the $0330 vector, so fastload cartridges speed it up
KSTATUS      = $90              ; KERNAL I/O status
KDEVICE      = $ba              ; the device the game was loaded from
ROW_LOADING  = 11
TALK_MAGIC   = 'P' & $7f        ; (the format: tools/make_disk.py TALK_MAGIC has the same letter)
TALK_LEN     = VIC_BANK - TALK_BUF      ; the REU keeps the whole area: slot * $2000
FACE_SLOT    = 8

; talk_load: the talk person's file into TALK_BUF. C=0 if it is there, C=1 if it can't be read.
; Nothing to do when that person's file is there already. With an REU, a file loaded once is kept
; there and fetched by DMA after that. While the disk is read, the screen shows "you approach
; <name>..." (plain text mode: the KERNAL's serial routines CLI, so the raster split can't run).
; Called with the display off and IRQs disabled; leaves them so.
!zone talk_load
talk_load
        lda talk_person         ; their own file, or the one for the confrontation?
        cmp face_cast
        bne +
        lda face_after
        jsr need_met
        lda talk_person
        bcc +
        lda #FACE_SLOT
+       sta talk_slot_n
        cmp talk_loaded
        beq .ok
        lda reu_present
        beq .disk
        jsr .bit
        and talk_cached,y
        beq .disk
        lda talk_slot_n
        sta talk_loaded
        jsr talk_slot           ; cached: one DMA, no disk
        lda #REU_FETCH
        jsr reu_xfer
.ok     clc
        rts
.bit    ldy #0                  ; A = the slot's bit in talk_cached + Y
        lda talk_slot_n
        cmp #8
        bcc +
        iny
+       and #7
        tax
        lda eye_bit_8,x
        rts
.disk   lda #$ff                ; until it has arrived whole
        sta talk_loaded
        jsr loading_show
        ldy talk_slot_n
        ldx #4                  ; "TALK ", the place number, the cast letter; or "FACE ", the place number
-       lda talk_file,x
        cpy #FACE_SLOT
        bne +
        lda face_file,x
+       sta disk_name,x
        dex
        bpl -
        lda loc_place
        ora #'0'
        sta disk_name+5
        ldx talk_person
        lda cast_letter,x
        sta disk_name+6
        lda #TALK_NAME_LEN
        cpy #FACE_SLOT
        bne +
        lda #TALK_NAME_LEN-1
+       sta disk_name_len
!ifdef NODRIVE {                ; tests/test_talk_load.py: the drive has been switched off
        lda #9
        sta KDEVICE
}
        ldx #<TALK_BUF
        ldy #>TALK_BUF
        jsr disk_load
        php
        inc talk_disk_loads
!ifdef BADTALK {                ; tests/test_talk_load.py: spoil the first BADTALK loads
        lda talk_disk_loads
        cmp #BADTALK + 1
        bcs +
        inc DLG_BUF+1
+
}
!ifdef OLDTALK {                ; tests/test_talk_load.py: a file in the format before this one
        lda #'O' & $7f
        sta DLG_BUF
}
!ifdef LOADKEYS {               ; tests/test_talk_load.py: X, RETURN, RETURN typed during the load
        lda #'X'
        sta KEYBUF
        lda #13
        sta KEYBUF+1
        sta KEYBUF+2
        lda #3
        sta KEYBUF_N
}
        plp
        bcs .fail
        lda DLG_BUF             ; this person's file, and not some other one?
        cmp #TALK_MAGIC
        bne .fail
        lda DLG_BUF+1
        cmp loc_place
        bne .fail
        lda DLG_BUF+2
        cmp talk_slot_n
        bne .fail
        sta talk_loaded
        lda reu_present         ; keep it for next time
        beq +
        jsr talk_slot
        lda #REU_STASH
        jsr reu_xfer
        jsr .bit
        ora talk_cached,y
        sta talk_cached,y
+       clc
        rts
.fail   sec
        rts

; disk_load: the file disk_name (disk_name_len characters) to address X (lo), Y (hi), from the drive
; the game came from. C=0 if it was loaded without an error. Called with IRQs disabled and leaves
; them so, with the display off (what is on the screen meanwhile is the caller's business: with the
; raster IRQ off it must be a steady text screen).
!zone disk_load
disk_load
        stx dl_to
        sty dl_to+1
        jsr disk_quiet
        jsr disk_device
        lda #1
        ldy #0                  ; secondary address 0: load to X/Y, not the file's own address
        jsr SETLFS
        lda disk_name_len
        ldx #<disk_name
        ldy #>disk_name
        jsr SETNAM
        lda #0                  ; load, not verify
        ldx dl_to
        ldy dl_to+1
        jsr LOAD
        sei
        lda #0
        rol                     ; the KERNAL's error flag
        sta dl_err
        lda KSTATUS
        and #%10000011          ; device not present, timeouts (bit 6 = end of file is normal)
        ora dl_err
        sta dl_err
        lda #D011_OFF
        sta VIC_CTRL1
        lda #1
        sta VIC_IRQ
        sta VIC_IRQEN
        lda #0
        cmp dl_err              ; C=1 only if there was no error...
        lda #0
        rol
        eor #1                  ; ...and the caller wants it the other way round
        lsr
        rts

; disk_quiet: the KERNAL's serial routines CLI: no raster IRQs while they are used, and no "SEARCHING FOR" / "LOADING"
disk_quiet
        lda #0
        sta VIC_IRQEN
        lda #1
        sta VIC_IRQ
        lda #0
        jmp SETMSG

; disk_device: X = the drive the game came from
disk_device
        lda KDEVICE
        cmp #8
        bcs +
        lda #8                  ; started some other way (injected): assume drive 8
+       tax
        rts

; loading_show: "you approach <name>..." on the (otherwise empty) text screen, and that screen on
!zone loading_show
loading_show
        lda #<(TALK_TEXT + ROW_LOADING*40 + 8)
        ldx #>(TALK_TEXT + ROW_LOADING*40 + 8)
        jsr text_at
        lda #<txt_approach
        ldx #>txt_approach
        jsr text_put
        jsr talk_name
        jsr text_put
        lda #<txt_dots
        ldx #>txt_dots
        jsr text_put
        ; fall through

; loading_on: the text screen on, with rows ROW_LOADING to ROW_LOADING+2 in light grey: plain text
; mode, steady without IRQs
loading_on
        ldx #3*40-1
        lda #COL_LGREY
-       sta COLRAM + ROW_LOADING*40,x
        dex
        bpl -
        lda #D018_B
        sta VIC_MEM
        lda #D016_STD
        sta VIC_CTRL2
        lda #D011_TXT
        sta VIC_CTRL1
        rts

; text_at: the next text_put goes to X:A (A = lo). text_put: the 0-terminated text X:A to the screen,
; and the next one right after it. Clobbers A, Y, zp_src.
!zone text_put
text_at
        sta zp_dst
        stx zp_dst+1
        rts
text_put
        sta zp_src
        stx zp_src+1
        ldy #0
-       lda (zp_src),y
        beq +
        sta (zp_dst),y
        iny
        bne -
+       tya
        clc
        adc zp_dst
        sta zp_dst
        bcc +
        inc zp_dst+1
+       rts

; talk_slot: set up the REU transfer of TALK_BUF for slot talk_slot_n
talk_slot
        lda #<TALK_BUF
        sta reu_c64
        sta reu_off
        lda #>TALK_BUF
        sta reu_c64+1
        lda talk_slot_n
        asl
        asl
        asl
        asl
        asl
        sta reu_off+1           ; slot * $2000
        lda #0
        rol
        sta reu_bank            ; (slot 8: bank 1)
        lda #<TALK_LEN
        sta reu_len
        lda #>TALK_LEN
        sta reu_len+1
        rts
!if <TALK_BUF != 0 {
        !error "talk_slot: TALK_BUF must start a page"
}

; reu_xfer: A = REU_STASH or REU_FETCH: reu_len bytes between C64 reu_c64 and REU bank reu_bank, reu_off.
; The CPU waits while the REU copies.
!zone reu_xfer
reu_xfer
        pha
        lda reu_c64
        sta REU_C64
        lda reu_c64+1
        sta REU_C64+1
        lda reu_off
        sta REU_ADDR
        lda reu_off+1
        sta REU_ADDR+1
        lda reu_bank
        sta REU_ADDR+2
        lda #0
        sta REU_CTRL
        lda reu_len
        sta REU_LEN
        lda reu_len+1
        sta REU_LEN+1
        pla
        sta REU_CMD
        rts

; reu_detect (at start): reu_present = 1 if an REU answers. Its address registers must read back
; what was written (without an REU, $DFxx reads are whatever was last on the bus), and a byte
; stashed and fetched back must survive, twice with different values.
!zone reu_detect
reu_detect
        lda #0
        sta reu_present
        ldx #3
-       txa
        eor #$a5
        sta REU_C64,x
        dex
        bpl -
        ldx #3
-       txa
        eor #$a5
        cmp REU_C64,x
        bne .out
        dex
        bpl -
        lda #<reu_probe
        sta reu_c64
        lda #>reu_probe
        sta reu_c64+1
        lda #0
        sta reu_off
        lda #$ff                ; REU $00FF00: above the 8 slots (slot 7 ends at $FDFF)
        sta reu_off+1
        lda #1
        sta reu_len
        lda #0
        sta reu_len+1
        lda #$5a
        jsr .probe
        bne .out
        lda #$a5
        jsr .probe
        bne .out
        inc reu_present
.out    rts
.probe  sta reu_probe           ; stash A, clear it, fetch it back: Z = 1 if it survived
        pha
        lda #REU_STASH
        jsr reu_xfer
        lda #0
        sta reu_probe
        lda #REU_FETCH
        jsr reu_xfer
        pla
        cmp reu_probe
        rts

; ---- data ----
talk_file   !text "TALK "
face_file   !text "FACE "
TALK_NAME_LEN = 7
disk_name   !fill 16, 0
disk_name_len !byte 0
dl_to       !word 0
dl_err      !byte 0
talk_loaded !byte $ff           ; cast index whose file is in TALK_BUF ($ff: none)
talk_cached !byte 0             ; bit per slot: that file is in the REU
face_cached !byte 0             ; ... slot 8
talk_slot_n !byte 0             ; the slot of the file that is wanted
reu_bank    !byte 0
talk_disk_loads !byte 0         ; talk files read from disk (tests)
reu_present !byte 0
reu_probe   !byte 0
reu_c64     !word 0
reu_off     !word 0
reu_len     !word 0
eye_bit_8   !byte 1, 2, 4, 8, 16, 32, 64, 128
