#!/usr/bin/env python
"""Write the BattleCore golden files for targets, matching and search strings.

    .venv/bin/python tools/golden/generate_target_goldens.py

The oracle is this repo's Python app: iv_checker, thresholds, user_thresholds
and search_strings. Inputs are default_thresholds.toml, the sample CSV and the
committed Goldens/gopvpsim_gamemaster.json and gopvpsim_evolution.json; no
network, no user cache. Same inputs, same bytes.

The level cap is passed explicitly wherever the Python takes one (all of it
does), and is 51, the app's hardcoded value, or 50. The Python's shadow defense
is always 5/6, so Swift must compare with ShadowDefense.legacyFiveSixths.

Two things differ from what the Python app does on a phone, both checked below:
- evolution lines are gopvpsim's, as in Swift, not the app's own generator's,
  which misses some lines;
- a Pokemon that reaches a target species along two lines (Squirtle is on the
  way to Blastoise and to Blastoise (Mega), both by way of Wartortle) gives the
  same hit twice in Python. Repeats are removed here.
"""
import json
import pathlib
import sys
import tempfile

REPO = pathlib.Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / 'src'))

from gobattlekit.data import evolution_lines, fetcher  # noqa: E402
from gobattlekit.data import iv_checker as iv  # noqa: E402
from gobattlekit.data import search_strings as ss  # noqa: E402
from gobattlekit.data import thresholds as th  # noqa: E402
from gobattlekit.data import user_thresholds as ut  # noqa: E402

GOLDENS = (REPO / 'native' / 'Packages' / 'BattleCore' / 'Tests'
           / 'BattleCoreTests' / 'Goldens')
SAMPLE = REPO / 'docs' / 'appstore' / 'sample_pokegenie.csv'
GAMEMASTER = json.loads((GOLDENS / 'gopvpsim_gamemaster.json').read_text())
LINES = json.loads((GOLDENS / 'gopvpsim_evolution.json').read_text())[0]['lines']
BUNDLED = th.load_bundled_thresholds()
CAPS = (51, 50)
LEAGUES = ('great', 'ultra', 'master')


def use_gamemaster(gm):
    """Make the app's functions run on this gamemaster, with empty caches."""
    iv.load_gamemaster = fetcher.load_gamemaster = lambda: gm
    for cache in (iv._rank_cache, iv._qualifying_cache, iv._iv_stats_cache,
                  ss._dex_cache, ss._qualifying_cache):
        cache.clear()


def write(name, payload):
    text = json.dumps(payload, separators=(',', ':'), ensure_ascii=True,
                      allow_nan=False)
    (GOLDENS / name).write_text(text + '\n', encoding='ascii')
    print(f'{name}: {len(text) + 1} bytes')


def plain(spec):
    """The spec with the fields the Swift tests decode, all present."""
    return {'attack': spec.get('attack', 0), 'defense': spec.get('defense', 0),
            'stamina': spec.get('stamina', 0), 'ivs': spec.get('ivs'),
            'onlytop': spec.get('onlytop'), 'class': spec.get('class'),
            'source': spec.get('source'), 'desc': spec.get('desc')}


def whole_floats_as_ints(spec):
    """Swift does not keep 145 and 145.0 apart; it always writes 145."""
    return {k: int(v) if isinstance(v, float) and v.is_integer() else v
            for k, v in spec.items()}


# -- (a) every bundled target -------------------------------------------------

def search(species, league, targets, max_level):
    r = ss.build_search_string(species, league, targets, max_level=max_level)
    if r is None:
        return None
    return {'string': r['string'], 'qualifying': r['qualifying_count'],
            'matched': r['matched_count'],
            'bars': [sorted(b) for b in r['buckets']]}


def bundled_golden():
    index = iv.get_pokemon_index()
    out = []
    for species, leagues in BUNDLED.items():
        base = index[species]
        for league in LEAGUES:
            targets = leagues.get(league.capitalize())
            if targets is None:
                continue
            group = {'species': species, 'league': league,
                     'sources': leagues.get('sources'),
                     'all': [search(species, league, targets, lv)
                             for lv in CAPS], 'targets': []}
            for name, t in targets.items():
                link = ss.build_pvpivs_url(species, league, t)
                group['targets'].append({
                    'name': name, 'spec': plain(t),
                    'class': th.target_class(t),
                    'summary': ut.format_spec_summary(whole_floats_as_ints(t)),
                    'text': ut.format_threshold_text(
                        species, league.capitalize(), name,
                        whole_floats_as_ints(t)),
                    'url': link and link['url'],
                    'search': [search(species, league, {name: t}, lv)
                               for lv in CAPS],
                    # [rank, attack, defense, stamina IV] of the best ten
                    'best': [[q[:4] for q in iv.qualifying_ivs(
                        species, base['atk'], base['def'], base['hp'], t,
                        max_level=lv, max_cp=iv.LEAGUE_CAPS[league],
                        top_n=10)] for lv in CAPS]})
            out.append(group)
    return {'caps': CAPS, 'groups': out}


# -- (b) search strings and links beyond the bundled targets ------------------

def small_gamemaster():
    def mon(dex, name, sid, *stats):
        entry = {'speciesName': name, 'speciesId': sid,
                 'baseStats': dict(zip(('atk', 'def', 'hp'), stats))}
        return entry if dex is None else {'dex': dex, **entry}
    return {'pokemon': [
        mon(122, 'Mr. Mime', 'mr_mime', 192, 205, 120),
        mon(83, "Farfetch'd", 'farfetchd', 124, 115, 141),
        mon(137, 'Porygon2', 'porygon2', 198, 180, 198),
        mon(137, 'Porygon2 (Shadow)', 'porygon2_shadow', 198, 180, 198),
        mon(29, 'Nidoran\u2640', 'nidoran_female', 86, 89, 146),
        mon(669, 'Flab\u00e9b\u00e9', 'flabebe', 108, 120, 127),
        mon(618, 'Stunfisk (Galarian)', 'stunfisk_galarian', 144, 171, 240),
        mon(334, 'Altaria (Shadow)', 'altaria_shadow', 141, 201, 181),
        mon(439, 'Mime (Jr)', 'mime_jr', 125, 142, 85),
        mon(964, 'Palafin_hero', 'palafin_hero', 330, 150, 225),
        mon(None, 'No. Number', 'no_number', 100, 100, 100),
        mon(6, 'Charizard (Mega X)', 'charizard_mega_x', 273, 213, 186),
        mon(1, 'A (Form (Odd))', 'a_form_odd', 100, 100, 100),
        mon(150, 'Mewtwo', 'mewtwo', 300, 182, 214),
    ]}


ANY = {'attack': 0, 'defense': 0, 'stamina': 0}


def extra_search_golden():
    gm = small_gamemaster()
    use_gamemaster(gm)
    names = [m['speciesName'] for m in gm['pokemon']]
    cases = [(name, 'great', {'Any': ANY}) for name in names]
    mon = 'Stunfisk (Galarian)'
    cases += [(mon, league, t) for league, t in [
        ('great', {'T': {'ivs': [[15, 15, 0], [15, 15, 15]]}}),
        ('great', {'T': {'ivs': [[0, 0, 0], [6, 1, 11], [15, 11, 15]]}}),
        ('great', {'T': {'ivs': []}}),
        ('great', {'T': {'ivs': [[0, 15, 15]]}, 'U': {'ivs': [[5, 10, 14]]}}),
        ('great', {'T': {'onlytop': 25}}), ('great', {'T': {'onlytop': 0}}),
        ('great', {'T': {'onlytop': 1}}), ('great', {'T': {'onlytop': 4096}}),
        ('ultra', {'T': {**ANY, 'onlytop': 25}}),
        ('master', {'T': {'attack': 125.5}}),
        ('great', {'T': {'attack': 99999}}), ('great', {}),
        ('great', {'T': {'attack': 'high'}}),
        ('great', {'T': {'ivs': 5}}), ('great', {'T': {'ivs': [1, 2, 3]}}),
        ('great', {'T': {'onlytop': [10]}}), ('great', {'T': 'not a target'}),
        ('great', {'T': {'attack': 'high'}, 'Good': {'defense': 130}}),
        ('great', {'T': {'attack': None}}),
        ('great', {'T': {'typo': 5, 'defense': 135}}),
    ]]
    cases += [('Altaria (Shadow)', 'great', {'T': t}) for t in [
        {'attack': 121.3}, {'defense': 100.3}, {'onlytop': 100},
        {'attack': 112, 'defense': 118.25, 'stamina': 120}]]
    out = []
    for species, league, targets in cases:
        for lv in CAPS:
            out.append({'species': species, 'league': league,
                        'targets': json.dumps(targets), 'max_level': lv,
                        'result': search(species, league, targets, lv)})
    links = []
    for species, league, t in [(n, 'great', {'defense': 100}) for n in names] + [
            (mon, lg, t) for lg in LEAGUES for t in [
                ANY, {}, {'attack': 100}, {'attack': 100.5, 'stamina': 138},
                {'defense': 141.66, 'stamina': 138}, {'stamina': 100.0},
                {'attack': 0.001}, {'attack': 120.005, 'defense': 99.996},
                {'onlytop': 25}, {'onlytop': 0}, {'ivs': []},
                {'ivs': [[0, 15, 15]], 'defense': 100}]] + [
            ('Altaria (Shadow)', 'great', t) for t in [
                ANY, {'attack': 121.3, 'defense': 100.3, 'stamina': 90},
                {'attack': 0.006}, {'attack': 0.001}, {'defense': 0.001},
                {'attack': 120, 'onlytop': 7}]]:
        link = ss.build_pvpivs_url(species, league, t)
        links.append({'species': species, 'league': league,
                      'target': json.dumps(t), 'url': link and link['url'],
                      'shadow': bool(link and link['shadow'])})
    use_gamemaster(GAMEMASTER)
    return {'gamemaster': json.dumps(gm), 'searches': out, 'links': links}


# -- (c) check_thresholds, end to end -----------------------------------------

HEAD = 'Name,Form,Gender,CP,Atk IV,Def IV,Sta IV,Level Min,Shadow/Purified,Lucky'
MALE, FEMALE = '\u2642', '\u2640'


def row(name, ivs=(0, 15, 15), level=10, form='', gender='', shadow=0, cp=500):
    return ','.join(map(str, [name, form, gender, cp, *ivs, level, shadow, 0]))


def doc(*rows):
    return '\n'.join((HEAD,) + rows) + '\n'


def every_bundled_species():
    """Rows for each bundled species and each species that evolves into it."""
    names = dict.fromkeys(BUNDLED)
    for line in LINES.values():
        if any(m in BUNDLED for m in line):
            names.update(dict.fromkeys(line))
    rows = []
    for i, name in enumerate(names):
        shadow = name.endswith(' (Shadow)')
        name = name.removesuffix(' (Shadow)')
        for k, level in enumerate((1, 12.5, 20)):
            n = (i * 1237 + k * 911 + 9) % 4096
            rows.append(row(name, (n // 256 % (4 * k + 4), n // 16 % 16, n % 16),
                            level, shadow=int(shadow)))
        rows.append(row(name, (0, 15, 15), shadow=int(shadow)))
        rows.append(row(name, (15, 15, 15), shadow=int(shadow)))
    return doc(*rows)


def user(text_or_dict):
    return json.dumps(text_or_dict)


GEN = {'class': 'generated'}
CHECKS = [
    # name, targets (None: bundled), csv text, league, hide generated,
    # targets without what makes the Python raise
    ('sample', None, SAMPLE.read_text('utf-8-sig'), 'great', False),
    ('sample hidden', None, SAMPLE.read_text('utf-8-sig'), 'great', True),
    ('sample ultra', None, SAMPLE.read_text('utf-8-sig'), 'ultra', False),
    ('sample master', None, SAMPLE.read_text('utf-8-sig'), 'master', False),
    ('all species', None, every_bundled_species(), 'great', False),
    ('all species hidden', None, every_bundled_species(), 'great', True),
    ('all species ultra', None, every_bundled_species(), 'ultra', False),
    ('all species master', None, every_bundled_species(), 'master', True),
    ('gender', user({'Oinkologne': {'Great': {'M': ANY}},
                     'Oinkologne (Female)': {'Great': {'F': ANY}},
                     'Azumarill': {'Great': {'A': ANY}}}), doc(*[
        row(name, (i, 15, 15), form=form, gender=g)
        for name, form in [('Lechonk', ''), ('Oinkologne', ''),
                           ('Oinkologne', 'Female'), ('Marill', '')]
        for i, g in enumerate([MALE, FEMALE, '', '?'])]), 'great', False),
    ('branches', user({
        'Vaporeon': {'Great': {'V': ANY, 'high': {'attack': 110}}},
        'Umbreon': {'Great': {'U': ANY}}, 'Espeon': {'Ultra': {'E': ANY}},
        'Gallade': {'Great': {'G': ANY}}, 'Gardevoir': {'Great': {'W': ANY}}}),
     doc(row('Eevee'), row('Eevee', (15, 0, 3)), row('Umbreon'), row('Espeon'),
         row('Ralts'), row('Kirlia'), row('Kirlia', shadow=1), row('Gallade')),
     'great', False),
    ('mid evolution', user({
        'Sealeo': {'Great': {'S': ANY}}, 'Wartortle': {'Great': {'W': ANY}},
        'Venusaur': {'Great': {'V': ANY}}}),
     doc(row('Spheal'), row('Sealeo'), row('Walrein'), row('Squirtle'),
         row('Wartortle'), row('Blastoise'), row('Bulbasaur'),
         row('Ivysaur', (3, 4, 5))), 'great', False),
    ('own targets first, in any league', user({
        'Dragonite': {'Great': {'D': ANY}}, 'Dragonair': {'Ultra': {'U': ANY}},
        'Azumarill': {'Great': {'Z': ANY}}, 'Marill': {}}),
     doc(row('Dratini'), row('Dragonair'), row('Dragonite'), row('Marill'),
         row('Azurill')), 'great', False),
    ('own generated targets', user({
        'Marill': {'Great': {'M': {**ANY, **GEN}}},
        'Azumarill': {'Great': {'Z': ANY, 'Y': {**ANY, **GEN}}}}),
     doc(row('Marill'), row('Azurill'), row('Azumarill')), 'great', False),
    ('own generated targets hidden', user({
        'Marill': {'Great': {'M': {**ANY, **GEN}}},
        'Azumarill': {'sources': 'x', 'Ultra': {}, 'Great': {
            'Z': ANY, 'Y': {**ANY, **GEN}, 'bad': {'attack': 'x', **GEN},
            'odd class': {'class': 'other'}}}}),
     doc(row('Marill'), row('Azurill'), row('Azumarill')), 'great', True),
    ('shadow', user({
        'Ninetales (Shadow)': {'Great': {'any': ANY, 'atk': {'attack': 115},
                                         'def': {'defense': 115},
                                         'top': {'onlytop': 200}}},
        'Ninetales': {'Great': {'any': ANY, 'atk': {'attack': 115},
                                'def': {'defense': 115}}}}),
     doc(*[row(n, ivs, shadow=s) for n in ('Vulpix', 'Ninetales')
           for ivs in ((0, 15, 15), (15, 0, 0), (4, 15, 13)) for s in (0, 1, 2)],
         row('Vulpix', form='Alola', shadow=1)), 'great', False),
    ('levels', user({'Azumarill': {'Great': {'Z': ANY}, 'Master': {'M': ANY}}}),
     doc(*[row('Azumarill', (8, 15, 15), lv, cp=700) for lv in
           (1, 20.25, 39.5, 40, 45.5, 46, 50, 50.5, 51, 51.5, 0, -1, 'nan',
            'inf')], *[row('Azumarill', (0, 15, 15), lv) for lv in (50, 51)]),
     'great', False),
    ('levels without a CP cap', user({'Azumarill': {'Master': {'M': ANY}}}),
     doc(*[row('Azumarill', (8, 15, 15), lv) for lv in (1, 50, 50.5, 51)]),
     'master', False),
    ('key presence', user({'Azumarill': {'Great': {
        'no keys': {}, 'empty ivs': {'ivs': []}, 'top 0': {'onlytop': 0},
        'top 1': {'onlytop': 1}, 'top 300': {'onlytop': 300},
        'top 300.7': {'onlytop': 300.7}, 'ivs': {'ivs': [[0, 15, 15]]},
        'ivs and floor': {'ivs': [[0, 15, 15]], 'attack': 200},
        'metadata': {'class': 'expert', 'source': 's', 'desc': 'd'},
        'infinite floor': {'attack': float('inf')},
        'nan floor': {'defense': float('nan')},
        'negative floor': {'attack': -5}}}}),
     doc(row('Azumarill'), row('Azumarill', (8, 15, 15)), row('Marill')),
     'great', False),
    ('malformed targets', user({'Azumarill': {'sources': 'x', 'Great': {
        'text floor': {'attack': '1'}, 'null floor': {'defense': None},
        'list floor': {'stamina': [1]}, 'ivs number': {'ivs': 5},
        'ivs flat': {'ivs': [1, 2, 3]}, 'ivs null': {'ivs': None},
        'ivs of texts': {'ivs': ['abc']}, 'top text': {'onlytop': '5'},
        'top null': {'onlytop': None}, 'top list': {'onlytop': [10]},
        'unknown key': {'atack': 500}, 'odd class': {'class': 7},
        'good': ANY}}}), doc(row('Azumarill')), 'great', False),
    ('targets that are not objects', '{"Azumarill": {"Great": {"a": 5, '
     '"b": "text", "c": null, "d": [1], "good": {"attack": 0}}}}',
     doc(row('Azumarill')), 'great', False,
     {'Azumarill': {'Great': {'good': {'attack': 0}}}}),
    ('a league that is not an object', '{"Azumarill": {"Great": 5}, '
     '"Medicham": {"Great": {"good": {}}}}',
     doc(row('Azumarill'), row('Medicham')), 'great', False,
     {'Azumarill': {'Great': {}}, 'Medicham': {'Great': {'good': {}}}}),
    ('unknown species', user({'Nobody': {'Great': {'N': ANY}},
                              'Azumarill': {'Great': {'Z': ANY}}}),
     doc(row('Nobody'), row('Azumarill'), row('Azumarill', form='Odd'),
         row('Azumarill', shadow=1)), 'great', False),
    ('malformed rows', user({'Azumarill': {'Great': {'Z': ANY}}}),
     doc(row('Azumarill'), row('Azumarill', (16, 0, 0)),
         row('Azumarill', cp=0), row('Azumarill', level='x'), 'Azumarill,,',
         '', row('Azumarill', (1, 2, 3))), 'great', False),
    ('blade', user({'Aegislash (Blade)': {'Great': {
        'any': ANY, 'top': {'onlytop': 2000}, 'atk': {'attack': 160}}}}),
     doc(*[row('Aegislash', (n // 256, n // 16 % 16, n % 16), 8 + i % 3,
               form='Blade')
           for i, n in enumerate(range(9, 4096, 97))], row('Honedge')),
     'great', False),
]


def badges_for(species, hits, league, max_level):
    """As IVCheckerScreen._pareto_badges_for, with the level cap explicit."""
    b = iv.get_pokemon_index()[species]
    base = (b['atk'], b['def'], b['hp'])
    cap = iv.LEAGUE_CAPS[league]
    shadow = hits[0]['mon']['is_shadow']
    points = [iv._scaled_triple(species, h['mon']['atk_iv'], h['mon']['def_iv'],
                                h['mon']['sta_iv'], *base, max_level, cap,
                                shadow) for h in hits]
    return iv.pareto_badges(
        hits, iv.all_iv_stats(species, *base, max_level, cap, shadow),
        points=points)


def asks_for_rank(targets):
    return any(isinstance(t, dict) and isinstance(t.get('onlytop'), (int, float))
               for t in targets.values())


def check(targets, csv_text, league, max_level, lines):
    with tempfile.TemporaryDirectory() as tmp:
        path = pathlib.Path(tmp) / 'case.csv'
        path.write_text(csv_text, encoding='utf-8')
        # The same row objects as in the results, to find a hit's row by.
        mons = iv.parse_csv(str(path))
        original, iv.parse_csv = iv.parse_csv, lambda _: mons
        try:
            found = iv.check_thresholds(str(path), targets, league=league,
                                        max_level=max_level,
                                        evolution_lines=lines)
        finally:
            iv.parse_csv = original
    position = {id(m): i for i, m in enumerate(mons)}
    results, repeats = {}, 0
    for species, hits in sorted(found.items()):
        unique = list({id(h['mon']): h for h in hits}.values())
        repeats += len(hits) - len(unique)
        for h in unique:  # gopvpsim's lines have such crossings; Swift skips
            assert h['mon']['is_shadow'] == species.endswith(' (Shadow)')
        # Python also ranks for an 'onlytop' it cannot read; Swift does not.
        ranked = asks_for_rank(targets[species][league.capitalize()])
        results[species] = [
            {'row': position[id(h['mon'])], 'species': h['csv_species'],
             'matched': h['matched'],
             'rank': h['stats'].get('rank') if ranked else None,
             'level': h['stats']['level'], 'cp': h['stats']['cp'],
             'stats': [h['stats'][k] for k in ('attack', 'defense', 'stamina')],
             'badge': badge}
            for h, badge in zip(unique, badges_for(species, unique, league,
                                                   max_level))]
    return results, repeats


def checks_golden():
    app_lines = evolution_lines.generate_evolution_lines(GAMEMASTER)
    out, repeated, only_gopvpsim = [], set(), set()
    for name, text, csv_text, league, hide, *repaired in CHECKS:
        raises = None
        targets = BUNDLED if text is None else json.loads(text)
        if repaired:
            try:
                check(targets, csv_text, league, 51, LINES)
            except Exception as e:  # recorded, not hidden
                raises = type(e).__name__
            assert raises, f'{name}: expected check_thresholds to raise'
            targets = repaired[0]
        if hide:
            targets = th.drop_generated_targets(
                targets, 'default' if text is None else 'user')
        for lv in CAPS:
            results, repeats = check(targets, csv_text, league, lv, LINES)
            if repeats:
                repeated.add(name)
            by_app, _ = check(targets, csv_text, league, lv, app_lines)
            for species, hits in results.items():
                if hits != by_app.get(species):
                    only_gopvpsim.add(species)
            assert set(by_app) <= set(results)
            out.append({'name': name, 'targets': text, 'csv': csv_text,
                        'league': league, 'hide_generated': hide,
                        'max_level': lv, 'python_raises': raises,
                        'results': results})
    print('  repeated hits removed in:', sorted(repeated))
    print('  more hits than with the app\'s own lines:', sorted(only_gopvpsim))
    assert only_gopvpsim == {'Aegislash (Blade)', 'Malamar (Mega)',
                             'Oinkologne (Female)'}, only_gopvpsim
    return out


# -- (d) the share formats ----------------------------------------------------

def one(spec, species='Azumarill', league='Great', name='X'):
    """A JSON fragment; `spec` is JSON text."""
    return f'{{"{species}": {{"{league}": {{"{name}": {spec}}}}}}}'


JSON_CASES = [
    'not json', '', '   ', '[]', '{}', '5', 'null', '["Azumarill"]',
    'GoBattleKit Threshold v1', '{"A": {"Great": {"X": {}}}} trailing',
    "{'A': 1}", '{"A": {"Great": {"X": {}},}}', '\ufeff{}',
    '{"A": 5}', '{"A": {}}', '{"A": {"Great": {}}}', '{"A": {"Great": []}}',
    one('{}'), one('{}', league='great'), one('{}', league='GREAT'),
    one('{}', league='uLTRA'), one('{}', league='Holiday'),
    one('{}', league=' great'), one('{}', name=' '), one('{}', name=''),
    one('{}', name=' padded '), one('{}', species=''),
    one('{}', species='Nobody'), one('5'), one('null'), one('[]'),
    one('{"attack": 0, "defense": 145.1, "stamina": 138}'),
    one('{"attack": 1e2, "defense": 1.5E+2, "stamina": 13.9}'),
    one('{"attack": "122"}'), one('{"attack": null}'), one('{"attack": true}'),
    one('{"attack": -1}'), one('{"attack": -0.0}'), one('{"defense": [1]}'),
    one('{"attack": NaN}'), one('{"defense": Infinity}'),
    one('{"stamina": -Infinity}'), one('{"stamina": 1e999}'),
    one('{"atack": 1}'), one('{"zeta": 1, "Beta": 2, "alpha": 3}'),
    one('{"Attack": 1}'),
    one('{"onlytop": 0}'), one('{"onlytop": 25}'), one('{"onlytop": 25.9}'),
    one('{"onlytop": 0.5}'), one('{"onlytop": -1}'), one('{"onlytop": "5"}'),
    one('{"onlytop": Infinity}'), one('{"onlytop": false}'),
    one('{"ivs": [[0, 15, 15], [1, 2, 3]]}'), one('{"ivs": []}'),
    one('{"ivs": null}'), one('{"ivs": [[16, 0, 0]]}'),
    one('{"ivs": [[-1, 0, 0]]}'), one('{"ivs": [[1, 2]]}'),
    one('{"ivs": [[1, 2, 3, 4]]}'), one('{"ivs": [1, 2, 3]}'),
    one('{"ivs": [[1.0, 2, 3]]}'), one('{"ivs": [["1", 2, 3]]}'),
    one('{"ivs": [[1, 2, 3], [1, 2, 99]]}'), one('{"ivs": {"a": 1}}'),
    one('{"class": "expert"}'), one('{"class": "generated"}'),
    one('{"class": null}'), one('{"class": "user"}'), one('{"class": ""}'),
    one('{"class": 5}'), one('{"class": ["expert"]}'),
    one('{"source": "s", "desc": "d"}'), one('{"source": "  ", "desc": ""}'),
    one('{"source": " s ", "desc": null}'), one('{"source": 5}'),
    one('{"desc": ["d"]}'),
    one('{"source": "\\u00e9 \\ud83d\\ude00 \\"q\\" \\\\ \\/ \\n\\t"}'),
    one('{"attack": 1, "attack": 2}'),
    '{"B": {"ultra": {"2": {"attack": 1}, "1": {}}, "Great": {"z": {}}}, '
    '"A": {"Master": {"m": {"ivs": [[15, 15, 15]], "onlytop": 3}}}}',
    '{"A": {"Great": {"ok": {}, "bad": {"attack": -1}}}}',
    '{"A": {"Great": {"ok": {}}}, "B": {"Little": {"x": {}}}}',
    ' {"A"\n:\t{"Great"\r\n: { "x" : { } } } } ',
    one('{"attack": 01}'), one('{"attack": 1.}'), one('{"attack": +1}'),
    one('{"attack": .5}'), one('{"source": "a\tb"}'),
]

V1 = 'GoBattleKit Threshold v1'


def v1(drop=(), extra=(), eol='\n', **fields):
    f = {'Species': 'Azumarill', 'League': 'Great', 'Name': 'X', 'Attack': '0',
         'Defense': '145.1', 'Stamina': '138', 'OnlyTop': '0', **fields}
    return eol.join([V1] + [f'{k}: {v}' for k, v in f.items() if k not in drop]
                    + list(extra))


TEXT_CASES = [
    '', 'hello', 'GoBattleKit Threshold v2\nSpecies: A', V1, v1(),
    '\n\n  ' + v1() + '\n\n', v1(eol='\r\n'), v1(eol='\r'),
    v1(eol='\u2028'), v1(eol='\n\n'), v1(eol='\n   '),
    v1(extra=['Future: line', 'no colon here']),
    *[v1(drop=[k]) for k in ('Species', 'League', 'Name', 'Attack', 'Defense',
                             'Stamina', 'OnlyTop')],
    v1(League='great'), v1(League='MASTER'), v1(League='Little'),
    v1(League='Great League'), v1(League=''), v1(Name=''), v1(Species=''),
    v1(Name='with: colon'), v1(Name='Fl\u00e9 \u2640'),
    *[v1(**{k: v}) for k in ('Attack', 'Stamina', 'OnlyTop')
      for v in ('inf', 'nan', '-1', '-0.5', 'x', '', '1e2', '12.75', '1_0',
                '0x10', ' 7 ', '1e999')],
    v1(Ivs='[[0, 15, 14], [1, 15, 11]]'), v1(Ivs='[]'), v1(Ivs=''),
    v1(Ivs='[[0, 15]]'), v1(Ivs='0/15/15'), v1(Ivs='[[0, 15, 16]]'),
    v1(Ivs='null'), v1(Class='expert'), v1(Class='generated'), v1(Class=''),
    v1(Class='user'), v1(Class='Expert'), v1(Source='https://a.b/c: d'),
    v1(Source=''), v1(Desc='ignored'), v1(extra=['Name: later wins']),
    v1(species='lower'),
]

FORMAT_CASES = [
    {}, ANY, {'attack': 110.5, 'defense': 145, 'stamina': 138},
    {'onlytop': 20}, {'attack': 100, 'onlytop': 5},
    {'ivs': [[0, 15, 14]]}, {'ivs': [[0, 15, 14], [1, 15, 11]], 'defense': 99.9},
    {'class': 'generated', 'source': 'a: b', 'desc': 'not in the text'},
    {'attack': 0.1, 'defense': 1234.5678901234567, 'stamina': 1},
]


def outcome(parse, text):
    try:
        entries = parse(text)
    except ValueError as e:
        message = str(e)
        if message.startswith('Not valid JSON'):
            message = 'Not valid JSON.'  # the rest is Python's own wording
        return {'text': text, 'error': message, 'entries': None}
    return {'text': text, 'error': None, 'entries': [
        {'species': s, 'league': lg.lower(), 'name': n, 'spec': plain(spec)}
        for s, lg, n, spec in entries]}


def sharing_golden():
    formats = []
    for spec in FORMAT_CASES:
        text = ut.format_threshold_text('Azumarill', 'Ultra', 'N', spec)
        formats.append({'spec': plain(spec), 'text': text,
                        'summary': ut.format_spec_summary(spec),
                        'reread': outcome(lambda t: [ut.parse_threshold_text(t)],
                                          text)['entries'][0]['spec']})
    return {'json': [outcome(ut.parse_threshold_json, t) for t in JSON_CASES],
            'text': [outcome(lambda t: [ut.parse_threshold_text(t)], t)
                     for t in TEXT_CASES],
            'format': formats}


def main():
    use_gamemaster(GAMEMASTER)
    write('target_bundled.json', bundled_golden())
    write('target_searches.json', extra_search_golden())
    write('target_checks.json', checks_golden())
    write('target_sharing.json', sharing_golden())


if __name__ == '__main__':
    main()
