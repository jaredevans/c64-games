; Nuclear Land - confronting somebody in front of everybody (dialogue/<place>/confront.txt)
;
; From when flag face_after is set, talking to face_cast loads "FACE <place>" (disk.asm), a talk file whose header
; points to a CONF_ record (tools/make_dialogue.py _face_block). They deny one thing after another: a denial
; falls to one of its words, if the squad has found that out. What has fallen is kept in flags (face_done: it has
; begun, then one per denial), so the squad can leave and come back. When nothing is left to deny, RETURN brings
; the confession, which sets flag face_until. After that the file is an ordinary conversation.

; conf_enter: opens the conversation, if this is a confrontation: C=1
!zone conf_enter
conf_enter
        lda #0
        sta conf_mode
        ldy #DLG_FACE+1
        lda (dlg_ptr),y
        beq .no
        lda face_until
        ora #NEED_FLAG
        jsr need_met
        bcs .no
        inc conf_mode
        jsr conf_find
        lda face_done
        ora #NEED_FLAG
        jsr need_met
        bcs .again
        lda face_done
        jsr flag_set
        ldy #CONF_START
        jsr conf_speeches
        jmp +
.again  ldy #CONF_AGAIN
        jsr conf_say
+       jsr conf_stands
        sec
        rts
.no     clc
        rts

; conf_find: conf_at = the first denial that still stands, conf_n = how many there are
!zone conf_find
conf_find
        ldy #DLG_FACE
        jsr dlg_ptr_src
        ldy #CONF_N
        lda (zp_src),y
        sta conf_n
        lda #0
        sta conf_at
.next   lda conf_at
        cmp conf_n
        beq .out
        sec                     ; its flag: face_done + 1 + conf_at
        adc face_done
        ora #NEED_FLAG
        jsr need_met
        bcc .out
        inc conf_at
        bne .next
.out    rts

; conf_ptr: txt_ptr = the word at the CONF_ record + Y. Clobbers A, Y, zp_src.
conf_ptr
        sty conf_y
        ldy #DLG_FACE
        jsr dlg_ptr_src
        ldy conf_y
        lda (zp_src),y
        sta txt_ptr
        iny
        lda (zp_src),y
        sta txt_ptr+1
        rts

; conf_say: the lines that word points to
conf_say
        jsr conf_ptr
        lda #COL_LGREY
        sta bm_fg
        jmp conv_lines

; conf_stands: what they say next: the denial that stands, or nothing any more
!zone conf_stands
conf_stands
        ldy #CONF_SILENCE
        ldx conf_at
        cpx conf_n
        beq conf_say
        lda conf_first,x
        clc
        adc #DENIAL_SAY
        tay
        bne conf_say

; conf_speeches: those of the speeches that word points to whose condition is met
!zone conf_speeches
conf_speeches
        jsr conf_ptr
        lda txt_ptr
        sta conf_list
        lda txt_ptr+1
        sta conf_list+1
.next   lda conf_list
        sta zp_src
        lda conf_list+1
        sta zp_src+1
        ldy #0
        lda (zp_src),y          ; who: the one confronted, or somebody else
        bmi .out
        tax
        lda conf_cols,x
        sta bm_fg
        iny
        lda (zp_src),y
        jsr need_met
        bcc +
        ldy #2
        lda (zp_src),y
        sta txt_ptr
        iny
        lda (zp_src),y
        sta txt_ptr+1
        jsr conv_lines
+       lda conf_list
        clc
        adc #SPEECH_SIZE
        sta conf_list
        bcc .next
        inc conf_list+1
        bne .next
.out    rts

; conf_ask: the word in input_buf, held up to them
!zone conf_ask
conf_ask
        ldy #CONF_SILENCE
        lda conf_mode
        cmp #1
        bne .say
        ldx conf_at
        cpx conf_n
        beq .say
        lda conf_first,x        ; one of the words it falls to, and found out?
        sta conf_i
        lda #DENIAL_BYS
        sta conf_left
.by     ldy #DLG_FACE
        jsr dlg_ptr_src
        ldy conf_i
        lda (zp_src),y
        cmp #NEED_NONE
        beq .no
        sta conf_word
        jsr typed_is
        bcc +
        lda conf_word
        jsr known_has
        bcs .falls
+       inc conf_i
        dec conf_left
        bne .by
.no     ldy #0                  ; something else that is known?
.known  cpy known_n
        beq .unfound
        sty conf_i
        lda known_ids,y
        jsr typed_is
        bcs .brush
        ldy conf_i
        iny
        bne .known
.brush  ldy #CONF_BRUSH
        bne +
.unfound
        ldy #CONF_UNFOUND
+       jsr conf_say
        ldy #DLG_FACE           ; Vesna has an idea
        jsr dlg_ptr_src
        ldx conf_at
        lda conf_first,x
        clc
        adc #DENIAL_HINT
        tay
        jmp talk_offer
.say    jmp conf_say
.falls  lda conf_at
        sec
        adc face_done
        jsr flag_set
        ldx conf_at
        lda conf_first,x
        clc
        adc #DENIAL_REPLY
        tay
        jsr conf_speeches
        inc conf_at
        jsr conf_stands
        jmp talk_header

; typed_is: C=1 if the typed word means keyword A: equal, or both have 4 letters and more and the first 4 agree.
; Clobbers A, X, Y, zp_src, zp_tmp.
!zone typed_is
typed_is
        jsr kw_addr
        ldy #0
-       lda (zp_src),y          ; Y = its length
        beq +
        iny
        cpy #KW_LEN
        bne -
+       ldx input_len
        cpx #4
        bcc .short
        cpy #4
        bcc .no
        ldy #4
        bne .cmp
.short  cpy input_len
        bne .no
.cmp    dey
-       lda (zp_src),y
        cmp input_buf,y
        bne .no
        dey
        bpl -
        sec
        rts
.no     clc
        rts

; conf_due: C=1 if RETURN brings the confession
!zone conf_due
conf_due
        lda conf_mode
        cmp #1
        bne .no
        lda conf_at
        cmp conf_n              ; (at most conf_n)
        rts
.no     clc
        rts

; conf_return: RETURN on an empty line. C=0: they confess; C=1: the squad leaves.
!zone conf_return
conf_return
        jsr conf_due
        bcc .leave
        inc conf_mode
        lda face_until
        jsr flag_set
        jsr conv_begin
        ldy #CONF_CONFESS
        jsr conf_speeches
        jsr conv_end
        jsr talk_thint
        clc
        rts
.leave  sec
        rts

; conf_header: C=1 in the file for a confrontation: txt_ptr = what the crowd makes of it, or nothing afterwards
!zone conf_header
conf_header
        ldy #DLG_FACE+1
        lda (dlg_ptr),y
        beq .no
        lda conf_mode
        beq .none
        ldy #CONF_CROWD
        ldx conf_at
        beq +
        lda conf_first-1,x
        clc
        adc #DENIAL_CROWD
        tay
+       jsr conf_ptr
        sec
        rts
.none   lda #<conf_empty
        sta txt_ptr
        lda #>conf_empty
        sta txt_ptr+1
        sec
        rts
.no     clc
        rts

conf_first  !for i, 0, 3 { !byte CONF_DENIALS + i*DENIAL_SIZE }     ; where each denial starts in the record
conf_cols   !byte COL_LGREY, COL_CYAN
conf_empty  !byte 0
conf_mode   !byte 0             ; 1: they are being confronted, 2: ... and have confessed, 0: no
conf_at     !byte 0
conf_n      !byte 0
conf_y      !byte 0
conf_i      !byte 0
conf_left   !byte 0
conf_word   !byte 0
conf_list   !word 0
