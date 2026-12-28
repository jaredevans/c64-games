; Nuclear Land - a location in memory: the file "PLACE <n>" (tools/make_place.py builds it, place.asm
; loads it to LOC_BASE): this header with its fixed-size tables, then the texts, lists, local words and
; packed maps the header points to, at most to LOC_END. The maps are unpacked to map_data and map_below
; (hw.inc, room.asm).
; The engine and the place files share this list of addresses.

LOC_VERSION   = 4
LOC_ROOMS     = 8               ; rooms, of 18 x 40 cells each
LOC_WAYS      = 24              ; steps from one to another
LOC_AREAS     = 16              ; named areas for the status line
LOC_PEOPLE    = 7               ; townspeople with a sprite
LOC_CAST      = 8               ; everyone who can be talked to
LOC_EXITS     = 8
LOC_SPOTS     = 16              ; skill spots
LOC_PROOFS    = 8
LOC_FINDS     = 16
LOC_LOOKS     = 16
LOC_KINDTILES = 64
LOC_SETS      = 48              ; looks and kinds: a line for each member
LOC_HEARS     = 24              ; zones with something to hear
LOC_SCENES    = 4               ; people and tiles that change with the story
LOC_KNOWN     = 16              ; words known on arrival

loc_magic     = LOC_HDR                         ; 'N', 'L'
loc_version   = loc_magic + 2                   ; LOC_VERSION
loc_place     = loc_version + 1                 ; this file's place number
loc_words     = loc_place + 1                   ; -> local words (ids 16 and up), KW_LEN bytes each
loc_word_n    = loc_words + 2
loc_title_len = loc_word_n + 1
loc_title     = loc_title_len + 1               ; 10 screen codes
loc_arrive    = loc_title + 10                  ; -> message on arriving
loc_map       = loc_arrive + 2                  ; -> the packed map of the town
loc_known_n   = loc_map + 2                   ; the words the squad knows on arriving for the first time
loc_known     = loc_known_n + 1

; the map
map_start_x   = loc_known + LOC_KNOWN
map_start_y   = map_start_x + 1
place_last    = map_start_y + 1                  ; index of the last area (it covers everything)
place_x0      = place_last + 1
place_y0      = place_x0 + LOC_AREAS
place_x1      = place_y0 + LOC_AREAS
place_y1      = place_x1 + LOC_AREAS
place_name_lo = place_y1 + LOC_AREAS            ; -> 14 screen codes
place_name_hi = place_name_lo + LOC_AREAS

; rooms, numbered from 1 (index 0 is room 1), and ways: a step onto cell (way_x, way_y) of way_from leads to
; (way_tx, way_ty) of way_to. 0 is the town. Rows in a room count from MAP_H.
room_n        = place_name_hi + LOC_AREAS
room_map_lo   = room_n + 1                      ; -> packed map
room_map_hi   = room_map_lo + LOC_ROOMS
room_name_lo  = room_map_hi + LOC_ROOMS         ; -> 14 screen codes
room_name_hi  = room_name_lo + LOC_ROOMS
way_n         = room_name_hi + LOC_ROOMS
way_from      = way_n + 1
way_x         = way_from + LOC_WAYS
way_y         = way_x + LOC_WAYS
way_to        = way_y + LOC_WAYS
way_tx        = way_to + LOC_WAYS
way_ty        = way_tx + LOC_WAYS
way_say_lo    = way_ty + LOC_WAYS               ; -> message
way_say_hi    = way_say_lo + LOC_WAYS

; townspeople
people_n      = way_say_hi + LOC_WAYS
people_x0     = people_n + 1
people_y0     = people_x0 + LOC_PEOPLE
people_col    = people_y0 + LOC_PEOPLE
people_ptr    = people_col + LOC_PEOPLE
people_cast   = people_ptr + LOC_PEOPLE         ; their cast index
people_bx0    = people_cast + LOC_PEOPLE        ; wander box; $ff: stands still
people_by0    = people_bx0 + LOC_PEOPLE
people_bx1    = people_by0 + LOC_PEOPLE
people_by1    = people_bx1 + LOC_PEOPLE

; the cast
cast_n        = people_by1 + LOC_PEOPLE
cast_letter   = cast_n + 1                      ; of their talk file
cast_talk     = cast_letter + LOC_CAST          ; 1 if they have one
cast_tile0    = cast_talk + LOC_CAST            ; someone drawn on the map: their tiles (0: a sprite)
cast_tile1    = cast_tile0 + LOC_CAST
cast_name_lo  = cast_tile1 + LOC_CAST           ; -> 0-terminated name
cast_name_hi  = cast_name_lo + LOC_CAST

; ways out: a step into the rectangle leads to cell (exit_ax, exit_ay) of place exit_place
exit_n        = cast_name_hi + LOC_CAST
exit_x0       = exit_n + 1
exit_y0       = exit_x0 + LOC_EXITS
exit_x1       = exit_y0 + LOC_EXITS
exit_y1       = exit_x1 + LOC_EXITS
exit_place    = exit_y1 + LOC_EXITS
exit_ax       = exit_place + LOC_EXITS
exit_ay       = exit_ax + LOC_EXITS

; skill spots (spots.asm)
spot_n        = exit_ay + LOC_EXITS
spot_member   = spot_n + 1                      ; who leads, $ff: anyone
spot_how      = spot_member + LOC_SPOTS         ; SPOT_PERSON, SPOT_BESIDE or SPOT_ON
spot_what0    = spot_how + LOC_SPOTS            ; a cast index, or up to three tiles ($ff: none)
spot_what1    = spot_what0 + LOC_SPOTS
spot_what2    = spot_what1 + LOC_SPOTS
spot_need0    = spot_what2 + LOC_SPOTS          ; needs codes (talkrules.asm need_met)
spot_need1    = spot_need0 + LOC_SPOTS
spot_need2    = spot_need1 + LOC_SPOTS
spot_once     = spot_need2 + LOC_SPOTS          ; 1: no spot any more once done
spot_done     = spot_once + LOC_SPOTS           ; the flag that says it's done
spot_learn    = spot_done + LOC_SPOTS           ; a word id, $ff: none
spot_set      = spot_learn + LOC_SPOTS          ; a flag, $ff: none
spot_cells_lo = spot_set + LOC_SPOTS            ; -> map changes: x, y, tile ... $ff
spot_cells_hi = spot_cells_lo + LOC_SPOTS
spot_room     = spot_cells_hi + LOC_SPOTS       ; the room those are in
spot_say_lo   = spot_room + LOC_SPOTS           ; -> message
spot_say_hi   = spot_say_lo + LOC_SPOTS
spot_again_lo = spot_say_hi + LOC_SPOTS         ; -> ... when it's done already
spot_again_hi = spot_again_lo + LOC_SPOTS
spot_else_lo  = spot_again_hi + LOC_SPOTS       ; -> ... while its needs aren't met (hi = 0: nothing)
spot_else_hi  = spot_else_lo + LOC_SPOTS
SPOT_PERSON   = 0
SPOT_BESIDE   = 1
SPOT_ON       = 2

; what U finds and what the squad says about things (examine.asm)
find_n        = spot_else_hi + LOC_SPOTS
find_room     = find_n + 1
find_x        = find_room + LOC_FINDS
find_y        = find_x + LOC_FINDS
find_by       = find_y + LOC_FINDS              ; whose find it is, $ff: anyone's
find_word     = find_by + LOC_FINDS             ; the word it teaches: known = found
find_say_lo   = find_word + LOC_FINDS           ; -> line
find_say_hi   = find_say_lo + LOC_FINDS
find_again_lo = find_say_hi + LOC_FINDS         ; -> ... once found
find_again_hi = find_again_lo + LOC_FINDS
look_n        = find_again_hi + LOC_FINDS       ; one particular cell
look_room     = look_n + 1
look_x        = look_room + LOC_LOOKS
look_y        = look_x + LOC_LOOKS
look_set      = look_y + LOC_LOOKS
kind_n        = look_set + LOC_LOOKS            ; every tile of a kind
kind_tile     = kind_n + 1
kind_set      = kind_tile + LOC_KINDTILES
set_say_lo    = kind_set + LOC_KINDTILES        ; set * 4 + member -> line
set_say_hi    = set_say_lo + LOC_SETS*4

; what there is to hear (room.asm hear_check): a line on entering a rectangle
hear_n        = set_say_hi + LOC_SETS*4
hear_room     = hear_n + 1
hear_x0       = hear_room + LOC_HEARS
hear_y0       = hear_x0 + LOC_HEARS
hear_x1       = hear_y0 + LOC_HEARS
hear_y1       = hear_x1 + LOC_HEARS
hear_until    = hear_y1 + LOC_HEARS             ; needs code: silent once it is met ($ff: never)
hear_after0   = hear_until + LOC_HEARS          ; needs codes: silent until one of them is met ($ff: no such condition)
hear_after1   = hear_after0 + LOC_HEARS
hear_done     = hear_after1 + LOC_HEARS         ; the flag that says it has been heard ($ff: every time)
hear_say_lo   = hear_done + LOC_HEARS           ; -> message
hear_say_hi   = hear_say_lo + LOC_HEARS

; scenes (scene.asm)
scene_n       = hear_say_hi + LOC_HEARS
scene_after   = scene_n + 1                     ; needs code: from when on
scene_x       = scene_after + LOC_SCENES        ; LOC_PEOPLE for each scene: where they stand, $ff: as on the map
scene_y       = scene_x + LOC_SCENES*LOC_PEOPLE
scene_need    = scene_y + LOC_SCENES*LOC_PEOPLE ; needs code: they come only once it is met
scene_cells_lo = scene_need + LOC_SCENES*LOC_PEOPLE     ; -> map changes: room, x, y, tile ... $ff
scene_cells_hi = scene_cells_lo + LOC_SCENES
scene_say_lo  = scene_cells_hi + LOC_SCENES     ; -> message when it begins
scene_say_hi  = scene_say_lo + LOC_SCENES

; the confrontation (confront.asm)
face_cast     = scene_say_hi + LOC_SCENES       ; whose, $ff: none here
face_after    = face_cast + 1                   ; needs code: from when on
face_until    = face_after + 1                  ; the flag the confession sets
face_done     = face_until + 1                  ; the first of its own flags: begun, then one per denial

; the ending: leaving end_cast after they answered topic end_topic
end_cast      = face_done + 1                   ; $ff: none here
end_topic     = end_cast + 1
end_need      = end_topic + 1                   ; proofs for the good one
end_proof_n   = end_need + 1
end_proof     = end_proof_n + 1                 ; word ids
end_good      = end_proof + LOC_PROOFS          ; -> text rows, 0-terminated, $ff after the last
end_open      = end_good + 2

loc_data      = end_open + 2                    ; texts, lists, words
