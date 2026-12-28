; Nuclear Land - scenes: once its flag is set, a scene has people standing somewhere else and changes the map, in
; the town and in its rooms (places/<name>.txt 'scene' lines). The last one in the file whose flag is set is
; the one that is on. It begins when the conversation that set the flag is left (talk.asm talk_leave).

; scene_find: A = the scene whose time it is by now, $ff: none. Clobbers X.
!zone scene_find
scene_find
        ldx scene_n
.scene  dex
        bmi .none
        stx sc_i
        lda scene_after,x
        jsr need_met
        ldx sc_i
        bcc .scene
        txa
        rts
.none   lda #$ff
        rts

; place_refresh: the maps of the town and of the squad's room fresh from the location file, with everything
; done there and the scene that is on now, and the townspeople where they belong. For a dark screen: the
; caller draws it.
!zone place_refresh
place_refresh
        jsr scene_find
        sta scene_now
        lda cur_room
        pha
        lda #0
        jsr room_enter
        lda loc_map
        sta zp_src
        lda loc_map+1
        sta zp_src+1
        lda #<map_data
        sta zp_dst
        lda #>map_data
        sta zp_dst+1
        jsr map_unpack
        jsr room_changes
        pla
        beq +
        jsr room_enter
+       jmp people_init

; room_changes: the map of cur_room, fresh from the location file, gets what the squad has done there and what
; the scene changes
room_changes
        jsr spots_reapply       ; spots.asm
        ; fall through

; scene_cells: the scene's changes to the map of cur_room
!zone scene_cells
scene_cells
        ldx scene_now
        bmi .out
        lda scene_cells_lo,x
        sta spot_ptr
        lda scene_cells_hi,x
        sta spot_ptr+1
        ldy #0
.cell   lda (spot_ptr),y        ; room, x, y, tile ... $ff
        cmp #$ff
        beq .out
        tax
        iny
        lda (spot_ptr),y
        sta zp_tmp
        iny
        lda (spot_ptr),y
        sta zp_row
        iny
        lda (spot_ptr),y
        iny
        sty sc_i
        cpx cur_room
        bne +
        jsr cell_set
+       ldy sc_i
        bne .cell
.out    rts

; scene_people: everybody the scene wants somewhere else, and who isn't there yet, is there now and stays.
; (After people_init, and when a skill spot has set a flag: spots.asm.)
!zone scene_people
scene_people
        ldx #0
.who    cpx people_n
        bcs .out
        lda people_still,x      ; there already
        bne .next
        ldy scene_now
        bmi .out
        stx sc_i
        txa
        clc
        adc scene_first,y
        tay
        lda scene_x,y
        bmi .next               ; ($ff: where the map says)
        lda scene_need,y
        jsr need_met
        ldx sc_i
        bcc .next
        lda scene_x,y
        sta people_x,x
        sta people_fx,x
        lda scene_y,y
        sta people_y,x
        sta people_fy,x
        lda #0
        sta people_ox,x
        sta people_oy,x
        lda #1
        sta people_still,x
.next   inx
        bne .who
.out    rts

scene_first !byte 0, LOC_PEOPLE, 2*LOC_PEOPLE, 3*LOC_PEOPLE     ; of each scene, in scene_x, _y and _need
scene_now   !byte $ff           ; the scene that is on, $ff: none
sc_i        !byte 0
