; Nuclear Land - conversation rules: keyword matching, answers that need a find, the Known list
;
; Matching: a typed word hits a keyword if they are equal, or if both have 4+ letters and their
; first 4 agree (tools/make_dialogue.py stores each keyword as its first 4 letters + its length).
; A topic can have versions with a condition ('after'), which come first: the first that applies counts.
; An answer can set a flag. A topic either answers at once or needs a find: up to three needs codes, any one of them met is
; enough. Until then the person brushes the question off and is "holding something back" (held bit),
; until it is asked again and answered (asked bit). Answers reveal keywords, which join the squad's
; Known list once.
;
; The squad speaks up as well: a topic can have an aside (after the answer) and a hint (after the
; brush-off), both a member and what they have to say. talk_wants is the member who wants to speak, until
; they do or the next question is asked; talk_lead lets them.

; talk_meet: on entering - this person has been met
talk_meet
        ldx talk_person
        lda #1
        sta met,x
        lda #NOBODY
        sta talk_wants
        rts

; talk_greet: the first of the person's greetings that applies
!zone talk_greet
talk_greet
        ldy #DLG_GREET
        jsr dlg_ptr_src
.next   ldy #0
        jsr applies
        bcs .this               ; (the last one always does)
        lda zp_src
        adc #GREET_SIZE
        sta zp_src
        bcc .next
        inc zp_src+1
        bne .next
.this   ldy #2
        lda (zp_src),y
        sta txt_ptr
        iny
        lda (zp_src),y
        sta txt_ptr+1
        lda #COL_LGREY
        sta bm_fg
        jmp conv_lines

; dlg_ptr_src: zp_src = the word at (dlg_ptr) + Y
dlg_ptr_src
        lda (dlg_ptr),y
        sta zp_src
        iny
        lda (dlg_ptr),y
        sta zp_src+1
        rts

; applies: C=1 if the condition at (zp_src) + Y does: two needs codes, none at all or one of them met.
; Clobbers A, X, Y.
!zone applies
applies
        lda (zp_src),y          ; (NEED_NONE is met)
        jsr need_met
        bcs .out
        iny
        lda (zp_src),y
        cmp #NEED_NONE          ; but no second need is not a need met
        beq .no
        jmp need_met
.no     clc
.out    rts

; talk_ask: answer the word in input_buf/input_len: the first topic with that keyword that applies
!zone talk_ask
talk_ask
        lda #NOBODY
        sta talk_wants
        lda conf_mode
        beq +
        jmp conf_ask            ; confront.asm
+
        ldy #DLG_KEYS
        lda (dlg_ptr),y
        sta tr_key
        iny
        lda (dlg_ptr),y
        sta tr_key+1
        ldy #DLG_NKEYS
        lda (dlg_ptr),y
        sta tr_keys
.find   jsr key_find
        bcs +
        ldy #DLG_UNKNOWN        ; no topic: "never heard of it"
        jmp .lines
+       ldy #DLG_TOPICS         ; zp_src = topics + index * TOPIC_SIZE
        jsr dlg_ptr_src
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
+       ldy #TOPIC_AFTER        ; a version for later? The next one with this keyword, then
        jsr applies
        bcc .find
        jsr topic_open
        bcs .answer
        ldy #TOPIC_HINT
        jsr talk_offer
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
.answer ldy #TOPIC_SET
        lda (zp_src),y
        cmp #$ff
        beq +
        jsr flag_set
+       ldy #TOPIC_ASIDE
        jsr talk_offer
        ldy #TOPIC_REVEAL       ; keep the reveal list; conv_lines doesn't touch zp_src, but be safe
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
-       lda tr_bit              ; no longer held back, nor are the versions behind this one
        eor #$ff
        and held,x
        sta held,x
        jsr key_find
        bcc +
        jsr asked_bit
        jmp -
+       jsr known_learn         ; keywords the answer reveals join the Known list
        jsr talk_header
        jmp known_draw

.lines  lda (dlg_ptr),y
        sta txt_ptr
        iny
        lda (dlg_ptr),y
        sta txt_ptr+1
.print  lda #COL_LGREY
        sta bm_fg
        jmp conv_lines

; key_find: the next keyword from tr_key on (tr_keys are left) that the typed word hits. C=1: tr_t = its topic.
; Clobbers A, X, Y, zp_src.
!zone key_find
key_find
        lda tr_keys
        bne +
        clc
        rts
+       dec tr_keys
        lda tr_key
        sta zp_src
        clc
        adc #KEY_SIZE
        sta tr_key
        lda tr_key+1
        sta zp_src+1
        adc #0
        sta tr_key+1
        ldy #4                  ; keyword length
        lda input_len
        cmp #4
        bcc .short
        lda (zp_src),y          ; typed 4+: the keyword must be 4+ too, first 4 letters agree
        cmp #4
        bcc key_find
        ldy #3
        bne .cmp
.short  lda (zp_src),y          ; typed 1-3: same length, all letters agree
        cmp input_len
        bne key_find
        ldy input_len
        dey
.cmp    lda input_buf,y
        cmp (zp_src),y
        bne key_find
        dey
        bpl .cmp
        ldy #5
        lda (zp_src),y
        sta tr_t
        sec
        rts

; known_learn: the word ids at tr_rev, up to $ff, join the Known list. Clobbers A, X, Y.
!zone known_learn
known_learn
        ldy #0
-       lda (tr_rev),y
        cmp #$ff
        beq .out
        jsr known_add
        iny
        bne -
.out    rts

; talk_offer: the aside or hint at (zp_src) + Y, if there is one: its member wants to speak, unless they
; are sick. Clobbers A, X, Y, txt_ptr.
!zone talk_offer
talk_offer
        lda (zp_src),y
        sta txt_ptr
        iny
        lda (zp_src),y
        beq .out
        sta txt_ptr+1
        ldy #0
        lda (txt_ptr),y
        tax
        lda squad_hp,x
        beq .out
        stx talk_wants
        lda txt_ptr             ; what they'll say
        sta talk_says
        lda txt_ptr+1
        sta talk_says+1
.out    rts

; talk_lead: 1-4 while talking: member A leads from now on, and speaks if it is them who wants to
!zone talk_lead
talk_lead
        tax
        lda squad_hp,x
        bne .ok
        txa                     ; too sick: nothing else changes
        jsr thint_name
        lda #<msg_too_sick_lead
        ldx #>msg_too_sick_lead
        jmp text_put
.ok     stx leader
        lda member_col,x        ; the squad's sprite is one of the eyes at the moment: its colour comes
        sta spr_save_col        ; back in the town (talk.asm eyes_restore)
        lda #0
        sta ex_turn
        jsr talk_leads
        lda leader
        cmp talk_wants
        bne .quiet
        lda #NOBODY
        sta talk_wants
        lda talk_says           ; past the member's number: the lines, then the words they teach
        clc
        adc #1
        sta txt_ptr
        lda talk_says+1
        adc #0
        sta txt_ptr+1
        lda #COL_LGREEN
        sta bm_fg
        jsr conv_begin
        jsr conv_lines
        lda txt_ptr
        sta tr_rev
        lda txt_ptr+1
        sta tr_rev+1
        jsr conv_end
        jsr known_learn
        jsr known_draw
.quiet  jmp talk_thint

NOBODY     = $ff
talk_wants !byte NOBODY
talk_says  !word 0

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
tr_key  !word 0                 ; where key_find goes on
tr_keys !byte 0                 ; ... and how many are left
