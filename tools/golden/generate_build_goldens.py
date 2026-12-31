#!/usr/bin/env python
"""Write the golden file for BattleCore's builds.

    ../gopvpsim/.venv/bin/python tools/golden/generate_build_goldens.py

Two oracles: the dive page's own JavaScript (run by build_oracle.js) says which
build each spread is in, and gopvpsim's reader of the published .pgdx files
says how many matchups a spread wins. gopvpsim is only read. The bundled builds come
from the site's own files (extract_builds.py), so the pages in gopvpsim's
userdata/website/ must be those that are live.

Written: Goldens/build_groups.json. `hashes` covers every page and preset, by
a SHA-256 of what `pages` spells out for a few: the names of the groups in
order of first appearance, one a line, then the 4096 digits.

    --gopvpsim PATH   default: ../gopvpsim beside the main checkout
"""
import argparse
import hashlib
import json
import os
import pathlib
import subprocess
import sys

sys.dont_write_bytecode = True  # leave no .pyc files in gopvpsim
os.environ['GOPVPSIM_PIN_DATA_CACHE'] = '1'  # a stale cache is not refetched

import extract_builds as builds  # noqa: E402

GOLDEN = (builds.PACKAGE / 'Tests' / 'BattleCoreTests' / 'Goldens'
          / 'build_groups.json')
PAGES = ['azumarill-great-league', 'altaria-great-league',
         'shadow-sableye-great-league', 'malamar-mega-great-league',
         'minior-core-only-great-league', 'tinkaton-ultra-league',
         'shadow-talonflame-ultra-league', 'shadow-cresselia-ultra-league']
COPIES = [[0, 15, 15], [15, 15, 15], [0, 11, 15], [4, 15, 13], [2, 14, 7],
          [12, 1, 3], [15, 0, 0], [0, 0, 0], [7, 15, 10], [15, 13, 15],
          [1, 15, 14], [10, 10, 10]]


def default_gopvpsim():
    """Beside the main checkout, also when this is a worktree of it."""
    common = subprocess.run(
        ['git', '-C', str(builds.REPO), 'rev-parse', '--path-format=absolute',
         '--git-common-dir'], capture_output=True, text=True, check=True)
    return pathlib.Path(common.stdout.strip()).parents[1] / 'gopvpsim'


def read_page(path):
    """(DATA, the payload of the section "Which one to build?")"""
    text = path.read_text('utf-8')
    data, _ = json.JSONDecoder().raw_decode(
        text, text.index('var DATA = ') + len('var DATA = '))
    start = text.index('<details class="wb-root"')
    # A best-buddy copy, for level 51, comes later and inside a <template>.
    opened, closed = (text.rfind(t, 0, start)
                      for t in ('<template', '</template>'))
    assert closed >= opened, f'{path}: the first section is in a template'
    head = '<script type="application/json" class="wb-data">'
    script = text.index(head, start)
    return data, json.loads(text[script + len(head):
                                 text.index('</script>', script)])


def digits(groups):
    return ''.join('0123456789'[k] for k in groups)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--gopvpsim', type=pathlib.Path)
    sim = (parser.parse_args().gopvpsim
           or default_gopvpsim()).resolve()
    sys.path[:0] = [str(sim / 'src'), str(sim / 'scripts')]
    import numpy as np
    import meta_export
    from dive_registry import derive_dives

    export = sim / 'userdata' / 'meta_export'
    files = {(f['league'], f['species'], f['shadow']): f['file']
             for f in json.loads(
                 (export / 'manifest.json').read_text())['files']
             if f['kind'] == 'core' and f['cup'] is None
             and f['moveset_index'] == 0 and f['variant'] == 'default'}
    dives = [d for league in ('great', 'ultra') for d in derive_dives(league)]
    payloads, ranks, wins = [], {}, {}
    for dive in dives:
        slug = dive['slug']
        data, payload = read_page(
            sim / 'userdata' / 'website' / slug / dive['html_base'])
        payloads.append(payload['bp'])
        ranks[slug] = data['spRanks']
        # [preset][spread], counted as the page does: a win is a score above
        # 500, over the scenarios the preset counts.
        core = meta_export.read_core((export / files[
            dive['league'], dive['species'],
            bool(dive.get('shadow'))]).read_bytes())
        header, spreads = core['header'], core['spreads']
        rows = np.argsort(spreads['atk_iv'].astype(int) * 256
                          + spreads['def_iv'].astype(int) * 16
                          + spreads['hp_iv'])
        mode = next(m['index'] for m in header['modes']
                    if m['name'] == builds.MODE)
        by_scenario = {
            s['label']: (core['outcome'][mode, :, s['index']] == 2).sum(0)
            for s in header['scenarios']}
        wins[slug] = {
            key: sum(by_scenario[s] for s in block['scens'])[rows]
            for key, block in payload['bp']['presets'].items()}
        # The published files and the pages agree wherever a page says it.
        for key, block in payload['bp']['presets'].items():
            for b in block['builds']:
                best = b['mostWinning']
                assert wins[slug][key][best['idx']] == best['wins'], slug
                assert best['den'] == header['n_opponents'] * len(
                    block['scens']), slug

    answer = json.loads(subprocess.run(
        ['node', str(builds.HERE / 'build_oracle.js'),
         str(sim / 'scripts' / 'deep_dive_engine.js')],
        input=json.dumps(payloads), capture_output=True, text=True,
        check=True).stdout)

    hashes, pages = {}, {}
    for dive, payload, groups in zip(dives, payloads, answer):
        slug = dive['slug']
        hashes[slug] = {
            key: hashlib.sha256('\n'.join(
                g['names'] + [digits(g['groups'])]).encode()).hexdigest()
            for key, g in groups.items()}
        if slug not in PAGES:
            continue
        pages[slug] = {
            'league': dive['league'],
            'presets': {key: {
                'names': g['names'],
                'groups': digits(g['groups'])}
                for key, g in groups.items()},
            'copies': [{'ivs': ivs, 'rank': ranks[slug][i], 'wins': {
                key: int(counts[i]) for key, counts in wins[slug].items()}}
                for ivs in COPIES
                for i in [ivs[0] * 256 + ivs[1] * 16 + ivs[2]]]}
    assert len(pages) == len(PAGES)
    text = json.dumps({'pages': pages, 'hashes': hashes},
                      separators=(',', ':'), ensure_ascii=True,
                      allow_nan=False)
    GOLDEN.write_text(text + '\n', encoding='ascii')
    print(f'{GOLDEN.name}: {len(text) + 1} bytes; {len(hashes)} pages')


if __name__ == '__main__':
    main()
