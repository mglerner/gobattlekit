#!/usr/bin/env python
"""Write native/App/Harness/LegacyFixture.swift, data folders of the Python app.

    .venv/bin/python tools/golden/generate_legacy_fixture.py

They are the `typical` and `malformed_thresholds` cases of the migration
goldens, for the screenshots and UI tests of what the app says about them. The
damaged one also gets a cut-off export and a leftover second file of targets.
"""
import json
import pathlib

NATIVE = pathlib.Path(__file__).resolve().parents[2] / 'native'
GOLDENS = NATIVE / 'Packages/BattleCore/Tests/BattleCoreTests/Goldens'
CACHE = 'Documents/gobattlekit_cache/'
WANTED = ('pokegenie_export.csv', 'user_generated.csv', 'preferences.json',
          'user_thresholds.json')


def texts(case):
    files = json.loads((GOLDENS / f'migration_{case}.json').read_text())['files']
    return {path: file['text'] for path, file in files.items() if 'text' in file}


def swift(name, files):
    rows = ''.join(f'    {json.dumps(path)}: {literal(text)},\n'
                   for path, text in sorted(files.items()))
    return f'let {name}: [String: String] = [\n{rows}]\n'


def literal(text):
    names = {'\n': '\\n', '\r': '\\r', '"': '\\"', '\\': '\\\\'}
    return '"' + ''.join(
        names.get(c) or (c if 32 <= ord(c) < 127 else f'\\u{{{ord(c):04X}}}')
        for c in text) + '"'


typical = {CACHE + name: texts('typical')[CACHE + name] for name in WANTED}
damaged = {CACHE + name: texts('malformed_thresholds')[CACHE + name]
           for name in WANTED}
export = CACHE + 'pokegenie_export.csv'
damaged[export] = texts('torn_csv')[export]
leftover = CACHE + 'user_thresholds.json.tmp'
damaged[leftover] = texts('tmp_leftovers')[leftover]
(NATIVE / 'App' / 'Harness' / 'LegacyFixture.swift').write_text(
    '// Written by tools/golden/generate_legacy_fixture.py from the migration'
    ' goldens. Nobody\'s real data.\n#if DEBUG\n'
    + swift('legacyFixture', typical) + '\n'
    + swift('legacyDamagedFixture', damaged) + '#endif\n', encoding='ascii')
