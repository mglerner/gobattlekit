#!/usr/bin/env python3
"""Write the average battle scores that ship in the app.

    ../gopvpsim/.venv/bin/python native/tools/bundle_averages.py [--check]

(Any Python with numpy; nothing of gopvpsim is used.) Run bundle_dives.py
first. For each CORE file of the app this takes its SCORES file, with the
exact score of every battle, from pogodives.com, and adds up the scores of
each IV spread over all opponents, for each shield scenario: the battles that
the app counts wins in, under both plays. Scores are 0 to 1000, above 500 is
a win. SCORES files are kept in native/build/scores.

Output, in App/Resources/Averages: for each `<slug>.m0.core.<sha8>.pgdx` a
file `<slug>.m0.averages.<sha8>.pgdx`, with the same sha8, and
without_averages.json, the CORE files whose scores the site does not have.
The container is that of docs/meta_export_format.md in gopvpsim, with

    header    core_header_crc32 names the one CORE file that it goes with
    sums      u8 [plays][2][scenarios][4096]: 16-bit numbers, all low bytes
              and then all high bytes. In the order of the IVs, attack x 256 +
              defense x 16 + stamina, not of the rows of the CORE file. The
              second play is stored as its difference from the first, and then
              from the 257th spread on each number as its difference from that
              256 before it, which has one attack IV less. All modulo 65536.

Stops, and writes nothing, if any file fails a check of its contract or is
not of the simulation of its CORE file. Same files on the site, same bytes
(with the same zlib).

    --check           write nothing; fail if the app's files are not these
"""
import argparse
import hashlib
import json
import pathlib
import sys

NATIVE = pathlib.Path(__file__).resolve().parents[1]
sys.dont_write_bytecode = True
sys.path.insert(0, str(NATIVE.parent / 'tools' / 'golden'))

import numpy as np  # noqa: E402
import pgdx  # noqa: E402
import pogodives  # noqa: E402

DIVES = NATIVE / 'App' / 'Resources' / 'Dives'
OUTPUT = NATIVE / 'App' / 'Resources' / 'Averages'
WITHOUT = 'without_averages.json'
KEPT = NATIVE / 'build' / 'scores'
# As in BuildRecommendation: pogodives.com's own play, then PvPoke's, against
# opponents with PvPoke's IVs, while the dive's own Pokemon baits.
PLAYS = ('pogodives', 'pvpoke')
SETTING = {'opp_iv_setting': 'pvpoke', 'focal_baits': True}


def bundled_dives():
    """The entries of the CORE files in the app."""
    return json.loads((DIVES / 'dives_manifest.json').read_text())['files']


def averages_name(core_name):
    name = core_name.replace('.core.', '.averages.')
    assert name != core_name
    return name


def scores_content(entry):
    """The bytes of a SCORES file, fetched only once."""
    path = KEPT / entry['file']
    if path.exists():
        content = path.read_bytes()
        if hashlib.sha256(content).hexdigest() == entry['sha256']:
            return content
    print('fetching', entry['file'])
    content = pogodives.fetch('meta/data/' + entry['file'], entry)
    KEPT.mkdir(parents=True, exist_ok=True)
    path.write_bytes(content)
    return content


def decode(entry, scores_entry):
    """(CORE, scores) of one dive, both checked."""
    content = (DIVES / entry['file']).read_bytes()
    pgdx.require(hashlib.sha256(content).hexdigest() == entry['sha256'],
                 'the CORE file is not as in its manifest')
    pgdx.require(pogodives.simulation(entry)
                 == pogodives.simulation(scores_entry), 'another simulation')
    core = pgdx.read_core(content)
    return core, pgdx.read_scores(scores_content(scores_entry), core)


def mode_index(header, play):
    index, = (m['index'] for m in header['modes'] if m['policy'] == play
              and all(m[k] == v for k, v in SETTING.items()))
    return index


def iv_order(core):
    """The row of each spread, by attack x 256 + defense x 16 + stamina."""
    a, d, s = (core['spreads'][k].astype(int)
               for k in ('atk_iv', 'def_iv', 'hp_iv'))
    index = a * 256 + d * 16 + s
    pgdx.require(np.array_equal(np.sort(index), np.arange(4096)),
                 'not all 4096 spreads')
    return np.argsort(index)


def encode(sums):
    """Of int[plays][scenarios][4096]."""
    values = sums.copy()
    values[1:] -= sums[0]
    values[..., 256:] -= values[..., :-256].copy()
    values = (values % 65536).astype('<u2')
    return np.stack([values & 0xFF, values >> 8], axis=1).astype('u1')


def decoded(stored):
    values = stored[:, 0].astype(int) + 256 * stored[:, 1].astype(int)
    values = np.cumsum(values.reshape(*values.shape[:2], 16, 256), axis=2)
    values = values.reshape(*values.shape[:2], 4096)
    values[1:] += values[0]
    return values % 65536


def averages(entry, scores_entry):
    core, scores = decode(entry, scores_entry)
    header = core['header']
    rows = iv_order(core)
    # [play][scenario][spread]
    sums = np.stack([scores[mode_index(header, play)].sum(0, dtype=np.int64)
                     for play in PLAYS])[:, :, rows]
    pgdx.require(sums.max() < 65536, 'sums need more than 16 bits')
    stored = encode(sums)
    content = pgdx.pack({
        'format': 'gobattlekit-averages', 'version': 1,
        **{k: header[k] for k in ('league', 'species', 'shadow', 'stamps',
                                  'n_opponents')},
        'moveset_label': header['moveset']['label'],
        'simulated_at': entry['simulated_at'],
        'core_file': entry['file'], 'core_header_crc32': core['crc'],
        'scores_sha256': scores_entry['sha256'],
        'scenarios': [[s['focal_shields'], s['opponent_shields']]
                      for s in header['scenarios']],
        'plays': PLAYS, **SETTING,
    }, [('sums', 'u8', stored.shape, stored.tobytes())])
    _, sections, _ = pgdx.unpack(content)
    pgdx.require(np.array_equal(sums, decoded(
        pgdx.array(sections, 'sums', 'u8', stored.shape))), 'round trip')
    return content


def scores_by_core():
    """{name of a CORE file: entry of its SCORES file}, for every CORE file
    of the app that has one."""
    published = {e['file'] for e in pogodives.published_dives()}
    missing = [e['file'] for e in bundled_dives()
               if e['file'] not in published]
    if missing:
        sys.exit('the site has other dives than the app, so run '
                 f'bundle_dives.py first: {missing}')
    return {e['core_file']: e for e in pogodives.published_dives('scores')}


def collect():
    """{file name: content} of everything the app ships."""
    scores = scores_by_core()
    files, without = {}, []
    for entry in bundled_dives():
        name = entry['file']
        if name not in scores:
            without.append(name)
            continue
        try:
            files[averages_name(name)] = averages(entry, scores[name])
        except (pgdx.PgdxError, KeyError, ValueError) as error:
            sys.exit(f'{scores[name]["file"]}: {error!r}')
    files[WITHOUT] = (json.dumps(without, indent=1) + '\n').encode()
    return files, without


def main():
    parser = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    parser.add_argument('--check', action='store_true')
    options = parser.parse_args()
    there = {path.name: path.read_bytes() for path in OUTPUT.glob('*')
             if path.name != '.DS_Store'}
    files, without = collect()
    if options.check:
        if there != files:
            sys.exit('the app has other files: run without --check')
    else:
        OUTPUT.mkdir(exist_ok=True)
        for name in there.keys() - files.keys():
            (OUTPUT / name).unlink()
        for name, content in files.items():
            if there.get(name) != content:
                (OUTPUT / name).write_bytes(content)
    print(f'averages of {len(files) - 1} dives, '
          f'{sum(map(len, files.values()))} bytes; '
          f'without: {without or "none"}')


if __name__ == '__main__':
    main()
