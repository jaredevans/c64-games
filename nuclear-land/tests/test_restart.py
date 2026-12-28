"""F1 on the ending screen starts a new game.

The ending screen says so on its last row. The run plays the story to its end: down to Voss, who comes along, up
again to the mayor, who confesses. F1 is pressed there (END_KEY), and the game starts over.

Before that it goes to another location and back (an exit added for this test), so there is
something stored about two places, which the new game must not remember.

The strong check: a breakpoint at boot_done (the end of start-up, just before the interrupts go on)
is hit on the first boot and again after the restart, and the two memory images must agree: zero
page, the whole program with its data, the location (map included, so the gate, the hatch, the grate and
the bolted door are shut again), both screens, the character set and colour RAM. Only scratch and test-bookkeeping variables may
differ (ALLOWED below); a game variable that keeps its value into the new game fails this test.
After the restart the squad walks to the mayor, who is his old self."""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
sys.path.insert(0, str(Path(__file__).resolve().parent.parent / 'tools'))
import vice  # noqa: E402
import make_place  # noqa: E402
from test_confront import know  # noqa: E402

# may differ between the first boot and the restart: scratch the next use rewrites, the talking
# screen's working state (reset on entering a conversation), the talk file cache (kept on purpose:
# TALK_BUF still holds that person's file, the REU still holds its files) and test bookkeeping
ALLOWED = {
    'zp_src', 'zp_dst', 'zp_col', 'zp_tmp', 'zp_row', 'view_page', 'view_colhi', 'view_cx', 'view_cy',
    'view_row', 'view_end', 'script_ptr', 'script_left', 'pp_i', 'pp_dir', 'pp_dx', 'pp_hi', 'pp_msb',
    'pp_bit', 'dlg_ptr', 'bm_ptr', 'bm_cptr', 'bm_src', 'txt_ptr', 'bm_col', 'bm_row', 'bm_fg', 'conv_n',
    'tr_rev', 'kb_row0', 'kb_row1', 'kb_row2', 'kb_row3', 'kb_row4', 'kb_row5', 'kb_row6', 'kb_row7',
    'nt_code', 'nt_dir', 'cs_code', 'cs_col', 'sp_i', 'sp_old', 'sp_y', 'sp_cast', 'ex_left', 'ex_pass', 'ex_i', 'ex_dx', 'ex_sets', 'ex_set', 'ex_low', 'ex_line', 'msg_mark_from', 'talk_wants', 'talk_says', 'txt_wants_key', 'tv_hi', 'kw_local', 'tr_n', 'tr_t', 'tr_bit', 'tr_key', 'tr_keys', 'sc_i', 'end_n', 'end_say', 'end_blank',
    'kd_col', 'kd_i', 'kd_w', 'kd_row', 'kd_len', 'kd_s', 'conv_buf', 'conv_i', 'conv_redraws', 'conv_batch',
    'conv_dirty', 'conv_j', 'conv_col', 'conv_text', 'eye_n', 'eye_i', 'talk_spren', 'spr_save',
    'spr_save_col', 'spr_save_mc', 'talk_person', 'input_len', 'input_buf',
    'talk_loaded', 'talk_cached', 'face_cached', 'talk_slot_n', 'reu_bank', 'conf_mode', 'conf_at', 'conf_n', 'conf_y', 'conf_i', 'conf_left', 'conf_word', 'conf_list', 'talk_disk_loads', 'dl_to', 'dl_err', 'reu_c64', 'reu_off', 'reu_len', 'reu_probe',
    'ts_pos', 'ts_wait', 'tod_snap', 'restarted',
    # set before use in every step or frame: the camera being built, the decoded direction, the
    # glide pixel, the sprite-enable shadow, the raster chain's per-frame values; and the file name
    # talk_load last asked for
    'bcam_x', 'bcam_y', 'cur_dir', 'glide_p', 'spr_enable', 'map_k', 'map_d011', 'map_d016', 'hud_d011',
    'disk_name', 'disk_name_len', 'place_loads',
    # the 18 rows for a room: unpacked again on entering one
    'map_below', 'mu_tile', 'mu_ground', 'ways_taken', 'way_i', 'hear_i',
}
WAIT = 10.0
TOWN = make_place.load('cinderhill')
KNOWS = ('KNOCK', 'TAPPED', 'DRUMS', 'LEDGER')


def owner(labels, a):
    """The variable (lower-case label at or below address a) a byte belongs to."""
    best = None
    for name, v in labels.items():
        if name[:1].islower() and '.' not in name and v <= a and (best is None or v > best[1]):
            best = (name, v)
    return best[0] if best else f'${a:04x}'


def main():
    prg = vice.build({'AUTOWALK': 41, 'TYPESCRIPT': 35, 'KNOW_HATCH': 1, 'END_KEY': 133, **know(TOWN, *KNOWS)}, extra_places=('testroad',),
                     extra_meta={'cinderhill': ('exit 31 24 31 24 testroad 29 18',),
                                 'testroad': ('exit 28 18 28 18 cinderhill 32 24',)})
    lab = vice.labels(prg)
    top = lab['PROG_END']
    regions = [(0x02, 0x4e), (0x0801, top - 0x0801), (lab['state_cur'], lab['STATE_END'] - lab['state_cur']), (0x5800, 0xa200 - 0x5800), (0xc000, 0x1000), (0xd800, 1000)]
    hits, later = vice.break_reads(prg, lab['boot_done'], 2, regions, after=[
        (WAIT, lab['leader_x'], 2), (WAIT, lab['game_over'], 1), (WAIT, lab['game_mode'], 1),
        (WAIT, lab['restarted'], 1), (WAIT, lab['known_n'], 1), (WAIT, lab['place_loads'], 1),
        (WAIT, lab['talk_person'], 1), (WAIT, lab['talk_slot_n'], 1), (WAIT, lab['conf_mode'], 1), (WAIT, lab['scene_now'], 1)])
    first, again = hits
    bad = {}
    for (base, _), a, b in zip(regions, first, again):
        colour = base == 0xd800
        for i, (x, y) in enumerate(zip(a, b)):
            differ = (x & 15) != (y & 15) if colour else x != y     # (colour RAM: low nibble only)
            if differ:
                name = owner(lab, base + i) if base < 0xc000 else f'${base + i:04x}'
                if name not in ALLOWED:
                    bad.setdefault(name, []).append(base + i)
    vice.check(not bad, 'the new game starts exactly as the first did: ' +
               (', '.join(f'{n} ({len(v)} bytes from ${v[0]:04x})' for n, v in sorted(bad.items())) or 'no differences'))
    loads = later[5][0]
    vice.check(loads == 4, f'the squad went to the road and back before the ending ({loads} places loaded)')
    (lx, ly), over, mode, rs, kn = (later[0][0], later[0][1]), later[1][0], later[2][0], later[3][0], later[4][0]
    who, slot, conf, scene = (r[0] for r in later[6:10])
    vice.check(rs == 1 and over == 0 and mode == 1, f'restarted (flag {rs}), no ending, walked on and talking (mode {mode})')
    vice.check((lx, ly) == (31, 41) and kn == 4 + 1 + len(KNOWS), f'the squad walks in the new game: leader ({lx},{ly}), {kn} known (4 + HATCH and {" ".join(KNOWS)} seeded)')
    vice.check((who, slot, conf, scene) == (6, 6, 0, 255), f'to the mayor, who is his old self (cast {who}, file {slot}), and nobody is gathered')


if __name__ == '__main__':
    main()
