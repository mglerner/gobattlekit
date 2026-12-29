#!/usr/bin/env python
"""Write the native app's bundled targets from the Python app's TOML.

    .venv/bin/python tools/golden/toml_to_targets_json.py

Input: src/gobattlekit/data/default_thresholds.toml, which stays the source.
Output: a resource of BattleCore, {"vintage": ..., "targets": {species id:
{...}}}. Order, numbers and texts are as in the TOML; only the species names
become speciesIds, looked up in the committed Goldens/gopvpsim_gamemaster.json.
Same inputs, same bytes. Run it after every re-bundle, and update VINTAGE.
"""
import json
import pathlib
import tomllib

REPO = pathlib.Path(__file__).resolve().parents[2]
PACKAGE = REPO / 'native' / 'Packages' / 'BattleCore'
TOML = REPO / 'src' / 'gobattlekit' / 'data' / 'default_thresholds.toml'
GAMEMASTER = (PACKAGE / 'Tests' / 'BattleCoreTests' / 'Goldens'
              / 'gopvpsim_gamemaster.json')
OUTPUT = (PACKAGE / 'Sources' / 'BattleCore' / 'Targets' / 'Resources'
          / 'bundled_targets.json')

# Of the generated targets. From the manifest.json that export_thresholds.py
# leaves in tools/threshold_export/out/, which is not committed.
VINTAGE = {'great': {'blob_date': '2026-12-19',
                     'gamemaster_hash': '03e5a8ab48f4',
                     'engine_hash': '3aacd3306fd3',
                     'level_cap': 50}}


def species_ids():
    ids = {}
    for mon in json.loads(GAMEMASTER.read_text('utf-8'))['pokemon']:
        if 'duplicate' not in mon.get('tags', ()):
            ids[mon['speciesName']] = mon['speciesId']
    return ids


def convert():
    thresholds = tomllib.loads(TOML.read_text('utf-8'))
    ids = species_ids()
    generated = {league.lower() for leagues in thresholds.values()
                 for league, targets in leagues.items()
                 if isinstance(targets, dict)
                 for t in targets.values() if t.get('class') == 'generated'}
    assert generated == set(VINTAGE), f'VINTAGE must cover {generated}'
    # A name without an id is a KeyError: fix the TOML or the gamemaster.
    return {'vintage': VINTAGE,
            'targets': {ids[name]: leagues
                        for name, leagues in thresholds.items()}}


def main():
    text = json.dumps(convert(), indent=1, ensure_ascii=True, allow_nan=False)
    OUTPUT.parent.mkdir(exist_ok=True)
    OUTPUT.write_text(text + '\n', encoding='ascii')
    print(f'{OUTPUT.name}: {len(text) + 1} bytes')


if __name__ == '__main__':
    main()
