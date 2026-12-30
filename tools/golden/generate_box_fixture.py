#!/usr/bin/env python
"""Write native/App/Harness/BoxFixture.swift, a made-up Poke Genie export.

    .venv/bin/python tools/golden/generate_box_fixture.py

About 60 Pokemon of the kind a player brings home from a few Community Days:
mostly random IVs, a few good ones, some already built, some not evolved yet.
CP and HP follow from the IVs and level by the app's own formulas. A handful
are chosen to meet a target, and four are awkward on purpose: over the Great
League cap, above level 50, and a form that the gamemaster does not have.
Nothing here is anybody's real data. Same inputs, same bytes.
"""
import csv
import io
import json
import pathlib
import random
import sys

REPO = pathlib.Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / 'src'))
from gobattlekit.data import iv_checker as iv  # noqa: E402

NATIVE = REPO / 'native'
BASE = {p['speciesName']: p['baseStats'] for p in json.loads(
    (NATIVE / 'App' / 'Resources' / 'gamemaster.json').read_text())['pokemon']}
TARGETS = json.loads((NATIVE / 'Packages' / 'BattleCore' / 'Sources'
                      / 'BattleCore' / 'Targets' / 'Resources'
                      / 'bundled_targets.json').read_text())['targets']
COLUMNS = ('Index,Name,Form,Pokemon Number,Gender,CP,HP,Atk IV,Def IV,Sta IV,'
           'Level Min,Level Max,Shadow/Purified,Lucky').split(',')
FORMS = {'Galar': ' (Galarian)', 'Alola': ' (Alolan)', 'Normal': ''}
rng = random.Random(20261229)

# name, form, shadow, how many random ones, the id of the species built, how
# many chosen to meet one of its Great League targets
GROUPS = [
    ('Azumarill', 'Normal', 0, 2, 'azumarill', 1),
    ('Marill', 'Normal', 0, 4, 'azumarill', 1),
    ('Medicham', 'Normal', 0, 3, 'medicham', 2),
    ('Meditite', 'Normal', 0, 2, 'medicham', 0),
    ('Tinkaton', 'Normal', 0, 1, 'tinkaton', 1),
    ('Tinkatink', 'Normal', 0, 5, 'tinkaton', 0),
    ('Quagsire', 'Normal', 1, 3, 'quagsire_shadow', 1),
    ('Corsola', 'Galar', 0, 3, 'corsola_galarian', 0),
    ('Mankey', 'Normal', 0, 5, 'annihilape', 1),
    ('Altaria', 'Normal', 0, 2, 'altaria', 0),
    ('Swablu', 'Normal', 0, 3, 'altaria', 0),
    ('Florges', 'Normal', 0, 2, 'florges', 1),
    ('Stunfisk', 'Galar', 0, 4, 'stunfisk_galarian', 0),
    ('Frigibax', 'Normal', 0, 2, 'baxcalibur', 0),
    ('Gyarados', 'Normal', 0, 3, None, 0),
    ('Talonflame', 'Normal', 0, 4, None, 0),
]


def fits(name, ivs):
    b = BASE[name]
    return iv.ivs_to_stats(*ivs, 1, base_atk=b['atk'], base_def=b['def'],
                           base_sta=b['hp'], max_level=50,
                           shadow=name.endswith(' (Shadow)'))


def cp(name, ivs, level):
    b = BASE[name]
    return iv.compute_cp(b['atk'], b['def'], b['hp'], *ivs, iv.CPM[level])


def hits(species_id, name):
    """Spreads that meet a target, best stat product first."""
    floors = [t for t in TARGETS[species_id]['Great'].values()]
    found = []
    for a in range(16):
        for d in range(16):
            for s in range(16):
                stats = fits(name, (a, d, s))
                values = stats_of(stats)
                if any(v['attack'] <= values[0] and v['defense'] <= values[1]
                       and v['stamina'] <= values[2] for v in floors):
                    found.append((-values[0] * values[1] * values[2],
                                  (a, d, s)))
    return [ivs for _, ivs in sorted(found)]


def stats_of(stats):
    return (stats['attack'], stats['defense'], stats['stamina'])


NAMES = {'azumarill': 'Azumarill', 'medicham': 'Medicham',
         'tinkaton': 'Tinkaton', 'quagsire_shadow': 'Quagsire (Shadow)',
         'annihilape': 'Annihilape', 'florges': 'Florges'}

rows = []


def add(name, form, shadow, ivs, level):
    full = name + FORMS.get(form, f' ({form})') + (' (Shadow)' if shadow else '')
    base = BASE.get(full, BASE['Corsola'])
    known = full if full in BASE else 'Corsola'
    rows.append([len(rows) + 1, name, form, '', rng.choice(['\u2642', '\u2640']),
                 cp(known, ivs, level),
                 max(10, int((base['hp'] + ivs[2]) * iv.CPM[level])), *ivs,
                 level, level, shadow, int(rng.random() < 0.06)])


for name, form, shadow, plain, built, chosen in GROUPS:
    picks = [tuple(rng.randrange(16) for _ in range(3)) for _ in range(plain)]
    if chosen:
        good = hits(built, NAMES[built])
        picks += rng.sample(good[:max(40, len(good) // 6)], chosen)
    rng.shuffle(picks)
    for ivs in picks:
        level = rng.choice([8.0, 12.5, 15.0, 17.0, 20.0, 20.0, 21.5, 23.0])
        add(name, form, shadow, ivs, level)

add('Azumarill', 'Normal', 0, (12, 15, 14), 50.0)  # over 1500
add('Florges', 'Normal', 0, (10, 12, 13), 35.0)  # over 1500
add('Medicham', 'Normal', 0, (2, 15, 14), 51.0)  # a best buddy
add('Corsola', 'Test Form', 0, (4, 9, 11), 20.0)  # no such form

out = io.StringIO()
writer = csv.writer(out, lineterminator='\n')
writer.writerow(COLUMNS)
writer.writerows(rows)
(NATIVE / 'App' / 'Harness' / 'BoxFixture.swift').write_text(
    '// Written by tools/golden/generate_box_fixture.py. Made up; nobody\'s real data.\n'
    '#if DEBUG\nlet boxFixtureCSV = """\n' 
    + ''.join(c if ord(c) < 128 else f'\\u{{{ord(c):04X}}}'
              for c in out.getvalue()) + '"""\n#endif\n', encoding='ascii')
print(len(rows), 'Pokemon')
