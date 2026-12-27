; Nuclear Land - U looks around: finds, looks and remarks, from the location file (places/<name>.txt
; 'find', 'look' and 'kind' lines)
;
; Something new always comes first: a skill spot (spots.asm), then a find that is the leader's. A find
; teaches a word that comes from nowhere else, so a find is made when its word is on the Known list. Then
; Maren treats a hurt squad if she can. Otherwise every press goes to the next stop: spots that aren't open yet, used spots, finds for
; somebody else, finds made, looks, remarks about the tiles beside and under the leader and, for Maren,
; the treatment. After the last comes the first, so nothing here can hide anything else.

; act_use: the leader looks around (U). A sick Maren can't help.
!zone act_use
act_use
        jsr .look
use_done                        ; (tests/test_examine.py breaks here: the message is complete)
        rts
.look   lda leader
        cmp #2
        bne +
        lda squad_hp+2
        bne +
        lda #<msg_maren_sick
        ldx #>msg_maren_sick
        jmp msg_set
+       jsr spot_new
        bcc examine
        lda #0
        sta ex_turn
        rts

!zone examine
examine
        ldx #0                  ; a find that is the leader's and not made yet
.new    cpx find_n
        bcs .treat
        stx ex_i
        lda find_by,x
        bmi +                   ; ($ff: anyone's)
        cmp leader
        bne .nextn
+       jsr find_made
        bcs .nextn
        jsr find_here
        bcc .nextn
        ldx ex_i
        lda find_say_lo,x
        ldy find_say_hi,x
        jsr say_line
        ldx ex_i
        lda find_word,x
        pha
        jsr known_add
        pla
        jsr msg_mark_word
        lda #0
        sta ex_turn
        rts
.nextn  ldx ex_i
        inx
        bne .new

.treat  lda leader              ; Maren, rested, somewhere cooler, with someone to treat
        cmp #2
        bne .cycle
        lda heal_cool
        bne .cycle
        lda rad_now
        cmp #8
        beq .cycle
        ldx #3
-       lda squad_hp,x
        cmp #HP_MAX
        bcc .heal
        dex
        bpl -
        bmi .cycle
.heal   jmp squad_heal

.cycle  lda ex_turn             ; stops to pass by before the one whose turn it is
        sta ex_left
        jsr spot_shut
        bcs ++
        jsr spot_old
        bcc +
++      rts
+       lda #0                  ; finds: first those for somebody else, then those made
        sta ex_pass
.finds  ldx #0
.find   cpx find_n
        bcs .endf
        stx ex_i
        jsr find_made
        lda #0
        rol
        cmp ex_pass
        bne .nextf
        jsr find_here
        bcc .nextf
        jsr ex_stop
        bcs .tell
.nextf  ldx ex_i
        inx
        bne .find
.endf   lda ex_pass
        bne .looks
        inc ex_pass
        bne .finds
.tell   ldx ex_i
        lda ex_pass
        beq .other
        lda find_again_lo,x
        ldy find_again_hi,x
        jmp say_line
.other  lda #<msg_one_for
        ldx #>msg_one_for
        jsr msg_set
        ldx ex_i
        ldy find_by,x
        lda member_name_lo,y
        ldx member_name_hi,y
        jsr msg_add
        lda #<msg_dot
        ldx #>msg_dot
        jmp msg_add

.looks  ldx #0
.lookat cpx look_n
        bcs .kinds
        stx ex_i
        lda look_room,x
        cmp cur_room
        bne .nextl
        lda look_x,x
        ldy look_y,x
        jsr cell_here
        bcc .nextl
        jsr ex_stop
        bcc .nextl
        ldx ex_i
        lda look_set,x
        jmp say_set
.nextl  ldx ex_i
        inx
        bne .lookat

.kinds  ldy #4                  ; the kinds of tile beside and under the leader
-       sty ex_i
        jsr kind_at
        ldy ex_i
        sta ex_sets,y
        dey
        bpl -
        lda #0                  ; each once, in the order of the location's file
.kind   sta ex_set
        ldx #$ff                ; X = the lowest from ex_set up
        ldy #4
-       lda ex_sets,y
        cmp ex_set
        bcc +
        stx ex_low
        cmp ex_low
        bcs +
        tax
+       dey
        bpl -
        cpx #$ff
        beq .rest
        stx ex_set
        jsr ex_stop
        lda ex_set
        bcc +
        jmp say_set
+       adc #1                  ; (C=0)
        bne .kind

.rest   lda leader
        cmp #2
        bne .end
        jsr ex_stop
        bcc .end
        jmp squad_heal
.end    lda ex_turn
        beq .nothing
        lda #0                  ; past the last stop: from the first again
        sta ex_turn
        jmp .cycle
.nothing
        lda #<msg_nothing
        ldy #>msg_nothing
        jmp say_line

; ex_stop: here is a stop. C=1 if it is the one whose turn it is. Clobbers A.
!zone ex_stop
ex_stop
        lda ex_left
        beq .yes
        dec ex_left
        clc
        rts
.yes    inc ex_turn
        sec
        rts

; find_made: C=1 if find ex_i has been made. Clobbers A, X.
find_made
        ldx ex_i
        lda find_word,x
        jmp known_has

; find_here: C=1 if the leader is on or beside find ex_i. Clobbers A, X, Y.
find_here
        ldx ex_i
        lda find_room,x
        cmp cur_room
        beq +
        clc
        rts
+       lda find_x,x
        ldy find_y,x
        ; fall through

; cell_here: C=1 if the leader is on or beside cell (A, Y). Clobbers A, Y.
!zone cell_here
cell_here
        sec
        sbc leader_x
        sta ex_dx
        tya
        sec
        sbc leader_y
        beq .row
        ldy ex_dx
        beq .near               ; the same column
        clc
        rts
.row    lda ex_dx
.near   clc                     ; -1, 0 or 1 apart?
        adc #1
        cmp #3
        bcs .no
        sec
        rts
.no     clc
        rts

; kind_at: A = the set of remarks for the tile beside the leader in direction Y (4: the leader's own), $ff if
; it has none. Clobbers X, Y, zp_tmp, zp_row, zp_src.
!zone kind_at
kind_at
        cpy #4
        bcs .own
        jsr cell_beside
        jmp .cell
.own    lda leader_x
        sta zp_tmp
        lda leader_y
        sta zp_row
.cell   jsr map_cell_ptr
        ldy #0
        lda (zp_src),y
        ldx kind_n
        beq .none
-       cmp kind_tile-1,x
        beq .yes
        dex
        bne -
.none   lda #$ff
        rts
.yes    lda kind_set-1,x
        rts

; say_set: the leader's line of set A
say_set
        asl
        asl
        ora leader
        tax
        lda set_say_lo,x
        ldy set_say_hi,x
        ; fall through

; say_line: the leader says the line at Y:A (A = lo): "dials: ..."
say_line
        sta ex_line
        sty ex_line+1
        lda leader
        jsr msg_member
        lda #<msg_colon
        ldx #>msg_colon
        jsr msg_add
        lda ex_line
        ldx ex_line+1
        jmp msg_add

; msg_mark_word: word A lights up in the message, where it stands as a word of its own. Clobbers A, X, Y,
; zp_src, zp_tmp.
!zone msg_mark_word
msg_mark_word
        jsr kw_addr
        ldx #0
.at     stx ex_i
        dex                     ; the letter before
        bmi +
        lda msg_buf,x
        jsr .letter
        bcs .no
+       inx
        ldy #0
-       lda (zp_src),y          ; (the Known list has capitals)
        beq .whole
        and #$1f
        cmp msg_buf,x           ; (0 after the 40th)
        bne .no
        inx
        iny
        cpy #KW_LEN
        bne -
.whole  lda msg_buf,x           ; the letter after
        jsr .letter
        bcs .no
        sty msg_mark_n
        lda ex_i
        sta msg_mark_from
        rts
.no     ldx ex_i
        inx
        cpx #40
        bne .at
        rts
.letter cmp #1                  ; C=1 if A is a letter (1-26)
        bcc .is_not
        cmp #27
        bcs .is_not
        sec
        rts
.is_not clc
        rts

msg_colon    !scr ": ", 0
msg_one_for  !scr "looks like one for ", 0
msg_nothing  !scr "nothing to see here.", 0

ex_turn !byte 0                 ; the stop the next press goes to; back to 0 after a step (walk.asm)
ex_left !byte 0
ex_pass !byte 0
ex_i    !byte 0
ex_dx   !byte 0
ex_sets !fill 5, 0
ex_set  !byte 0
ex_low  !byte 0
ex_line !word 0
