#!/usr/bin/env python
"""Write the BattleCore golden files from the real Python IV code.

    .venv/bin/python tools/golden/generate_goldens.py

The Python in src/gobattlekit/data is the oracle; the Swift port in
native/Packages/BattleCore must reproduce these files. Everything is derived
from the committed Goldens/frozen_gamemaster.json: no network, no user cache,
no thresholds. Output is deterministic (same bytes on every run).

Floats are written with repr precision, so they round-trip to the same double.
"""
import csv
import io
import json
import pathlib
import sys
import tempfile

REPO = pathlib.Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / 'src'))

from gobattlekit.data import iv_checker as iv  # noqa: E402

GOLDENS = (REPO / 'native' / 'Packages' / 'BattleCore' / 'Tests'
           / 'BattleCoreTests' / 'Goldens')
GAMEMASTER = json.loads((GOLDENS / 'frozen_gamemaster.json').read_text('utf-8'))

# get_pokemon_index() loads through this name; keep it off the user's cache.
iv.load_gamemaster = lambda: GAMEMASTER

INDEX = iv.get_pokemon_index()
LEVELS = sorted(iv.CPM)
IVS = [(a, d, s) for a in range(16) for d in range(16) for s in range(16)]
MAX_LEVEL = 51


def write(name, payload):
    text = json.dumps(payload, separators=(',', ':'), ensure_ascii=True,
                      allow_nan=False)
    (GOLDENS / name).write_text(text + '\n', encoding='utf-8')
    print(f'{name}: {len(text) + 1} bytes')


def is_shadow(species):
    return species.endswith(' (Shadow)')


def base_kwargs(species):
    b = INDEX[species]
    return {'base_atk': b['atk'], 'base_def': b['def'], 'base_sta': b['hp']}


def triple(species):
    b = INDEX[species]
    return [b['atk'], b['def'], b['hp']]


# -- (a) CPM ----------------------------------------------------------------

def cpm_golden():
    # 'squared' is cpm ** 2, which is NOT always cpm * cpm (level 8).
    return {'levels': LEVELS,
            'cpm': [iv.CPM[lv] for lv in LEVELS],
            'squared': [iv.CPM[lv] ** 2 for lv in LEVELS]}


# -- (b) compute_cp ---------------------------------------------------------

GRID_IVS = [(0, 0, 0), (15, 15, 15), (0, 15, 15), (15, 0, 0), (1, 14, 7),
            (8, 15, 15), (12, 3, 9), (5, 5, 11)]


def compute_cp_golden():
    return [{'species': sp, 'base': triple(sp), 'ivs': ivs,
             'cp': [iv.compute_cp(*triple(sp), *ivs, iv.CPM[lv])
                    for lv in LEVELS]}
            for sp in sorted(INDEX) for ivs in GRID_IVS]


# -- (c) cp_to_level --------------------------------------------------------

def cp_to_level_golden():
    cases = []
    # Low-stat species: every CP from below zero to past the top. Many levels
    # share a CP here (lowest wins) and many CPs match no level.
    exhaustive = {'Magikarp', 'Shedinja', 'Shuckle'}
    groups = [(sp, triple(sp)) for sp in sorted(INDEX)]
    groups.append(('synthetic 10/10/10', [10, 10, 10]))
    for sp, base in groups:
        for ivs in [(0, 0, 0), (15, 15, 15), (1, 14, 7)]:
            at_level = [iv.compute_cp(*base, *ivs, iv.CPM[lv])
                        for lv in LEVELS]
            if sp in exhaustive or sp.startswith('synthetic'):
                cps = list(range(-2, max(at_level) + 3))
            else:
                cps = sorted({c + k for c in at_level for k in (-1, 0, 1)})
            cases.append({'species': sp, 'base': base, 'ivs': ivs, 'cp': cps,
                          'level': [iv.cp_to_level(c, *ivs, *base)
                                    for c in cps]})
    return cases


# -- (d) ivs_to_stats -------------------------------------------------------

STATS_SPECIES = ['Aegislash (Blade)', 'Azumarill', 'Blissey', 'Florges',
                 'Magikarp', 'Medicham', 'Mewtwo', 'Ninetales (Shadow)',
                 'Shedinja', 'Shuckle', 'Slaking', 'Swampert (Shadow)',
                 'Tinkaton']
STATS_IVS = [(0, 0, 0), (15, 15, 15), (0, 15, 15), (15, 0, 0), (8, 15, 15),
             (1, 14, 7), (0, 0, 9), (12, 3, 9)]
# 0.5, 20.25 and 51.5 are not in the table (-> None).
START_LEVELS = [0.5, 1, 8, 20, 20.25, 24.5, 35, 50, 50.5, 51, 51.5]
STAT_KEYS = ['level', 'cp', 'attack', 'defense', 'stamina', 'stat_prod',
             'bulk_prod']


def stats_group(species, max_cp, max_level, start_level):
    rows = [iv.ivs_to_stats(*ivs, start_level, **base_kwargs(species),
                            max_level=max_level, max_cp=max_cp,
                            shadow=is_shadow(species))
            for ivs in STATS_IVS]
    group = {'species': species, 'base': triple(species),
             'shadow': is_shadow(species), 'max_cp': max_cp,
             'max_level': max_level, 'start_level': start_level,
             'ivs': STATS_IVS}
    for key in STAT_KEYS:
        group[key] = [None if r is None else r[key] for r in rows]
    return group


def ivs_to_stats_golden():
    groups = [stats_group(sp, cap, MAX_LEVEL, start)
              for sp in STATS_SPECIES
              for cap in iv.LEAGUE_CAPS.values()
              for start in START_LEVELS]
    # A level-50 cap, including starts above it.
    groups += [stats_group(sp, cap, 50, start)
               for sp in ('Tinkaton', 'Ninetales (Shadow)')
               for cap in iv.LEAGUE_CAPS.values()
               for start in (1, 50, 50.5, 51)]
    return groups


# -- (e) rank tables --------------------------------------------------------

RANK_SPECIES = ['Tinkaton', 'Medicham', 'Azumarill', 'Aegislash (Blade)',
                'Ninetales (Shadow)']


def rank_table(species, max_cp, max_level):
    base = triple(species)
    shadow = is_shadow(species)
    table = iv.compute_rank_table(species, *base, max_level=max_level,
                                  max_cp=max_cp, shadow=shadow)
    # The table does not expose the unfloored product it sorts on; rebuild it
    # from _scaled_triple, which applies the same Blade round-down and returns
    # None for the over-cap spreads that the rank table omits.
    products = []
    for ivs in IVS:
        t = iv._scaled_triple(species, *ivs, *base, max_level, max_cp, shadow)
        products.append(None if t is None else t[0] * t[1] * t[2])
    order = sorted(table, key=table.get)
    keyed = [(products[a * 256 + d * 16 + s], a + d + s, -a, -d, -s)
             for a, d, s in order]
    assert keyed == sorted(keyed, reverse=True), species
    return {'species': species, 'base': base, 'shadow': shadow,
            'max_cp': max_cp, 'max_level': max_level,
            'rank': [table.get(ivs) for ivs in IVS],
            'product': products}


def rank_tables_golden():
    caps = iv.LEAGUE_CAPS
    tables = [rank_table(sp, caps['great'], MAX_LEVEL) for sp in RANK_SPECIES]
    tables += [rank_table(sp, caps[lg], MAX_LEVEL)
               for lg in ('ultra', 'master')
               for sp in ('Tinkaton', 'Aegislash (Blade)',
                          'Ninetales (Shadow)')]
    # Level-50 cap, and an artificial cap so low that some spreads are over it
    # even at level 1 (those are absent from the Python table -> null).
    tables.append(rank_table('Tinkaton', caps['great'], 50))
    tables.append(rank_table('Mewtwo', 56, MAX_LEVEL))
    assert None in tables[-1]['rank'] and 1 in tables[-1]['rank']
    return tables


# -- (f) pareto_badges ------------------------------------------------------

def hit(t):
    return {'stats': {'attack': t[0], 'defense': t[1], 'stamina': t[2]}}


def pareto_golden():
    a, d, b, c, z = ((100, 95, 90), (90, 100, 92), (98, 96, 88), (95, 90, 85),
                     (99, 96, 89))
    three = [(100, 90, 80), (90, 100, 80), (80, 80, 80)]
    explicit = [
        ('empty', [], None),
        ('empty with universe', [], [(1, 1, 1)]),
        ('empty universe', [(1, 1, 1)], []),
        ('local only', three, None),
        ('lone hit, no universe', [(1, 1, 1)], None),
        ('mutually undominated', three[:2], None),
        ('two copies, no universe', [(1, 1, 1), (1, 1, 1)], None),
        ('efficient and dominated', [(100, 100, 100), (90, 90, 90)],
         [(100, 100, 100), (90, 90, 90)]),
        ('unowned spread dominates all', three, [(110, 110, 110)] + three),
        ('two crowns', [(100, 80, 80), (80, 100, 80), (70, 70, 70)],
         [(100, 80, 80), (80, 100, 80), (70, 70, 70)]),
        ('single efficient', [(50, 50, 50)], [(50, 50, 50), (40, 60, 40)]),
        ('single inefficient', [(50, 50, 50)], [(60, 60, 60), (50, 50, 50)]),
        ('crown beats trophy', [a, d, b, c], [a, d, b, c, z]),
        ('tied crowns', [(100, 100, 100), (100, 100, 100), (50, 50, 50)],
         [(100, 100, 100), (50, 50, 50)]),
        ('duplicate trophies', [three[0]] * 3 + [three[2]],
         [(110, 110, 110), three[0], three[2]]),
        ('better on one axis only', [(10, 10, 10), (10, 10, 9)], None),
    ]
    out = {'explicit': [
        {'name': name, 'points': pts, 'universe': uni,
         'badges': iv.pareto_badges([hit(p) for p in pts], uni)}
        for name, pts, uni in explicit], 'species': []}

    # Real universes, which Swift rebuilds itself. 'rounded' says whether the
    # comparison points went through _scaled_triple (the app's path) or came
    # straight from ivs_to_stats (which spuriously crowns half-level Blades).
    owned = [IVS[(i * 1237 + 9) % 4096] for i in range(60)]
    owned += [(0, 0, 9), (0, 15, 15), (15, 15, 15), (0, 15, 15)]
    for species, league in [('Tinkaton', 'great'), ('Medicham', 'great'),
                            ('Aegislash (Blade)', 'great'),
                            ('Ninetales (Shadow)', 'great'),
                            ('Aegislash (Blade)', 'ultra'),
                            ('Tinkaton', 'master')]:
        base, cap = triple(species), iv.LEAGUE_CAPS[league]
        shadow = is_shadow(species)
        uni = iv.all_iv_stats(species, *base, MAX_LEVEL, cap, shadow)
        for rounded in (True, False):
            if rounded:
                pts = [iv._scaled_triple(species, *o, *base, MAX_LEVEL, cap,
                                         shadow) for o in owned]
                badges = iv.pareto_badges([hit(p) for p in pts], uni,
                                          points=pts)
            else:
                hits = [{'stats': iv.ivs_to_stats(
                    *o, 1, **base_kwargs(species), max_level=MAX_LEVEL,
                    max_cp=cap, shadow=shadow)} for o in owned]
                badges = iv.pareto_badges(hits, uni)
            out['species'].append({
                'species': species, 'base': base, 'shadow': shadow,
                'max_cp': cap, 'max_level': MAX_LEVEL, 'rounded': rounded,
                'owned': owned, 'badges': badges})
    return out


# -- (g) parse_csv ----------------------------------------------------------

HEAD = 'Name,Form,CP,Atk IV,Def IV,Sta IV,Level Min,Shadow/Purified,Lucky'
GHEAD = 'Name,Gender,Form,CP,Atk IV,Def IV,Sta IV,Level Min,Shadow/Purified,Lucky'
GOOD = 'Azumarill,,1500,8,15,15,40,0,0'
BOM = '\ufeff'
MALE, FEMALE = '\u2642', '\u2640'


def row(name='X', form='', cp='100', a='1', d='2', s='3', level='20',
        shadow='0', lucky='0'):
    return ','.join([name, form, cp, a, d, s, level, shadow, lucky])


def doc(*rows, head=HEAD, eol='\n'):
    return eol.join((head,) + rows) + eol


# (name, text) or (name, text, text without the torn rows). The third form is
# for input on which Python's parse_csv RAISES; the port must instead keep
# exactly the rows Python keeps from the repaired text.
CSV_CASES = [
    ('empty file', ''),
    ('bom only', BOM),
    ('header only', doc()),
    ('valid row, no bom', doc(GOOD)),
    ('valid row, bom', BOM + doc(GOOD)),
    ('double bom hides the Name column', BOM + BOM + doc(GOOD)),
    ('crlf', BOM + doc(GOOD, row('Y'), eol='\r\n')),
    ('lone cr', doc(GOOD, row('Y'), eol='\r')),
    ('no trailing newline', doc(GOOD)[:-1]),
    ('blank lines', doc('', GOOD, '', '', row('Y'), '')),
    ('blank first line', '\n' + doc(GOOD)),
    ('gender column', doc(
        f'Oinkologne,{FEMALE},,1498,0,15,14,23,0,0',
        f'Oinkologne, {MALE} ,,1498,0,15,14,23,0,0',
        'Oinkologne,,,1498,0,15,14,23,0,0',
        'Oinkologne,F,,1498,0,15,14,23,0,0',
        f'Oinkologne,{MALE}\ufe0f,,1498,0,15,14,23,0,0', head=GHEAD)),
    ('missing gender column', doc(GOOD)),
    ('form map', doc(*[row('Mon', form, shadow=sh) for form in
                       list(iv.FORM_MAP) + ['SomeNewForm', ' Alola ', 'alola']
                       for sh in '01'])),
    ('shadow and lucky flags', doc(*[
        row(f'S{i}', shadow=sh, lucky=lu) for i, (sh, lu) in enumerate(
            [('0', '0'), ('1', '0'), ('2', '0'), ('', ''), (' 1 ', ' 1'),
             ('1.0', '01'), ('0', '1')])])),
    ('bad rows between good ones', doc(
        GOOD, row(a='16'), row(a='-1'), row(d='16'), row(s='16'),
        row(cp='0'), row(cp='-5'), row(cp='not_a_number'), row(cp='1500.0'),
        row(cp=''), row(level=''), row(level='abc'), row(a=''), '   ',
        row('Last'))),
    ('integer spellings', doc(
        row('spaces', cp=' 100 ', a=' 1'), row('plus', cp='+100', a='+1'),
        row('minus zero', a='-0'), row('leading zeros', cp='00100', a='01'),
        row('underscore', cp='1_500'), row('bad underscore', cp='1__500'),
        row('trailing underscore', cp='100_'),
        row('leading underscore', cp='_100'), row('sign underscore', cp='+_1'),
        row('double sign', cp='+-5'), row('hex', cp='0x10'),
        row('exponent', cp='1e3'), row('inner space', cp='1 0'),
        row('arabic digits', cp='\u0661\u0662'),
        row('superscript', cp='\u00b2'), row('nbsp', cp='\u00a0100\u2003'),
        row('zwsp', cp='\u200b100'), row('separator', cp='\x1c100'),
        row('separator and nbsp', cp='\x1c100\u00a0'))),
    ('float spellings', doc(*[row(f'L{i}', level=lv) for i, lv in enumerate(
        ['20', '20.5', ' 20.5 ', '20.', '.5', '.', '+20', '-3', '-0', '2e1',
         '2E+1', '2e', 'e1', '1_0.5', '1_.5', '1._5', '1e1_0', '0x14',
         '0x1p3', 'nan', 'NaN', '-nan', 'nan(1)', 'inf', '-Infinity',
         'infinit', '1e999', '1e-999', '20,5', '\u0662\u0660', '1 2',
         '0.1', '\x1f20', '\x1f20\u00a0', '123456789012345678901234567890'])])),
    ('quoting', doc(
        '"Mr. Mime",,100,1,2,3,20,0,0', '"a,b",,100,1,2,3,20,0,0',
        '"say ""hi""",,100,1,2,3,20,0,0', 'mid"quote",,100,1,2,3,20,0,0',
        '"tail"x"y",,100,1,2,3,20,0,0', '"two\r\nlines",,100,1,2,3,20,0,0',
        ' "lead",,100,1,2,3,20,0,0', '"q","","100","1","2","3","20","1","1"')),
    ('quoted header', '"Name","Form",' + HEAD.split(',', 2)[2] + '\n'
     + GOOD + '\n'),
    ('unterminated quote', doc(GOOD, '"open,,100,1,2,3,20,0,0', row('Y'))),
    ('unterminated quote in last field',
     doc(GOOD, 'Y,,100,1,2,3,20,0,"1')[:-1]),
    ('missing required column', 'Name,CP\nAzumarill,1500\n'),
    ('missing lucky column', doc('X,,100,1,2,3,20,0',
                                 head=HEAD.rsplit(',', 1)[0])),
    ('padded header name', doc(GOOD, head=HEAD.replace('CP', ' CP'))),
    ('wrong case header', doc(GOOD, head=HEAD.lower())),
    ('extra columns and fields', doc(GOOD + ',z,extra,more',
                                     head=HEAD + ',Notes')),
    ('reordered columns', doc(
        '0,1,20,3,2,1,100,Alola,Vulpix',
        head=','.join(reversed(HEAD.split(','))))),
    ('duplicate column, last wins', doc(GOOD + ',777', GOOD + ',',
                                        head=HEAD + ',CP')),
    ('duplicate column, short row', doc(GOOD, head=HEAD + ',CP')),
    ('row cut before level', doc(GOOD, 'Azumarill,,14', 'A',
                                 'A,,100,1,2,3', row('Y'))),
    ('whitespace', doc(row('  Azumarill  ', '  '), row('\u00a0X\u3000'),
                       row('\u200bX'), row('\x1fX\x85'))),
    ('accented names stay as written', doc(row('Flab\u00e9b\u00e9'),
                                           row('Flabe\u0301be\u0301'))),
    ('empty name', doc(row(''))),
    ('torn after level', doc(GOOD, 'Torn,,100,1,2,3,20', row('Y')),
     doc(GOOD, row('Y'))),
    ('torn after shadow', doc(GOOD, 'Torn,,100,1,2,3,20,0'), doc(GOOD)),
    ('torn before a late name column',
     doc(',100,1,2,3,20,0,0,X', ',100,1,2,3,20,0,0',
         head='Form,CP,Atk IV,Def IV,Sta IV,Level Min,Shadow/Purified,'
              'Lucky,Name'),
     doc(',100,1,2,3,20,0,0,X',
         head='Form,CP,Atk IV,Def IV,Sta IV,Level Min,Shadow/Purified,'
              'Lucky,Name')),
]


def parse(text):
    with tempfile.TemporaryDirectory() as tmp:
        path = pathlib.Path(tmp) / 'case.csv'
        path.write_bytes(text.encode('utf-8'))
        return iv.parse_csv(str(path))


def data_row_count(text):
    text = text.removeprefix(BOM)
    return sum(1 for _ in csv.DictReader(io.StringIO(text, newline='')))


def csv_golden():
    cases = []
    for name, text, *repaired in CSV_CASES:
        raises = None
        if repaired:
            try:
                parse(text)
            except Exception as e:  # recorded, not hidden
                raises = type(e).__name__
            assert raises, f'{name}: expected parse_csv to raise'
        mons = parse(repaired[0] if repaired else text)
        for m in mons:
            m['species'] = iv.get_species_name(m['name'], m['form'],
                                               m['is_shadow'])
            m['level'] = repr(m['level'])  # a string: may be nan or inf
        cases.append({'name': name, 'text': text, 'python_raises': raises,
                      'mons': mons,
                      'skipped': data_row_count(text) - len(mons)})
    return cases


# -- species index (duplicate names) ----------------------------------------

def index_golden():
    def mon(name, *stats):
        return {'speciesName': name,
                'baseStats': dict(zip(('atk', 'def', 'hp'), stats))}
    synthetic = {'pokemon': [mon('Twin', 1, 2, 3), mon('Other', 4, 5, 6),
                             mon('Twin', 7, 8, 9)]}
    cases = []
    for name, gm in (('frozen', None), ('last duplicate wins', synthetic)):
        if gm is None:
            index = INDEX
        else:
            iv.load_gamemaster = lambda gm=gm: gm
            index = iv.get_pokemon_index()
            iv.load_gamemaster = lambda: GAMEMASTER
        cases.append({'name': name,
                      'gamemaster': None if gm is None else json.dumps(gm),
                      'index': {k: [v['atk'], v['def'], v['hp']]
                                for k, v in sorted(index.items())}})
    return cases


def main():
    write('cpm.json', cpm_golden())
    write('compute_cp.json', compute_cp_golden())
    write('cp_to_level.json', cp_to_level_golden())
    write('ivs_to_stats.json', ivs_to_stats_golden())
    write('rank_tables.json', rank_tables_golden())
    write('pareto_badges.json', pareto_golden())
    write('parse_csv.json', csv_golden())
    write('species_index.json', index_golden())


if __name__ == '__main__':
    main()
