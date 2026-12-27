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

; room_enter: the squad is in room A (0: the town, whose map is always there)
!zone room_enter
room_enter
        sta cur_room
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
        jmp map_unpack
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
way_i      !byte 0
way_wait   !byte 0              ; 1: just arrived, the direction key is still down
ways_taken !byte 0              ; (tests)
mu_tile    !byte 0
mu_ground  !byte 0
