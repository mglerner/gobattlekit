#!/usr/bin/env python
"""Write the golden files for BattleCore's reader of pogodives.com's dives.

    ../gopvpsim/.venv/bin/python tools/golden/generate_dive_goldens.py

Two oracles, which must agree: gopvpsim's Python reader (scripts/meta_export.py)
and the site's own JavaScript engine (scripts/meta_report_engine.js), run under
node by dive_oracle.js. gopvpsim is only read, and nothing is fetched.

Written to Goldens/dives/:

    *.pgdx            published CORE files, copied unchanged
    manifest.json     the published manifest, cut to a few species
    provenance.json   the gopvpsim commit and the hash of the whole manifest
    decoded.json      what each file decodes to
    comparisons.json  win / tie / loss counts and differences between copies
    selection.json    which file the site opens for each species and moveset
    refusals.json     small made-up files, most of them broken, and what each
                      oracle says about them

    --gopvpsim PATH   default: ../gopvpsim beside this repo
"""
import argparse
import base64
import hashlib
import json
import os
import pathlib
import struct
import subprocess
import sys
import zlib

sys.dont_write_bytecode = True  # leave no .pyc files in gopvpsim
os.environ['GOPVPSIM_PIN_DATA_CACHE'] = '1'  # a stale cache is not refetched

HERE = pathlib.Path(__file__).resolve().parent
REPO = HERE.parents[1]
GOLDENS = (REPO / 'native' / 'Packages' / 'BattleCore' / 'Tests'
           / 'BattleCoreTests' / 'Goldens' / 'dives')

parser = argparse.ArgumentParser()
parser.add_argument('--gopvpsim', type=pathlib.Path,
                    default=REPO.parent / 'gopvpsim')
SIM = parser.parse_args().gopvpsim.resolve()
EXPORT = SIM / 'userdata' / 'meta_export'
sys.path[:0] = [str(SIM / 'src'), str(SIM / 'scripts')]

import numpy as np  # noqa: E402
import meta_export  # noqa: E402

# (slug, moveset, variant). Great, Ultra, shadow, cup, best buddy, and the
# species that exists only in gopvpsim.
FIXTURES = [('Azumarill_great', 0, 'default'),
            ('Azumarill_great', 0, 'l51'),
            ('Talonflame_ultra_shadow', 0, 'default'),
            ('Hydreigon_great_euic2027_shadow', 1, 'default'),
            ('Minior_Core_only_great', 0, 'default')]
MANIFEST_SPECIES = ['Azumarill', 'Talonflame', 'Hydreigon', 'Minior (Core)',
                    'Minior (Core only)', 'Aegislash (Shield)']
COPIES = [[0, 11, 15], [15, 15, 15], [4, 15, 13], [2, 14, 7], [12, 1, 3],
          [0, 15, 15]]
ROW_STEP = 7  # outcome rows hashed: every 7th spread, so every bit position


def write(name, payload):
    text = json.dumps(payload, separators=(',', ':'), ensure_ascii=True,
                      allow_nan=False)
    (GOLDENS / name).write_text(text + '\n', encoding='ascii')
    print(f'{name}: {len(text) + 1} bytes')


# -- decoded files ------------------------------------------------------------

def rows_by_ivs(core):
    sp = core['spreads']
    return {(int(a), int(d), int(h)): i for i, (a, d, h) in
            enumerate(zip(sp['atk_iv'], sp['def_iv'], sp['hp_iv']))}


def spread_bytes(core, row):
    sp = core['spreads']
    return struct.pack('<BHHdddH', *(sp[c][row].item() for c in (
        'level_x2', 'cp', 'hp', 'atk', 'def', 'raw_atk', 'sp_rank')))


def decoded(core):
    """Hashes over the spreads in ascending (attack, defense, stamina) order."""
    h, rows = core['header'], rows_by_ivs(core)
    spreads, outcomes = hashlib.sha256(), hashlib.sha256()
    ordered = sorted(rows)
    for ivs in ordered:
        spreads.update(spread_bytes(core, rows[ivs]))
    for mode in h['modes']:
        for ivs in ordered[::ROW_STEP]:
            outcomes.update(
                core['outcome'][mode['index'], :, :, rows[ivs]].tobytes())
    return {
        'league': h['league'], 'cup': h['cup'], 'species': h['species'],
        'shadow': h['shadow'], 'form_change': h['focal']['form_change'],
        'moveset_index': h['moveset']['index'],
        'moveset_label': h['moveset']['label'],
        'variant': h['level_cap']['variant'],
        'default_play': h['default_policy'],
        'modes': [[m['policy'], m['opp_iv_setting'], m['focal_baits']]
                  for m in h['modes']],
        'scenarios': [s['label'] for s in h['scenarios']],
        'rank_one': h['references'][0]['ivs'],
        'n_spreads': h['n_spreads'],
        'opponents': [{k: o[k] for k in ('name', 'species', 'shadow',
                                         'form_change', 'moveset',
                                         'by_iv_setting')}
                      for o in h['opponents']],
        'row_step': ROW_STEP,
        'spreads_sha256': spreads.hexdigest(),
        'outcomes_sha256': outcomes.hexdigest()}


def python_record(core, ivs, play):
    row = rows_by_ivs(core)[tuple(ivs)]
    return {m['name']: [int((core['outcome'][m['index'], :, :, row] == k).sum())
                        for k in (2, 1, 0)]
            for m in core['header']['modes'] if m['policy'] == play}


def python_changes(a, b, q):
    """The changed cells of a comparison, without the other settings."""
    def cells(core, ivs):
        h, row = core['header'], rows_by_ivs(core)[tuple(ivs)]
        mode = next(m['index'] for m in h['modes'] if m['name'] == q['mode'])
        return {(name, s['label']):
                int(core['outcome'][mode, o, s['index'], row])
                for o, name in enumerate(h['opponent_names'])
                for s in h['scenarios']}
    x, y = cells(a, q['a']['ivs']), cells(b, q['b']['ivs'])
    return {k: (x[k], y[k]) for k in x if k in y and x[k] != y[k]}


# -- made-up files ------------------------------------------------------------

def small_parts():
    """Five spreads (so rows need padding), two opponents, two scenarios."""
    rng = np.random.default_rng(1)
    n, n_opp, n_scen, n_modes = 5, 2, 2, 2
    scores = rng.integers(400, 601, (n_modes, n_opp, n_scen, n))
    scores[0, 0, 0] = [500, 600, 400, 500, 501]
    planes = np.stack([scores > 500, scores >= 500]).transpose(2, 3, 0, 1, 4)
    columns = {'atk_iv': [3, 0, 1, 15, 2], 'def_iv': [1, 15, 9, 15, 4],
               'hp_iv': [0, 15, 4, 15, 7], 'level_x2': [40, 41, 42, 37, 43],
               'cp': [1500, 1499, 1498, 1490, 1480],
               'hp': [120, 125, 121, 119, 118],
               'atk': [110.5, 108.25, 109.0, 115.0, 111.0],
               'def': [130.5, 140.25, 133.0, 129.0, 128.0],
               'raw_atk': [110.5, 108.25, 109.0, 115.0, 111.0],
               'sp_rank': [3, 1, 2, 4, 5]}
    sections = [[f'spread.{name}', dtype, [n],
                 np.array(columns[name], meta_export.DTYPES[dtype]).tobytes()]
                for name, dtype in meta_export.SPREAD_COLUMNS]
    sections.append(['outcomes', 'bits', list(planes.shape),
                     np.packbits(planes, axis=-1).tobytes()])
    refs = np.full((2, n_modes, n_opp, n_scen), -1, '<i2')
    refs[0] = scores[..., 1]
    sections.append(['ref_scores', 'i16', list(refs.shape), refs.tobytes()])

    def opponent(i, name):
        spread = {'ivs': [0, 15, 15], 'level': 20.0, 'cp': 1500, 'hp': 120,
                  'raw_atk': 100.0, 'atk': 100.0, 'def': 100.0}
        return {'index': i, 'name': name, 'species': name, 'shadow': False,
                'variant': None, 'form_change': False,
                'moveset': ['TACKLE', ['SLAM']],
                'by_iv_setting': {'pvpoke': spread, 'rank1': spread}}
    header = {
        'format': 'pgdx-core', 'version': 2, 'kind': 'core',
        'slug': 'Testmon_great', 'league': 'great', 'cp_cap': 1500,
        'cup': None, 'species': 'Testmon', 'shadow': False,
        'focal': {'form_change': False,
                  'base_stats': {'atk': 100, 'def': 100, 'hp': 100}},
        'moveset': {'index': 0, 'label': 'TACKLE / SLAM'},
        'level_cap': {'variant': 'default', 'max_level': None},
        'stamps': {'engine_hash': 'e', 'gamemaster_hash': 'g', 'source': 's'},
        'n_spreads': n, 'n_opponents': n_opp, 'n_scenarios': n_scen,
        'n_modes': n_modes,
        'scenarios': [{'index': i, 'focal_shields': i, 'opponent_shields': 1,
                       'label': f'{i}v1'} for i in range(n_scen)],
        'modes': [{'index': 0, 'name': 'pvpoke', 'opp_iv_setting': 'pvpoke',
                   'focal_baits': True, 'policy': 'pvpoke'},
                  {'index': 1, 'name': 'rank1', 'opp_iv_setting': 'rank1',
                   'focal_baits': True, 'policy': 'pvpoke'}],
        'default_policy': 'pvpoke',
        'references': [
            {'name': 'sp_rank_1', 'ivs': [0, 15, 15], 'row': 1},
            {'name': 'pvpoke_default', 'ivs': [4, 13, 13], 'row': None}],
        'opponent_names': ['One', 'Two'],
        'opponents': [opponent(0, 'One'), opponent(1, 'Two')]}
    return header, sections


def reheader(data, change):
    """The same file with its header JSON changed and the checksum redone."""
    size = struct.unpack_from('<I', data, 8)[0]
    header = json.loads(zlib.decompress(data[20:20 + size]))
    body = data[meta_export._align8(20 + size):-8]
    change(header)
    text = json.dumps(header).encode('ascii')
    stored = zlib.compress(text, 9)
    out = (b'PGDX' + struct.pack('<IIII', 1, len(stored), len(text),
                                 zlib.crc32(text)) + stored)
    out += b'\0' * (-len(out) % 8) + body
    return out + struct.pack('<I', len(out) + 8) + b'PEND'


def made_up_files():
    """[(name, bytes, BattleCore is meant to be stricter than the oracles)]"""
    header, sections = small_parts()
    for note in range(99):  # until there is padding after the header
        good = meta_export.pack(dict(header, note='x' * note), sections)
        if struct.unpack_from('<I', good, 8)[0] % 8 != 4:
            break
    cases = [('good', good, False)]

    def packed(name, change, stricter=False):
        header, sections = small_parts()
        change(header, {s[0]: s for s in sections})
        cases.append((name, meta_export.pack(
            header, [s for s in sections if s[0]]), stricter))

    def patched(name, offset, value):
        data = bytearray(good)
        data[offset:offset + len(value)] = value
        cases.append((name, bytes(data), False))

    def header_only(name, change, stricter=False):
        cases.append((name, reheader(good, change), stricter))

    # Two that are fine. No two published files list opponents in different
    # orders today, but the format allows it.
    def swap_opponents(h, s):
        h['opponent_names'].reverse()
        h['opponents'].reverse()
        for i, opponent in enumerate(h['opponents']):
            opponent['index'] = i
        for name, axis in (('outcomes', 0), ('ref_scores', 2)):
            _, dtype, shape, raw = s[name]
            shape = shape[:-1] + [1] if dtype == 'bits' else shape
            cells = np.frombuffer(raw, 'u1' if dtype == 'bits' else '<i2')
            s[name][3] = np.flip(cells.reshape(shape), axis).tobytes()
    packed('opponents swapped', swap_opponents)
    packed('opponent with other moves', lambda h, s: h['opponents'][1].update(
        moveset=['TACKLE', ['BODY_SLAM']]))

    size = struct.unpack_from('<I', good, 8)[0]
    patched('bad magic', 0, b'PGDY')
    patched('container version 2', 4, b'\2')
    patched('header length too long', 8, b'\xff\xff\xff\xff')
    patched('header size wrong', 12, b'\1')
    patched('header size huge', 12, b'\xff\xff\xff\xff')
    patched('header checksum wrong', 16, bytes([good[16] ^ 1]))
    patched('header stream damaged', 60, bytes([good[60] ^ 0x55]))
    patched('padding after the header', 20 + size, b'\1')
    assert good[-9] == 0, 'no padding at the end'
    patched('padding at the end', len(good) - 9, b'\1')
    patched('total length wrong', len(good) - 8, bytes([good[-8] ^ 1]))
    cases.append(('byte appended', good + b'\0', False))
    cases.append(('last byte missing', good[:-1], False))
    cases.append(('empty', b'', False))

    def section(index, **values):
        return lambda h: h['sections'][index].update(values)
    n_data = json.loads(zlib.decompress(good[20:20 + size]))['data_bytes']
    header_only('section past the end', section(0, offset=n_data))
    header_only('section offset huge', section(0, offset=2 ** 62))
    header_only('section size huge', section(0, stored_bytes=2 ** 62))
    header_only('section offset negative', section(0, offset=-8))
    header_only('raw size wrong', section(0, raw_bytes=6))
    header_only('raw size huge', section(0, raw_bytes=2 ** 62))
    header_only('section checksum wrong', section(0, crc32=1))
    header_only('sections swapped', lambda h: h['sections'][1].update(
        {k: h['sections'][0][k] for k in
         ('offset', 'stored_bytes', 'raw_bytes', 'crc32')}))
    header_only('data length wrong', lambda h: h.update(data_bytes=n_data + 8))
    header_only('no section table', lambda h: h.pop('sections'))

    packed('scores format', lambda h, s: h.update(format='pgdx-scores'))
    packed('format version 1', lambda h, s: h.update(version=1))
    packed('format version 3', lambda h, s: h.update(version=3))
    packed('missing sp_rank', lambda h, s: s['spread.sp_rank'].__setitem__(0, ''))
    packed('missing ref_scores', lambda h, s: s['ref_scores'].__setitem__(0, ''))
    packed('unknown dtype', lambda h, s: s['spread.cp'].__setitem__(1, 'u64'))
    packed('n_spreads too big', lambda h, s: h.update(n_spreads=6))
    packed('column shape wrong', lambda h, s: s['spread.hp'].__setitem__(2, [4]))
    packed('n_opponents too big', lambda h, s: h.update(n_opponents=3))
    packed('outcomes too short', lambda h, s: s['outcomes'].__setitem__(
        3, s['outcomes'][3][:-1]))

    def set_bits(offset, value):
        def change(h, s):
            raw = bytearray(s['outcomes'][3])
            raw[offset] = value
            s['outcomes'][3] = bytes(raw)
        return change
    packed('padding bits', set_bits(0, 0b01001001))  # ends in a stray bit
    # Row 0 is opponent One, 0v1, win, first mode; row 2 its not-loss twin.
    packed('win and loss at once', set_bits(2, 0))

    # Intact, and the oracles read them, but BattleCore could not use them safely.
    packed('IV of 16', lambda h, s: s['spread.atk_iv'].__setitem__(
        3, bytes([16, 0, 1, 15, 2])), True)
    packed('IVs repeated', lambda h, s: [s[f'spread.{c}'].__setitem__(
        3, bytes([1] * 5)) for c in ('atk_iv', 'def_iv', 'hp_iv')], True)
    packed('reference row past the end',
           lambda h, s: h['references'][0].update(row=5), True)
    packed('reference row of other IVs',
           lambda h, s: h['references'][0].update(row=2), True)
    packed('opponent repeated', lambda h, s: (
        h.update(opponent_names=['One', 'One']),
        h['opponents'][1].update(name='One')), True)
    packed('opponent names disagree',
           lambda h, s: h.update(opponent_names=['Two', 'One']), True)
    packed('opponent table short', lambda h, s: h['opponents'].pop(), True)
    packed('opponent IVs missing', lambda h, s: h['opponents'][0][
        'by_iv_setting'].pop('rank1'), True)
    packed('modes out of order', lambda h, s: h['modes'].reverse(), True)
    packed('unknown league', lambda h, s: h.update(league='mini'), True)
    return cases


# -- everything ---------------------------------------------------------------

def main():
    manifest_bytes = (EXPORT / 'manifest.json').read_bytes()
    manifest = json.loads(manifest_bytes)
    entries = {}
    for slug, moveset, variant in FIXTURES:
        match = [f for f in manifest['files'] if f['kind'] == 'core' and (
            f['slug'], f['moveset_index'], f['variant'])
            == (slug, moveset, variant)]
        assert len(match) == 1, (slug, moveset, variant)
        entries[match[0]['file']] = match[0]

    GOLDENS.mkdir(parents=True, exist_ok=True)
    for old in GOLDENS.glob('*.pgdx'):
        old.unlink()
    cores = {}
    for name, entry in entries.items():
        data = (EXPORT / name).read_bytes()
        assert hashlib.sha256(data).hexdigest() == entry['sha256'], name
        (GOLDENS / name).write_bytes(data)
        cores[name] = meta_export.read_core(data)

    small_manifest = dict(manifest, files=[
        f for f in manifest['files'] if f['species'] in MANIFEST_SPECIES
        and f['moveset_index'] < 2])

    names = list(entries)
    records = [{'file': name, 'ivs': ivs, 'play': play} for name in names
               for ivs in COPIES for play in ('pvpoke', 'pogodives')]
    comparisons = []

    def ask(a, ivs_a, b, ivs_b, play, setting):
        comparisons.append({
            'a': {'file': a, 'ivs': ivs_a}, 'b': {'file': b, 'ivs': ivs_b},
            'play': play, 'setting': setting,
            'mode': setting[0] + ('' if setting[1] else ':nobait')
            + (':pogodives' if play == 'pogodives' else '')})
    for name in names:
        rank_one = cores[name]['header']['references'][0]['ivs']
        for i, first in enumerate(COPIES[:4]):
            ask(name, rank_one, name, first, 'pogodives', ['pvpoke', True])
            for second in COPIES[i + 1:4]:
                ask(name, first, name, second, 'pogodives', ['pvpoke', True])
        ask(name, COPIES[1], name, COPIES[4], 'pvpoke', ['rank1', False])
    azumarill, best_buddy, minior = names[0], names[1], names[4]
    # Two files: the same spread at two level caps, then two species, one
    # of whose files has an opponent that the other lacks.
    ask(azumarill, [0, 15, 15], best_buddy, [0, 15, 15], 'pogodives',
        ['pvpoke', True])
    ask(azumarill, COPIES[0], minior, COPIES[1], 'pogodives', ['pvpoke', True])

    made_up = made_up_files()
    answer = json.loads(subprocess.run(
        ['node', str(HERE / 'dive_oracle.js'),
         str(SIM / 'scripts' / 'meta_report_engine.js')],
        input=json.dumps({
            'files': {n: str(EXPORT / n) for n in names}, 'records': records,
            'comparisons': comparisons, 'manifest': small_manifest,
            'blobs': [base64.b64encode(d).decode() for _, d, _ in made_up]}),
        capture_output=True, text=True, check=True).stdout)

    for q, record in zip(records, answer['records']):
        assert record == python_record(cores[q['file']], q['ivs'], q['play']), q
        q['by_mode'] = record
    for q, result in zip(comparisons, answer['comparisons']):
        python = python_changes(cores[q['a']['file']], cores[q['b']['file']], q)
        assert {(c['opponent'], c['shields']): (c['from'], c['to'])
                for c in result['changes']} == python, q
        q.update(result)
    kinds = {(c['from'], c['to'], c['holds']) for q in comparisons
             for c in q['changes']}
    # Each way an outcome can change, and both answers to "does it hold".
    assert {k[:2] for k in kinds} == {(a, b) for a in range(3)
                                      for b in range(3) if a != b}, kinds
    assert {k[2] for k in kinds} == {True, False}

    refusals = []
    for (name, data, stricter), js in zip(made_up, answer['refusals']):
        try:
            meta_export.read_core(data)
            python = None
        except Exception as e:  # noqa: BLE001 - a crash is a refusal too
            python = f'{type(e).__name__}: {e}'
        fine = name in ('good', 'opponents swapped',
                        'opponent with other moves')
        expected = None if fine or stricter else 'refused'
        assert (python is None) == (js is None) == (expected is None), (
            name, python, js)
        refusals.append({'name': name, 'data': base64.b64encode(data).decode(),
                         'stricter': stricter, 'python': python, 'js': js})

    def commit():
        return subprocess.run(['git', '-C', str(SIM), 'rev-parse', 'HEAD'],
                              capture_output=True, text=True,
                              check=True).stdout.strip()
    stamps = {json.dumps(f['stamps'], sort_keys=True)
              for f in manifest['files']}
    assert len(stamps) == 1
    write('manifest.json', small_manifest)
    write('provenance.json', {
        'gopvpsim_commit': commit(),
        'manifest_sha256': hashlib.sha256(manifest_bytes).hexdigest(),
        'manifest_files': len(manifest['files']),
        'stamps': json.loads(stamps.pop())})
    write('decoded.json', {n: decoded(c) for n, c in cores.items()})
    write('comparisons.json', {'records': records, 'comparisons': comparisons})
    write('selection.json', answer['index'])
    write('refusals.json', refusals)


if __name__ == '__main__':
    main()
