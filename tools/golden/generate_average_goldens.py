#!/usr/bin/env python
"""Write the golden file for BattleCore's average battle scores.

    ../gopvpsim/.venv/bin/python tools/golden/generate_average_goldens.py

(Any Python with numpy.) From the files that native/tools/bundle_averages.py
averages, decoded by native/tools/pgdx.py, but added up here battle by battle,
without the averages themselves. Written: Goldens/dive_averages.json, for some
dives and spreads and both plays: [sum of the scores, wins] of each shield
scenario, and what the app may print as the mean over all of them.
"""
import decimal
import json
import pathlib
import sys

sys.dont_write_bytecode = True
REPO = pathlib.Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / 'native' / 'tools'))

import bundle_averages as bundle  # noqa: E402

GOLDEN = (REPO / 'native' / 'Packages' / 'BattleCore' / 'Tests'
          / 'BattleCoreTests' / 'Goldens' / 'dive_averages.json')
SLUGS = ['Azumarill_great', 'Sableye_Mega_great', 'Sableye_great_shadow',
         'Minior_Core_only_great', 'Mimikyu_great', 'Tinkaton_ultra',
         'Talonflame_ultra_shadow', 'Greninja_Mega_ultra']
# The corners and edges of the table, and some within.
SPREADS = [[0, 0, 0], [0, 0, 15], [0, 15, 0], [0, 15, 15], [1, 0, 0],
           [15, 0, 0], [15, 15, 0], [15, 15, 15], [1, 14, 14], [14, 3, 8],
           [7, 8, 9]]


def main():
    entries = {e['slug']: e for e in bundle.bundled_dives()}
    scores_entries = bundle.scores_by_core()
    dives = []
    for slug in SLUGS:
        entry = entries[slug]
        core, scores = bundle.decode(entry, scores_entries[entry['file']])
        header, columns = core['header'], core['spreads']
        rows = {ivs: row for row, ivs in enumerate(zip(
            *(columns[k].tolist() for k in ('atk_iv', 'def_iv', 'hp_iv'))))}
        spreads = []
        for ivs in SPREADS:
            plays = {}
            for play in bundle.PLAYS:
                mode = bundle.mode_index(header, play)
                cells = []
                for scenario in range(header['n_scenarios']):
                    battles = [int(scores[mode, o, scenario, rows[tuple(ivs)]])
                               for o in range(header['n_opponents'])]
                    cells.append([sum(battles),
                                  sum(score > 500 for score in battles)])
                mean = decimal.Decimal(sum(c[0] for c in cells)) / (
                    header['n_opponents'] * header['n_scenarios'])
                plays[play] = {'scenarios': cells, 'mean': str(mean.quantize(
                    decimal.Decimal('0.1'), decimal.ROUND_HALF_EVEN))}
            spreads.append({'ivs': ivs, 'plays': plays})
        dives.append({'file': entry['file'],
                      'opponents': header['n_opponents'],
                      'scenarios': [s['label'] for s in header['scenarios']],
                      'spreads': spreads})
    text = json.dumps(dives, separators=(',', ':'), ensure_ascii=True) + '\n'
    GOLDEN.write_text(text, encoding='ascii')
    print(f'{GOLDEN.name}: {len(text)} bytes')


if __name__ == '__main__':
    main()
