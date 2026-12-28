; Nuclear Land - rooms: one screen each, unpacked from the location file into the 18 rows below the town
; (map_below) when the squad enters one, and the ways between rooms and town (places/<name>.txt 'room' and
; 'way' lines). The camera stands still in a room (walk.asm cam_set); its rows count on from MAP_H.

ROOM_CAM_X = 0
ROOM_CAM_Y = MAP_H

; way_check: a step onto a way takes the squad to the cell it leads to. C=1 if it did.
!zone way_check
way_check
        ldx #0
.way    cpx way_n
        bcs .none
        lda way_x,x
        cmp leader_x
        bne .next
        lda way_y,x
        cmp leader_y
        bne .next
        lda way_from,x
        cmp cur_room
        beq .go
.next   inx
        bne .way
.none   clc
        rts
.go     stx way_i
        lda way_tx,x
        sta leader_x
        lda way_ty,x
        sta leader_y
        lda way_to,x
        jsr room_enter
        inc ways_taken
        lda #1                  ; nobody walks on before the key is released (walk.asm walk_update): the way
        sta way_wait            ; back is often the next cell
        jsr travel
        ldx way_i
        lda way_say_lo,x
        ldy way_say_hi,x
        jsr msg_set_y
        sec
        rts

; room_enter: the squad is in room A (0: the town, whose map is always there), with everything done there as
; it was left, and as the scene has it
!zone room_enter
room_enter
        sta cur_room
        ldx #$ff
        stx hear_cur
        tax
        beq .out
        lda room_map_lo-1,x
        sta zp_src
        lda room_map_hi-1,x
        sta zp_src+1
        lda #<map_below
        sta zp_dst
        lda #>map_below
        sta zp_dst+1
        jsr map_unpack
        jmp room_changes        ; scene.asm
.out    rts

; hear_check: on entering a zone where there is something to hear, its line. Of several zones here the first
; in the file counts whose 'after' is met and whose 'until' isn't, and that isn't used up ('once').
!zone hear_check
hear_check
        ldx #0
.zone   cpx hear_n
        bcs .none
        stx hear_i
        lda hear_room,x
        cmp cur_room
        bne .next
        lda leader_x
        cmp hear_x0,x
        bcc .next
        lda hear_x1,x
        cmp leader_x
        bcc .next
        lda leader_y
        cmp hear_y0,x
        bcc .next
        lda hear_y1,x
        cmp leader_y
        bcc .next
        lda hear_after0,x       ; its time hasn't come? (NEED_NONE is met)
        jsr need_met
        bcs +
        ldx hear_i
        lda hear_after1,x
        cmp #NEED_NONE
        beq .next
        jsr need_met
        bcc .next
+       ldx hear_i              ; heard already, and only once? (The one being heard goes on while the squad is there.)
        cpx hear_cur
        beq +
        lda hear_done,x
        bmi +
        ora #NEED_FLAG
        jsr need_met
        bcs .next
+       ldx hear_i
        lda hear_until,x
        cmp #NEED_NONE          ; (which need_met takes for met)
        beq .here
        jsr need_met
        bcc .here
.next   ldx hear_i
        inx
        bne .zone
.none   ldx #$ff
        stx hear_cur
        rts
.here   ldx hear_i
        cpx hear_cur
        beq .out
        stx hear_cur
        lda hear_done,x
        bmi +
        jsr flag_set
        ldx hear_i
+       lda hear_say_lo,x
        ldy hear_say_hi,x
        jmp msg_set_y
.out    rts

; map_unpack: map rows from zp_src to zp_dst. A byte from 1 to TILE_FIRST-1 says how many times the next
; one comes, TILE_FIRST and up is one tile, 0 ends it. Ground is packed as T_GROUND0 and comes in three
; kinds in turn (a row has 64 cells, so the next row starts one further on). tools/make_map.py pack() is
; the opposite. Clobbers A, X, Y, zp_src, zp_dst.
!zone map_unpack
map_unpack
        lda #0
        sta mu_ground
        tay
.next   lda (zp_src),y
        beq .out
        jsr .past
        ldx #1
        cmp #TILE_FIRST
        bcs .tile
        tax                     ; a count
        lda (zp_src),y
        jsr .past
.tile   sta mu_tile
.cell   lda mu_tile
        cmp #T_GROUND0
        bne +
        clc
        adc mu_ground
+       sta (zp_dst),y
        inc zp_dst
        bne +
        inc zp_dst+1
+       inc mu_ground
        lda mu_ground
        cmp #3
        bne +
        sty mu_ground
+       dex
        bne .cell
        beq .next
.past   inc zp_src
        bne .out
        inc zp_src+1
.out    rts

cur_room   !byte 0              ; the room the squad is in, 0: the town
hear_cur   !byte $ff            ; the zone whose sound was the last one, $ff: none
hear_i     !byte 0
way_i      !byte 0
way_wait   !byte 0              ; 1: just arrived, the direction key is still down
ways_taken !byte 0              ; (tests)
mu_tile    !byte 0
mu_ground  !byte 0
