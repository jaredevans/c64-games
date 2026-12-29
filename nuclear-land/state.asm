; Nuclear Land - what the squad has found out and done, per location
;
; state_cur is the location the squad is in; state_store keeps one copy per place number. Leaving a
; location saves it, coming back restores it (place.asm place_enter), and map changes are made again from
; the done flags. Word ids below SHARED_N mean the same everywhere, so those the squad knows go along (shared_known).
; save.asm writes all of it to the disk.
; Health, the leader and Maren's rest belong to the squad, not to a place.

PLACES_MAX = 8
KNOWN_MAX  = 64                 ; SHARED_N + 48 of a location's own: always enough
STATE_SIZE = 160
!if 2 + KNOWN_MAX + 8 + 8*4 + 8*4 + 8 > STATE_SIZE {
        !error "STATE_SIZE is too small"
}

; state_cur, on a page border, then the save file's block with state_store in it: main.asm places them after the program
visited   = state_cur           ; 1: the squad has been here
known_n   = visited + 1         ; the Known list
known_ids = known_n + 1         ; ... word ids, oldest first
met       = known_ids + KNOWN_MAX       ; by cast index: talked to
asked     = met + 8             ; by cast index, 4 bytes, a bit per topic: answered
held      = asked + 8*4         ; ... brushed off, not answered since
loc_flags = held + 8*4          ; a bit each: flags of 'set' lines, then a spot's 'done'

; state_clear_all: a new game
!zone state_clear_all
state_clear_all
        lda #<state_cur
        sta zp_dst
        lda #>state_cur
        sta zp_dst+1
        ldx #>(STATE_END - state_cur)
        lda #0
        tay
-       sta (zp_dst),y
        iny
        bne -
        inc zp_dst+1
        dex
        bne -
        ldx #SHARED_N-1
-       sta shared_known,x
        dex
        bpl -
        lda #$ff
        sta state_place
        rts

; state_save: the squad leaves state_place (nothing to do before the first location)
!zone state_save
state_save
        ldx state_place
        bmi .out
        jsr state_ptr
        ldy #STATE_SIZE-1
-       lda state_cur,y
        sta (zp_dst),y
        dey
        cpy #$ff
        bne -
        ldx #0                  ; the shared words it knows
-       cpx known_n
        beq .out
        ldy known_ids,x
        cpy #SHARED_N
        bcs +
        lda #1
        sta shared_known,y
+       inx
        bne -
.out    rts

; state_load: the squad arrives in place A, whose file is loaded: what it did there before, or, the first
; time, the words it has heard; and the shared words found elsewhere
!zone state_load
state_load
        sta state_place
        tax
        jsr state_ptr
        ldy #STATE_SIZE-1
-       lda (zp_dst),y
        sta state_cur,y
        dey
        cpy #$ff
        bne -
        lda visited
        bne +
        inc visited
        ldy #0
-       cpy loc_known_n
        beq +
        lda loc_known,y
        jsr known_add           ; (keeps Y)
        iny
        bne -
+       ldy #0
-       lda shared_known,y
        beq +
        tya
        jsr known_add
+       iny
        cpy #SHARED_N
        bne -
        rts

; state_ptr: zp_dst = place X's copy. Clobbers A.
state_ptr
        lda state_lo,x
        sta zp_dst
        lda state_hi,x
        sta zp_dst+1
        rts

state_lo !for i, 0, PLACES_MAX-1 { !byte <(state_store + i * STATE_SIZE) }
state_hi !for i, 0, PLACES_MAX-1 { !byte >(state_store + i * STATE_SIZE) }
state_place  !byte $ff          ; the place state_cur belongs to ($ff: none yet)
