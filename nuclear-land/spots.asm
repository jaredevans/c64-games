; Nuclear Land - skill spots: what U does where, from the location file (places/<name>.txt 'use' lines)
;
; A spot belongs to one squad member, who has to lead; it is a person to stand next to, a tile to stand
; beside or a tile to stand on. It may need a find first (the same needs codes as in conversations: with
; none of them met it isn't there yet). Using it can teach a word, set a flag and change map cells. Each
; spot has a flag of its own that says it is done: from then on it only says so, or, if it works
; 'once', it is no spot any more.

; spot_new: the leader uses the first spot here that is theirs, open and not done yet, in the file's order.
; C=1 if there was one: its message is on the message line, and the word it teaches lights up there.
; spot_old: C=1 if it is the turn of one that is done (examine.asm ex_stop), which says so again.
!zone spot_new
spot_new
        lda #0
        beq .go
spot_old
        lda #1
.go     sta sp_old
        ldx #0
.spot   cpx spot_n
        bcs .none
        stx sp_i
        lda spot_member,x
        cmp leader
        bne .next
        jsr spot_is_done
        lda #0
        rol
        cmp sp_old
        bne .next
        tax
        beq +
        ldx sp_i
        lda spot_once,x
        bne .next
+       jsr spot_open
        bcc .next
        jsr spot_here
        bcc .next
        lda sp_old
        bne .again
        ldx sp_i
        jsr spot_apply
        ldx sp_i
        lda spot_say_lo,x
        ldy spot_say_hi,x
        jsr msg_set_y
        ldx sp_i
        lda spot_learn,x
        cmp #$ff
        beq +
        jsr msg_mark_word
+       sec
        rts
.again  jsr ex_stop
        bcc .next
        ldx sp_i
        lda spot_again_lo,x
        ldy spot_again_hi,x
        jsr msg_set_y
        sec
        rts
.next   ldx sp_i
        inx
        bne .spot
.none   clc
        rts

; msg_set_y: msg_set for a text at Y:A (A = lo)
msg_set_y
        pha
        tya
        tax
        pla
        jmp msg_set

; spot_is_done: C=1 if spot X has been used. Clobbers A, X.
spot_is_done
        lda spot_done,x
        ora #NEED_FLAG
        jmp need_met

; spot_open: C=1 if spot sp_i needs nothing or has a need that is met. Clobbers A, X.
!zone spot_open
spot_open
        ldx sp_i
        lda spot_need0,x        ; no need at all (NEED_NONE is met)
        jsr need_met
        bcs .out
        ldx sp_i
        lda spot_need1,x
        jsr .more
        bcs .out
        ldx sp_i
        lda spot_need2,x
.more   cmp #NEED_NONE          ; (but no second need is not a need met)
        beq .no
        jmp need_met
.no     clc
.out    rts

; spot_here: C=1 if the leader is at spot sp_i
!zone spot_here
spot_here
        ldx sp_i
        lda spot_how,x
        cmp #SPOT_PERSON
        bne +
        lda spot_what0,x
        jmp cast_near
+       lda spot_what0,x
        jsr .tile
        bcs .out
        ldx sp_i
        lda spot_what1,x
        jsr .tile
        bcs .out
        ldx sp_i
        lda spot_what2,x
.tile   cmp #$ff                ; no such tile
        beq .no
        ldy spot_how,x
        cpy #SPOT_ON
        beq +
        jmp near_tile
+       jmp on_tile
.no     clc
.out    rts

; cast_near: C=1 if cast member A is next to the leader, as a townsperson or as a figure on the map.
; Clobbers A, X, Y, zp_tmp, zp_row, zp_src.
!zone cast_near
cast_near
        sta sp_cast
        ldy #0
.dir    jsr cell_beside
        sty pp_dir
        jsr person_at
        bcc +
        lda people_cast,x
        cmp sp_cast
        beq .yes                ; (C=1)
+       ldy pp_dir
        iny
        cpy #4
        bne .dir
        ldx sp_cast
        ; fall through

; figure_near: C=1 if cast member X is a figure on the map, next to the leader. Keeps X.
figure_near
        lda cast_tile0,x
        beq .no
        jsr near_tile
        bcs .yes
        lda cast_tile1,x
        jmp near_tile
.no     clc
.yes    rts

; spot_apply: everything spot X does: its word, its flag, its map changes, and it's done
!zone spot_apply
spot_apply
        stx sp_i
        lda spot_done,x
        jsr flag_set
        ldx sp_i
        lda spot_set,x
        cmp #$ff
        beq +
        jsr flag_set
+       ldx sp_i
        lda spot_learn,x
        cmp #$ff
        beq +
        jsr known_add
+       ldx sp_i
        ; fall through

; spot_cells: make spot X's map changes, on the map and on the screen on show
!zone spot_cells
spot_cells
        lda spot_cells_lo,x
        sta spot_ptr
        lda spot_cells_hi,x
        sta spot_ptr+1
        ldy #0
.cell   lda (spot_ptr),y        ; x, y, tile ... $ff
        cmp #$ff
        beq .out
        sta zp_tmp
        iny
        lda (spot_ptr),y
        sta zp_row
        iny
        lda (spot_ptr),y
        iny
        sty sp_y
        jsr cell_set
        ldy sp_y
        bne .cell
.out    rts

; spots_reapply: on arriving, the map (fresh from the disk) gets the changes of every spot already done
!zone spots_reapply
spots_reapply
        ldx #0
.spot   cpx spot_n
        bcs .out
        stx sp_i
        jsr spot_is_done
        ldx sp_i
        bcc +
        jsr spot_cells
        ldx sp_i
+       inx
        bne .spot
.out    rts

sp_i    !byte 0
sp_old  !byte 0                 ; 0: spot_new, 1: spot_old
sp_y    !byte 0
sp_cast !byte 0
