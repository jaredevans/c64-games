; Nuclear Land - status line (screen row 0, both buffers): place name + Geiger meter
;
;   cols 0-26  the location's title, " - " and the leader's place name (14 chars)          cyan
;   cols 28-30 "rad"                                                                       cyan
;   cols 32-39 Geiger meter: rad_now, the leader's cell (0..8) cells lit         yellow / light red
; The fixed text and all colours are written once by status_init; status_draw rewrites only the
; name and the meter (on arriving somewhere and after every completed step).

STATUS_METER_COL = 32

!zone status_init
status_init
        ldx #39
-       lda status_fixed,x
        sta SCREEN_A + ROW_STATUS*40,x
        sta SCREEN_B + ROW_STATUS*40,x
        lda status_cols,x
        sta COLRAM + ROW_STATUS*40,x
        dex
        bpl -
        ldx #0                  ; the title: at most 10 characters
-       cpx loc_title_len
        beq +
        lda loc_title,x
        sta SCREEN_A + ROW_STATUS*40,x
        sta SCREEN_B + ROW_STATUS*40,x
        inx
        bne -
+       lda #'-'
        sta SCREEN_A + ROW_STATUS*40 + 1,x
        sta SCREEN_B + ROW_STATUS*40 + 1,x
        ; fall through

; status_draw: place name + meter for (leader_x, leader_y). Clobbers A, X, Y, zp_src, zp_tmp.
!zone status_draw
status_draw
        ldx cur_room            ; a room has a name of its own
        beq .town
        lda room_name_lo-1,x
        sta zp_src
        lda room_name_hi-1,x
        bne .name
.town   ldx #0                  ; first place rect containing the leader (the last one is the map)
-       lda leader_x
        cmp place_x0,x
        bcc .next
        lda place_x1,x
        cmp leader_x
        bcc .next
        lda leader_y
        cmp place_y0,x
        bcc .next
        lda place_y1,x
        cmp leader_y
        bcs .found
.next   inx
        cpx place_last
        bne -
.found  lda place_name_lo,x
        sta zp_src
        lda place_name_hi,x
.name   sta zp_src+1
        ldx loc_title_len
        ldy #0
-       lda (zp_src),y
        sta SCREEN_A + ROW_STATUS*40 + 3,x      ; (after the title and " - ")
        sta SCREEN_B + ROW_STATUS*40 + 3,x
        inx
        iny
        cpy #14
        bne -
        lda rad_now
        sta zp_tmp              ; cells < rad are lit
        ldx #0
-       lda #G_METER_OFF
        cpx zp_tmp
        bcs +
        lda #G_METER_ON
+       sta SCREEN_A + ROW_STATUS*40 + STATUS_METER_COL,x
        sta SCREEN_B + ROW_STATUS*40 + STATUS_METER_COL,x
        inx
        cpx #8
        bne -
        rts

; rad_update: rad_now = the radiation level at the leader's cell. Once per step (on_step_end) and on
; arriving somewhere; everything else reads rad_now.
rad_update
        lda leader_x
        sta zp_tmp
        lda leader_y
        sta zp_row
        jsr rad_at
        sta rad_now
        rts

; rad_at: A = radiation level at cell (zp_tmp, zp_row): 8 on a hot spot, 2 less per cell of distance to
; the nearest one (a diagonal is one step), so only the 7x7 cells around it matter. 0 in a room
; (rows MAP_H and up). About 2300 cycles. Keeps X, zp_tmp and zp_row. Clobbers Y, zp_src.
RAD_REACH = 3
!zone rad_at
rad_at
        lda zp_row
        cmp #MAP_H
        bcc +
        lda #0
        rts
+       stx rd_x
        sta rd_y
        lda #RAD_REACH + 1
        sta rd_best             ; distance to the nearest hot spot found so far
        ldx #2*RAD_REACH
.row    lda rd_abs,x            ; this row can't be nearer than its own distance
        cmp rd_best
        bcs .next
        sta rd_dy
        txa
        clc
        adc rd_y
        sec
        sbc #RAD_REACH
        bcc .next               ; above the map
        cmp #MAP_H
        bcs .next               ; below the town
        sta zp_row
        jsr map_cell_ptr
        lda zp_src              ; the row's cell RAD_REACH to the left: column Y - RAD_REACH
        sec
        sbc #RAD_REACH
        sta zp_src
        bcs +
        dec zp_src+1
+       ldy #2*RAD_REACH
.col    tya
        clc
        adc zp_tmp
        sec
        sbc #RAD_REACH
        cmp #MAP_W              ; off the left edge (wrapped to 253 and up) or the right one
        bcs .skip
        lda (zp_src),y
        cmp #T_HOT0
        beq .hot
        cmp #T_HOT1
        bne .skip
.hot    lda rd_abs,y            ; distance = the larger of the two
        cmp rd_dy
        bcs +
        lda rd_dy
+       cmp rd_best
        bcs .skip
        sta rd_best
.skip   dey
        bpl .col
.next   dex
        bpl .row
        lda rd_y
        sta zp_row
        ldx rd_x
        ldy rd_best
        lda rd_level,y
        rts

rd_abs   !byte 3, 2, 1, 0, 1, 2, 3
rd_level !byte 8, 6, 4, 2, 0
rd_x     !byte 0
rd_y     !byte 0
rd_dy    !byte 0
rd_best  !byte 0
rad_now  !byte 0

!ifdef RADTEST {
; radtest_run: rad_at for every map row (town and room) into $9000 (tests/test_radiation_field.py)
!zone radtest
radtest_run
        lda #<$9000
        sta zp_dst
        lda #>$9000
        sta zp_dst+1
        lda #0
        sta zp_row
.r      lda #0
        sta zp_tmp
.c      jsr rad_at
        ldy zp_tmp
        sta (zp_dst),y
        inc zp_tmp
        lda zp_tmp
        cmp #MAP_W
        bne .c
        lda zp_dst
        clc
        adc #MAP_W
        sta zp_dst
        bcc +
        inc zp_dst+1
+       inc zp_row
        lda zp_row
        cmp #MAP_H + MAP_ROWS
        bne .r
        rts
}

status_fixed
        !fill 27, ' '
        !scr " rad "
        !fill 8, ' '
status_cols
        !fill 32, COL_CYAN
        !fill 4, COL_YELLOW
        !fill 4, COL_LRED
