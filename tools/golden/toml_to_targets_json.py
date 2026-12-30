#!/usr/bin/env python
"""Write the native app's bundled targets from the Python app's TOML.

    .venv/bin/python tools/golden/toml_to_targets_json.py

Input: src/gobattlekit/data/default_thresholds.toml, which stays the source.
Output: a resource of BattleCore, {"vintage": ..., "labels": ..., "targets":
{species id: {...}}}. Order, numbers and texts of the targets are as in the
TOML, except that
- the species names become speciesIds, looked up in the committed
  Goldens/gopvpsim_gamemaster.json;
- the species credit "replay blob (no authored TOML)" becomes one for readers.
Same inputs, same bytes. Run it after every re-bundle, and update VINTAGE.

"labels" has, under the same species, league and target name, what the app says
about a target beyond its conditions. It is apart from the targets because those
are what users share, and an import rejects keys it does not know:
- "qualifying": how many of the 4096 spreads meet it, by the rules of the native
  app: the league's own level cap, and the game's constant for shadow defense;
- "tier": "strict" for a generated target. These are the floors of the strongest
  anchors that any spread reaches, or of the next group below them;
- "dated": when a target that may be out of date was written.
"""
import json
import pathlib
import sys
import tomllib

REPO = pathlib.Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / 'src'))

from gobattlekit.data import iv_checker as iv  # noqa: E402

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

RAW_SOURCE = 'replay blob (no authored TOML)'

# The species whose targets are kept by hand, all of them older than the
# current moves. A new one must be added here, or None if it is up to date.
HAND_MAINTAINED = {'Florges': '2026-06 or earlier',
                   'Baxcalibur': '2026-06 or earlier'}

# Max CP and level cap, as League.maxCP and League.maxLevel in Swift.
LEAGUES = {'Great': (1500, 50), 'Ultra': (2500, 50), 'Master': (10000, 51)}
SHADOW_DEFENSE = 0.8333333134651184  # ShadowDefense.game; the app has 5/6


def pokemon():
    return {mon['speciesName']: mon
            for mon in json.loads(GAMEMASTER.read_text('utf-8'))['pokemon']
            if 'duplicate' not in mon.get('tags', ())}


def source(leagues):
    if leagues['sources'] != RAW_SOURCE:
        return leagues['sources']
    # One date can only speak for one league.
    (league,) = leagues.keys() - {'sources'}
    return f"gopvpsim deep dive, {VINTAGE[league.lower()]['blob_date']}"


def label(mon, league, target):
    base = mon['baseStats']
    max_cp, max_level = LEAGUES[league]
    out = {'qualifying': len(iv.qualifying_ivs(
        mon['speciesName'], base['atk'], base['def'], base['hp'], target,
        max_level=max_level, max_cp=max_cp, top_n=4096))}
    if target.get('class') == 'generated':
        floors = [k for k in ('attack', 'defense', 'stamina') if target[k]]
        assert len(floors) == 1 and not target.keys() & {'ivs', 'onlytop'}
        out['tier'] = 'strict'
    elif dated := HAND_MAINTAINED[mon['speciesName']]:
        out['dated'] = dated
    return out


def convert():
    thresholds = tomllib.loads(TOML.read_text('utf-8'))
    mons = pokemon()
    iv.SHADOW_DEF_MULT = SHADOW_DEFENSE
    generated = {league.lower() for leagues in thresholds.values()
                 for league, targets in leagues.items()
                 if isinstance(targets, dict)
                 for t in targets.values() if t.get('class') == 'generated'}
    assert generated == set(VINTAGE), f'VINTAGE must cover {generated}'
    # A name without an id is a KeyError: fix the TOML or the gamemaster.
    return {'vintage': VINTAGE,
            'labels': {mons[name]['speciesId']: {
                league: {target: label(mons[name], league, spec)
                         for target, spec in targets.items()}
                for league, targets in leagues.items() if league != 'sources'}
                for name, leagues in thresholds.items()},
            'targets': {mons[name]['speciesId']:
                        leagues | {'sources': source(leagues)}
                        for name, leagues in thresholds.items()}}


def main():
    text = json.dumps(convert(), indent=1, ensure_ascii=True, allow_nan=False)
    OUTPUT.parent.mkdir(exist_ok=True)
    OUTPUT.write_text(text + '\n', encoding='ascii')
    print(f'{OUTPUT.name}: {len(text) + 1} bytes')


if __name__ == '__main__':
    main()
