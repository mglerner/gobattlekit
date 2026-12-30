#!/usr/bin/env python
"""Write the PvPoke snapshot that ships inside the native app.

    .venv/bin/python tools/golden/generate_app_data.py

Input: gopvpsim's cached gamemaster in ~/Documents/gopvpsim_cache, which is only
read, and the committed Goldens/quiz_rankings_*.json. The gamemaster must be the
one that the goldens and the bundled targets were made from (checked by hash),
so that everything in the app is of one date. No network. Same inputs, same
bytes.

Output in native/App/Resources/: gamemaster.json (trimmed to the fields that
BattleCore reads), rankings_<league>.json and data_dates.json.
"""
import hashlib
import json
import pathlib

REPO = pathlib.Path(__file__).resolve().parents[2]
GOLDENS = (REPO / 'native' / 'Packages' / 'BattleCore' / 'Tests'
           / 'BattleCoreTests' / 'Goldens')
OUTPUT = REPO / 'native' / 'App' / 'Resources'
SOURCE = pathlib.Path.home() / 'Documents' / 'gopvpsim_cache' / 'gamemaster.json'

SPECIES_FIELDS = ('speciesId', 'speciesName', 'dex', 'types', 'baseStats',
                  'family', 'tags')
MOVE_FIELDS = ('moveId', 'name', 'energy', 'energyGain', 'turns')


def trimmed(entries, fields):
    return '[\n' + ',\n'.join(
        json.dumps({k: e[k] for k in fields if k in e}, separators=(',', ':'))
        for e in entries) + '\n]'


manifest = json.loads((GOLDENS / 'quiz_manifest.json').read_text())
raw = SOURCE.read_bytes()
found = hashlib.sha256(raw).hexdigest()
wanted = manifest['files']['gamemaster']['sha256']
if found != wanted:
    raise SystemExit(f'{SOURCE} is not the gamemaster of the goldens: '
                     f'{found[:12]}, not {wanted[:12]}. Refresh them together.')
gamemaster = json.loads(raw)

OUTPUT.mkdir(parents=True, exist_ok=True)
(OUTPUT / 'gamemaster.json').write_text(
    f'{{"timestamp":{json.dumps(gamemaster["timestamp"])},"pokemon":'
    + trimmed(gamemaster['pokemon'], SPECIES_FIELDS) + ',"moves":'
    + trimmed(gamemaster['moves'], MOVE_FIELDS) + '}\n', encoding='ascii')
for league in ('great', 'ultra', 'master'):
    (OUTPUT / f'rankings_{league}.json').write_bytes(
        (GOLDENS / f'quiz_rankings_{league}.json').read_bytes())
provenance = json.loads((GOLDENS / 'gopvpsim_manifest.json').read_text())
if provenance['gamemaster_timestamp'] != gamemaster['timestamp']:
    raise SystemExit('gopvpsim_manifest.json is about another gamemaster')
(OUTPUT / 'data_dates.json').write_text(json.dumps({
    # PvPoke's own timestamp, and the days gopvpsim fetched its rankings.
    'gamemaster': gamemaster['timestamp'][:10],
    # gopvpsim's hash of the untrimmed file, as in the targets' vintage.
    'gamemaster_hash': provenance['gamemaster_hash'],
    'rankings': {league: manifest['files'][league]['cached_on']
                 for league in ('great', 'ultra', 'master')},
}, indent=1) + '\n', encoding='ascii')
