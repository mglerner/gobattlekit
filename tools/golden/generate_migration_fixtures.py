#!/usr/bin/env python
"""Write the BattleCore migration fixtures: files as the Python app leaves them.

    .venv/bin/python tools/golden/generate_migration_fixtures.py

The files are written by the app's own data modules, with HOME pointed at a
temporary folder. Damage that the app itself does not cause on purpose (a cut
file, a hand-edited one) is then applied to those bytes. What the app reads
back from the same files is stored beside them as the expected result.

Each fixture is one Goldens/migration_<case>.json:
  files       path below the container -> {text | base64, modified, sha256}
  evolution_lines   the app's lines that involve a species of the case
  expected    see expect()
Output is deterministic (same bytes on every run).
"""
import base64
import hashlib
import json
import os
import pathlib
import shutil
import sys
import tempfile

REPO = pathlib.Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / 'src'))
GOLDENS = (REPO / 'native' / 'Packages' / 'BattleCore' / 'Tests'
           / 'BattleCoreTests' / 'Goldens')

HOME = pathlib.Path(tempfile.mkdtemp(prefix='gobattlekit_migration_'))
os.environ['HOME'] = str(HOME)  # before the import: CACHE_DIR is set there

from gobattlekit.data import evolution_lines as evo  # noqa: E402
from gobattlekit.data import fetcher, iv_checker as iv  # noqa: E402
from gobattlekit.data import preferences, user_thresholds as ut  # noqa: E402
from gobattlekit.data.thresholds import EVOLUTION_LINES  # noqa: E402

CACHE = fetcher.CACHE_DIR
assert CACHE == HOME / 'Documents' / 'gobattlekit_cache', CACHE
INBOX = HOME / 'Documents' / 'Inbox'
T0 = 1_780_000_000  # any time in 2026, in Unix seconds

HEADER = ('Index,Name,Form,Pokemon Number,Gender,CP,HP,Atk IV,Def IV,Sta IV,'
          'IV Avg,Level Min,Level Max,Quick Move,Charge Move,Charge Move 2,'
          'Scan Date,Catch Date,Weight,Height,Lucky,Shadow/Purified,Favorite,'
          'Dust')


def pokegenie(rows, end='\n'):
    """An export with the columns the app reads and some it ignores. The
    others are from memory, not from a real export. rows: name, form, gender,
    cp, ivs, level, shadow, lucky."""
    lines = [HEADER]
    for i, (name, form, gender, cp, (a, d, s), level, shadow, lucky) in \
            enumerate(rows, 1):
        avg = round((a + d + s) / 0.45, 1)
        lines.append(f'{i},{name},{form},1,{gender},{cp},100,{a},{d},{s},{avg},'
                     f'{level},{level},Bubble,"Ice Beam",,6/1/2026 10:00:00,'
                     f'5/{i % 28 + 1}/2026,,,{lucky},{shadow},0,0')
    return (end.join(lines) + end).encode('utf-8')


ROWS = [
    ('Azumarill', 'Normal', '\u2642', 1490, (0, 15, 15), '40.0', 0, 0),
    ('Azumarill', 'Normal', '\u2640', 1490, (0, 15, 15), '40.0', 0, 0),
    ('Marill', '', '\u2642', 300, (1, 14, 15), '20.5', 0, 1),
    ('Ninetales', 'Alola', '\u2640', 1498, (0, 14, 13), '26.5', 0, 0),
    ('Ninetales', 'Normal', '\u2642', 1477, (3, 15, 12), '25.0', 1, 0),
    ('Weezing', 'Galar', '', 1500, (0, 15, 14), '27.0', 0, 0),
    ('Flab\u00e9b\u00e9', 'Red', '\u2640', 200, (5, 5, 5), '10.0', 0, 0),
    ('"Mr. Mime"', 'Galar', '', 900, (15, 15, 15), '15.0', 2, 0),
    ('Registeel', '', '', 1495, (15, 0, 7), '23.5', 0, 0),
]


# -- writing files the way the app does -------------------------------------

def save_export(data, modified):
    """app.py copies the shared file with copy2, which keeps its date."""
    source = HOME / 'shared.csv'
    source.write_bytes(data)
    os.utime(source, (modified, modified))
    CACHE.mkdir(parents=True, exist_ok=True)
    shutil.copy2(source, fetcher.SAVED_CSV)
    source.unlink()


def share(name, data, modified):
    INBOX.mkdir(parents=True, exist_ok=True)
    (INBOX / name).write_bytes(data)
    os.utime(INBOX / name, (modified, modified))


def manual(*entries):
    CACHE.mkdir(parents=True, exist_ok=True)
    for name, ivs, cp, level in entries:
        iv.append_user_generated(str(fetcher.USER_GENERATED_CSV), name, *ivs,
                                 cp, level)


def derived_caches():
    evo.save_evolution_lines({'Azumarill': EVOLUTION_LINES['Azumarill']})
    fetcher._write_validators(CACHE / 'gamemaster.meta.json', {'ETag': '"x"'})


def typical_targets():
    ut.add_threshold('Azumarill', 'great', 'Bulky', 0.0, 143.0, 138, onlytop=10)
    ut.add_threshold('Ninetales (Shadow)', 'ultra', 'Default', 120.5, 0.0, 0,
                     desc='Wins the mirror')
    ut.add_threshold('Weezing (Galarian)', 'great', '\u2728 "best"', 0.0, 0.0,
                     150)
    ut.import_threshold_entries(ut.parse_threshold_json(json.dumps({
        'Registeel': {'great': {'Dive': {
            'attack': 98.61, 'defense': 200, 'stamina': 121, 'class':
            'generated', 'source': 'https://pogodives.com/registeel',
            'ivs': [[0, 15, 15], [1, 14, 15]]}}},
        'Florges': {'Master': {'Basic': {'attack': 0, 'defense': 249.99}}},
    })))
    ut.import_threshold_entries([ut.parse_threshold_text(
        'GoBattleKit Threshold v1\nSpecies: Flab\u00e9b\u00e9\nLeague: Great\n'
        'Name: Tiny\nAttack: 1\nDefense: 2.5\nStamina: 3\nOnlyTop: 0')])


def typical():
    derived_caches()
    typical_targets()
    preferences.set_pref('skip_intro_iv_checker', True)
    preferences.set_pref('skip_intro_type_quiz', False)
    preferences.set_pref('show_generated_targets', False)
    manual(('Ninetales (Shadow)', (0, 15, 15), 1450, 24.5),
           ('Weezing (Galarian)', (1, 2, 3), 1400, 25),
           ('Medicham', (5, 15, 15), 1500, 50),
           ('Medicham', (5, 15, 15), 1500, 50))
    save_export(pokegenie(ROWS), T0)


def large():
    names = sorted(n for line in EVOLUTION_LINES.values() for n in line)
    entries = []
    for i in range(300):
        league = ut.VALID_LEAGUES[i % 3]
        spec = {'attack': i / 7, 'defense': 100 + i / 3, 'stamina': i % 200}
        entries.append((names[i], league, f'Target {i % 5}', spec))
    ut.import_threshold_entries(entries)
    manual(*[(names[i * 3], (i % 16, 15 - i % 16, i * 7 % 16), 1000 + i,
              20 + i % 30 / 2) for i in range(40)])
    save_export(pokegenie(
        [(names[i].split(' (')[0], '', '\u2642\u2640'[i % 2], 10 + i,
          (i % 16, i // 16 % 16, i * 5 % 16), 1 + i % 99 / 2, i % 2, 0)
         for i in range(500)], end='\r\n'), T0)


def corrupt_thresholds():
    typical()
    data = ut.USER_THRESHOLDS_FILE.read_bytes()
    # An earlier damaged file that the app has already moved aside.
    ut.USER_THRESHOLDS_FILE.write_text('{"Azumarill": {"Great"')
    assert ut.load_user_thresholds() == {}
    ut.USER_THRESHOLDS_FILE.write_bytes(data[:len(data) // 2])


def malformed_thresholds():
    typical()
    data = ut.load_user_thresholds()
    data['Azumarill']['Great'].update({
        'typo': {'atack': 5},
        'nan floor': {'attack': float('nan'), 'defense': 0, 'stamina': 0},
        'infinite': {'attack': float('inf')},
        'text floor': {'attack': '120', 'defense': 0, 'stamina': 0},
        'negative': {'defense': -1},
        'empty ivs': {'ivs': []},
        'iv 16': {'ivs': [[0, 15, 16]]},
        'not an object': [1, None, True],
        'null': None,
        'floors only partly there': {'defense': 1e2},
    })
    data['Azumarill']['Little'] = {'x': {'attack': 1}}
    data['Azumarill']['great'] = {'lower case': {'attack': 1}}
    data['Medicham'] = {'Great': 'none', 'Ultra': {}}
    data['Swampert'] = 7
    data['Lanturn'] = {}
    assert ut.save_user_thresholds(data)
    preferences.set_pref('skip_intro_timing_quiz', 'yes')
    preferences.set_pref('from_the_future', True)
    # Hand-edited: repeated keys, of which json.loads takes the last.
    text = ut.USER_THRESHOLDS_FILE.read_text()
    text = text.replace('"Swampert": 7', '"Swampert": 7,\n  "Machamp": 1,\n'
                        '  "Machamp": {"Great": {"\\ud83d\\ude00": '
                        '{"attack": 1.50, "attack": 1.250}}}')
    ut.USER_THRESHOLDS_FILE.write_text(text)


def tmp_leftovers():
    typical()
    data = ut.load_user_thresholds()
    data['Azumarill']['Great']['Bulky']['defense'] = 144.0
    data['Medicham'] = {'Great': {'New': {'attack': 1, 'defense': 2,
                                          'stamina': 3}}}
    (CACHE / 'user_thresholds.json.tmp').write_text(json.dumps(data, indent=2))
    (CACHE / 'preferences.json.tmp').write_text('{"skip_intro_iv')
    (CACHE / 'evolution_lines.json.tmp').write_text('{')


def tmp_only():
    ut.add_threshold('Azumarill', 'great', 'First', 0.0, 143.0, 138)
    os.replace(ut.USER_THRESHOLDS_FILE, CACHE / 'user_thresholds.json.tmp')


def inbox_leftovers():
    typical()
    share('older.csv', pokegenie(ROWS[:1]), T0 - 50)
    share('newer.csv', pokegenie(ROWS[2:4]), T0 + 50)
    share('Newest.CSV', pokegenie(ROWS[4:8], end='\r\n'), T0 + 100)
    share('empty.csv', b'\xef\xbb\xbf' + HEADER.encode() + b'\n', T0 + 150)
    share('photo.csv', b'\xff\xd8\xff\xe0\x00', T0 + 200)
    share('notes.txt', b'not a CSV', T0 + 300)


def torn_csv():
    typical()
    for path, cut in ((fetcher.SAVED_CSV, 14), (fetcher.USER_GENERATED_CSV, 5)):
        data = path.read_bytes()
        path.write_bytes(data[:-cut])
    os.utime(fetcher.SAVED_CSV, (T0, T0))


def pre_evos():
    typical_targets()
    bulky = ut.load_user_thresholds()['Azumarill']['Great']['Bulky']
    ut.add_threshold('Dragonite', 'ultra', 'Default', 0.0, 150.0, 140)
    ut.add_threshold('Umbreon', 'great', 'Wall', 0.0, 0.0, 0)
    # The entries that the old import wrote.
    ut.import_threshold_entries([
        ('Azurill', 'Great', 'Bulky', bulky), ('Marill', 'Great', 'Bulky', bulky),
        ('Dratini', 'Ultra', 'Default',
         {'attack': 0, 'defense': 150, 'stamina': 140}),  # equal in Python
        ('Dragonair', 'Ultra', 'Default',
         {'attack': 0.0, 'defense': 150.0, 'stamina': 140}),
        ('Eevee', 'Great', 'Wall', {'attack': 0, 'defense': 0, 'stamina': 0}),
    ])
    # The user's own, which stay.
    ut.add_threshold('Marill', 'great', 'Mine', 0.0, 50.0, 60)
    ut.add_threshold('Marill', 'ultra', 'Bulky', 0.0, 143.0, 138, onlytop=10)
    ut.add_threshold('Dragonair', 'great', 'Default', 0.0, 150.0, 140)
    ut.add_threshold('Dratini', 'ultra', 'Other', 0.0, 150.0, 141)


# -- what the app reads back ------------------------------------------------

class Literal(str):
    """A number as it is written in the file."""


def canonical(value):
    if isinstance(value, Literal):
        return str(value)
    if isinstance(value, list):
        return '[' + ','.join(canonical(v) for v in value) + ']'
    if isinstance(value, dict):
        return '{' + ','.join(sorted(
            json.dumps(k) + ':' + canonical(v) for k, v in value.items())) + '}'
    return json.dumps(value)


def literal_loads(text):
    return json.loads(text, parse_int=Literal, parse_float=Literal,
                      parse_constant=Literal)


def entries(thresholds):
    """{key: value}, one per target or per thing in place of targets."""
    found = {}
    for species, leagues in thresholds.items():
        if not isinstance(leagues, dict):
            found[species, None, None] = leagues
            continue
        for league, names in leagues.items():
            if not isinstance(names, dict):
                found[species, league, None] = names
                continue
            for name, spec in names.items():
                found[species, league, name] = spec
    return found


def readable(key, spec):
    if key[2] is None or key[1] not in ut.VALID_LEAGUES:
        return False
    try:
        ut._validate_spec(spec, 'x')
        return True
    except ValueError:
        return False


def expect_targets():
    """Runs the app's own load and cleanup, as at launch."""
    if not ut.USER_THRESHOLDS_FILE.exists():
        return None
    text = ut.USER_THRESHOLDS_FILE.read_text()
    before = entries(ut.load_user_thresholds())
    if not ut.USER_THRESHOLDS_FILE.exists():
        return None  # moved aside as corrupt
    written = entries(literal_loads(text))
    ut.prune_propagated_pre_evos(EVOLUTION_LINES)
    after = entries(ut.load_user_thresholds())
    result = {'imported': [], 'unreadable': [], 'pruned': []}
    for key, spec in before.items():
        kind = ('unreadable' if not readable(key, spec)
                else 'imported' if key in after else 'pruned')
        result[kind].append(json.dumps(key, separators=(',', ':'))
                            + canonical(written[key]))
    return result


def expect_rows(path):
    """The app's reading of a CSV. It raises on some torn rows, and then the
    expected result is that of the file without its last row."""
    if not path.exists():
        return None
    raises = None
    try:
        mons = iv.parse_csv(str(path))
    except AttributeError as e:
        raises = type(e).__name__
        repaired = HOME / 'repaired.csv'
        repaired.write_bytes(path.read_bytes().rsplit(b'\n', 1)[0])
        mons = iv.parse_csv(str(repaired))
        repaired.unlink()
    rows = [json.dumps([m['name'], m['form'], m['cp'], m['atk_iv'],
                        m['def_iv'], m['sta_iv'], repr(m['level']),
                        m['is_shadow'], m['lucky'], m['gender'] or None],
                       separators=(',', ':')) for m in mons]
    return {'rows': rows, 'python_raises': raises}


def snapshot():
    files = {}
    for path in sorted((HOME / 'Documents').rglob('*')):
        if not path.is_file():
            continue
        data = path.read_bytes()
        try:
            content = {'text': data.decode('utf-8')}
        except UnicodeDecodeError:
            content = {'base64': base64.b64encode(data).decode()}
        in_inbox = path.parent == INBOX
        modified = (int(path.stat().st_mtime)
                    if in_inbox or path == fetcher.SAVED_CSV else T0)
        files[str(path.relative_to(HOME))] = {
            **content, 'modified': modified,
            'sha256': hashlib.sha256(data).hexdigest()}
    return files


def fixture(build, imported_from=None):
    shutil.rmtree(HOME / 'Documents', ignore_errors=True)
    build()
    files = snapshot()
    source = INBOX / imported_from if imported_from else fetcher.SAVED_CSV
    expected = {
        'imported_from': source.name if source.exists() else None,
        'imported': expect_rows(source),
        'manual': expect_rows(fetcher.USER_GENERATED_CSV),
        'preferences': {key: value for key, value
                        in sorted(preferences._load_all().items())
                        if key != 'from_the_future' and value != 'yes'},
        'targets': expect_targets(),
    }
    text = json.dumps(files)
    lines = {final: line for final, line in sorted(EVOLUTION_LINES.items())
             if any(json.dumps(json.dumps(m))[1:-1] in text for m in line)}
    write(f'migration_{build.__name__}.json',
          {'files': files, 'evolution_lines': lines, 'expected': expected})


# -- json.loads --------------------------------------------------------------

JSON_CASES = [
    '{}', '[]', ' [ 1 , 2 ] ', '1', '-0', '0.0', '1e5', '1E+05', '-1.5e-3',
    '01', '1.', '.5', '+1', '-', '1e', '1e+', '0x10', 'NaN', 'Infinity',
    '-Infinity', '-NaN', 'nan', 'True', 'true', 'nul', 'null', '"a', '"a"',
    '""', '"\\u00e9\u00e9"', '"\\ud83d\\ude00"', '"\\u12"', '"\\u12g4"',
    '"\\u+123"', '"\\x41"', '"\\/\\b\\f\\n\\r\\t\\"\\\\"', '"\t"', '"\x7f"',
    '"a\nb"', '[1,]', '[,1]', '[1 2]', '{"a":1,}', '{"a" 1}', '{a:1}',
    "{'a':1}", '{"a":1,"b":2,"a":3}', '{"\u00e9":1,"e\u0301":2}',
    '{"b":{"d":1,"c":[]},"a":""}', '[1]]', '[1] x', '', '  ', '\ufeff{}',
    '\u00a0[]', '\x0b[]', '[1]\r\n', '123456789012345678901234567890.10',
    '1e999', '{"a":[{"b":[null,true,false]}]}', '"\u2028"', '"\\u0000"',
    '[' * 150 + ']' * 150, '{"":0}', '{"a":}', '// x\n1', '-01', '- 1',
]


def json_golden():
    cases = []
    for text in JSON_CASES:
        try:
            result = canonical(literal_loads(text))
        except json.JSONDecodeError:
            result = None
        cases.append({'text': text, 'canonical': result})
    return cases


def write(name, payload):
    text = json.dumps(payload, separators=(',', ':'), ensure_ascii=True,
                      allow_nan=False)
    (GOLDENS / name).write_text(text + '\n', encoding='utf-8')
    print(f'{name}: {len(text) + 1} bytes')


def empty():
    derived_caches()


def main():
    try:
        for build in (empty, typical, large, corrupt_thresholds,
                      malformed_thresholds, tmp_leftovers, tmp_only, torn_csv,
                      pre_evos):
            fixture(build)
        fixture(inbox_leftovers, imported_from='Newest.CSV')
        write('python_json.json', json_golden())
    finally:
        shutil.rmtree(HOME)


if __name__ == '__main__':
    main()
