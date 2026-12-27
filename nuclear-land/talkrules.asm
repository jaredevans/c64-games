; Nuclear Land - conversation rules: keyword matching, answers that need a find, the Known list
;
; Matching: a typed word hits a keyword if they are equal, or if both have 4+ letters and their
; first 4 agree (tools/make_dialogue.py stores each keyword as its first 4 letters + its length).
; A topic either answers at once or needs a find: up to three needs codes, any one of them met is
; enough. Until then the person brushes the question off and is "holding something back" (held bit),
; until it is asked again and answered (asked bit). Answers reveal keywords, which join the squad's
; Known list once.

KNOWN_MAX = 32

; talk_meet: on entering - this person has been met
talk_meet
        ldx talk_person
        lda #1
        sta met,x
        rts

; talk_ask: answer the word in input_buf/input_len
!zone talk_ask
talk_ask
        ldy #DLG_KEYS
        lda (dlg_ptr),y
        sta zp_src
        iny
        lda (dlg_ptr),y
        sta zp_src+1
        ldy #DLG_NKEYS
        lda (dlg_ptr),y
        sta tr_n
.key    lda tr_n
        bne +
        ldy #DLG_UNKNOWN        ; no topic: "never heard of it"
        jmp .lines
+       ldy #4                  ; keyword length
        lda input_len
        cmp #4
        bcc .short
        lda (zp_src),y          ; typed 4+: the keyword must be 4+ too, first 4 letters agree
        cmp #4
        bcc .next
        ldy #3
        bne .cmp
.short  lda (zp_src),y          ; typed 1-3: same length, all letters agree
        cmp input_len
        bne .next
        ldy input_len
        dey
.cmp    lda input_buf,y
        cmp (zp_src),y
        bne .next
        dey
        bpl .cmp
        jmp .hit
.next   lda zp_src
        clc
        adc #KEY_SIZE
        sta zp_src
        bcc +
        inc zp_src+1
+       dec tr_n
        jmp .key

.hit    ldy #5                  ; topic index -> zp_src = topics + index * TOPIC_SIZE
        lda (zp_src),y
        sta tr_t
        ldy #DLG_TOPICS
        lda (dlg_ptr),y
        sta zp_src
        iny
        lda (dlg_ptr),y
        sta zp_src+1
        ldx tr_t
        beq +
-       lda zp_src
        clc
        adc #TOPIC_SIZE
        sta zp_src
        bcc ++
        inc zp_src+1
++      dex
        bne -
+       jsr topic_open
        bcs .answer
        ldy #TOPIC_ELSE         ; the find is missing: brush it off
        lda (zp_src),y
        sta txt_ptr
        iny
        lda (zp_src),y
        sta txt_ptr+1
        jsr asked_bit
        ora held,x
        sta held,x
        jsr .print
        jmp talk_header
.answer ldy #TOPIC_REVEAL       ; keep the reveal list; conv_lines doesn't touch zp_src, but be safe
        lda (zp_src),y
        sta tr_rev
        iny
        lda (zp_src),y
        sta tr_rev+1
        ldy #TOPIC_SAY
        lda (zp_src),y
        sta txt_ptr
        iny
        lda (zp_src),y
        sta txt_ptr+1
        lda #COL_LGREY
        sta bm_fg
        jsr conv_lines
        jsr asked_bit
        ora asked,x
        sta asked,x
        lda tr_bit              ; no longer held back
        eor #$ff
        and held,x
        sta held,x
        ldy #0                  ; keywords the answer reveals join the Known list
-       lda (tr_rev),y
        cmp #$ff
        beq .done
        jsr known_add
        iny
        bne -
.done   jsr talk_header
        jmp known_draw

.lines  lda (dlg_ptr),y
        sta txt_ptr
        iny
        lda (dlg_ptr),y
        sta txt_ptr+1
.print  lda #COL_LGREY
        sta bm_fg
        jmp conv_lines

; topic_open: C=1 if the topic at zp_src needs nothing or has a need that is met. Clobbers A, X, Y.
!zone topic_open
topic_open
        ldy #TOPIC_NEED
        lda (zp_src),y          ; no need at all (NEED_NONE is met)
        jsr need_met
        bcs .out
        ldy #TOPIC_NEED + 1
-       lda (zp_src),y
        cmp #NEED_NONE          ; no more needs
        beq .no
        jsr need_met
        bcs .out
        iny
        cpy #TOPIC_NEED + TOPIC_NEEDS
        bne -
.no     clc
.out    rts

; need_met: C=1 if the need with code A is met: NEED_NONE, a word on the Known list, or NEED_FLAG + a
; flag that is set. Clobbers A, X.
!zone need_met
need_met
        cmp #NEED_NONE
        beq .yes
        cmp #NEED_FLAG
        bcc known_has
        and #NEED_FLAG - 1
        jsr flag_bit
        and loc_flags,x
        beq .no
.yes    sec
        rts
.no     clc
        rts

; flag_set: set flag A. Clobbers A, X.
flag_set
        jsr flag_bit
        ora loc_flags,x
        sta loc_flags,x
        rts

; flag_bit: flag A -> X = its byte in loc_flags, A = its bit
flag_bit
        pha
        lsr
        lsr
        lsr
        sta tr_n
        pla
        and #7
        tax
        lda member_bit,x
        ldx tr_n
        rts

; asked_bit: X = byte of person/topic tr_t in 'asked' and 'held', A = tr_bit = its bit
asked_bit
        lda talk_person
        asl
        asl
        sta zp_tmp
        lda tr_t
        lsr
        lsr
        lsr
        clc
        adc zp_tmp
        tax
        lda tr_t
        and #7
        tay
        lda member_bit,y        ; (1 << n for n = 0..7)
        sta tr_bit
        rts

; known_add: keyword A joins the Known list unless already there (keeps Y)
!zone known_add
known_add
        ldx #0
-       cpx known_n
        beq +
        cmp known_ids,x
        beq .out
        inx
        bne -
+       cpx #KNOWN_MAX
        bcs .out
        sta known_ids,x
        inc known_n
.out    rts

; known_has: C=1 if keyword A is on the Known list. Clobbers X.
!zone known_has
known_has
        ldx #0
-       cpx known_n
        beq .no
        cmp known_ids,x
        beq .yes
        inx
        bne -
.no     clc
        rts
.yes    sec
        rts

!ifdef KNOWNTEST {
; knowntest_fill: test hook - 30 known keywords (ids cycling through the location's own)
knowntest_fill
        ldx #0
        ldy #SHARED_N
-       tya
        sta known_ids,x
        iny
        tya
        sec
        sbc #SHARED_N
        cmp loc_word_n
        bcc +
        ldy #SHARED_N
+       inx
        cpx #30
        bne -
        stx known_n
        rts
}

member_bit !byte 1, 2, 4, 8, 16, 32, 64, 128
tr_n    !byte 0
tr_t    !byte 0
tr_bit  !byte 0
met     !fill 8, 0
asked   !fill 8*4, 0            ; by cast index, a bit per topic: answered
held    !fill 8*4, 0            ; ... brushed off, not answered since
loc_flags !fill 8, 0            ; what the squad has done , a bit each: flags of 'set' lines, then a spot's 'done'
