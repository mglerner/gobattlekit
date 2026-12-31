#!/usr/bin/env python
"""Write the BattleCore golden files for game data, quizzes and the cache policy.

    .venv/bin/python tools/golden/generate_quiz_goldens.py

The oracle is the real Python app: data/gamemaster.py, data/effectiveness.py,
data/fetcher.py. Input is
the committed quiz_gamemaster.json and quiz_rankings_*.json. No network, no user
cache. Same inputs, same bytes.

    --refresh-snapshot   first rewrite those inputs from gopvpsim's cache in
                         ~/Documents/gopvpsim_cache, which is only read. It must
                         be the gamemaster of gopvpsim_gamemaster.json.

quiz_manifest.json records the date and hashes of the source files.
"""
import argparse
import datetime
import hashlib
import io
import itertools
import json
import logging
import os
import pathlib
import sys
import tempfile
import types
import urllib.error
import urllib.request
from unittest import mock

REPO = pathlib.Path(__file__).resolve().parents[2]
sys.path[:0] = [str(REPO / 'src'), str(REPO)]

from tests._toga_stub import install_toga_stub  # noqa: E402
install_toga_stub()

from gobattlekit.data import effectiveness, fetcher, gamemaster  # noqa: E402

GOLDENS = (REPO / 'native' / 'Packages' / 'BattleCore' / 'Tests'
           / 'BattleCoreTests' / 'Goldens')
SOURCE = pathlib.Path.home() / 'Documents' / 'gopvpsim_cache'
LEAGUES = ('great', 'ultra', 'master')
MOVE_FIELDS = ('moveId', 'name', 'energy', 'energyGain', 'turns')
RANKING_FIELDS = ('speciesId', 'speciesName', 'rating', 'moveset')


def write(name, payload):
    text = json.dumps(payload, separators=(',', ':'), ensure_ascii=True,
                      allow_nan=False)
    (GOLDENS / name).write_text(text + '\n', encoding='ascii')
    print(f'{name}: {len(text) + 1} bytes')


def read(name):
    return json.loads((GOLDENS / name).read_text('ascii'))


# -- the frozen inputs --------------------------------------------------------

def trimmed(entries, fields):
    return '[\n' + ',\n'.join(
        json.dumps({k: e[k] for k in fields if k in e}, ensure_ascii=True)
        for e in entries) + '\n]'


def refresh_snapshot():
    raw = {k: (SOURCE / f'{k}.json').read_bytes()
           for k in ('gamemaster', *LEAGUES)}
    gm = json.loads(raw['gamemaster'])
    assert gm['timestamp'] == read('gopvpsim_gamemaster.json')['timestamp']
    (GOLDENS / 'quiz_gamemaster.json').write_text(
        f'{{"timestamp": {json.dumps(gm["timestamp"])}, "moves": '
        + trimmed(gm['moves'], MOVE_FIELDS) + '}\n', encoding='ascii')
    for league in LEAGUES:
        (GOLDENS / f'quiz_rankings_{league}.json').write_text(
            trimmed(json.loads(raw[league]), RANKING_FIELDS) + '\n',
            encoding='ascii')
    (GOLDENS / 'quiz_manifest.json').write_text(json.dumps({
        'note': 'PvPoke files as cached by gopvpsim, trimmed to the fields '
                'the quizzes read. Hashes are of the untrimmed files.',
        'gamemaster_timestamp': gm['timestamp'],
        'files': {k: {
            'cached_on': datetime.date.fromtimestamp(
                (SOURCE / f'{k}.json').stat().st_mtime).isoformat(),
            'sha256': hashlib.sha256(raw[k]).hexdigest()} for k in raw}},
        indent=1) + '\n', encoding='ascii')


def use_data(moves, rankings):
    """Make get_moves() and get_rankings() run on this data."""
    gamemaster.load_gamemaster = lambda: {'moves': moves}
    gamemaster.load_rankings = lambda league: rankings[league]


# -- moves, rankings, charging ------------------------------------------------

def fast(mid, gain=8, turns=2, **extra):
    return {'moveId': mid, 'name': mid.title(), 'energy': 0,
            'energyGain': gain, 'turns': turns, **extra}


def charged(mid, energy=50):
    return {'moveId': mid, 'name': mid.title(), 'energy': energy,
            'energyGain': 0, 'turns': 1}


def without(entry, key):
    return {k: v for k, v in entry.items() if k != key}


def moves_golden(snapshot):
    cases = [('snapshot', None), ('malformed', [
        fast('OK'), charged('HIT'), without(fast('NO_ID'), 'moveId'),
        without(fast('NO_GAIN'), 'energyGain'),
        without(charged('NO_COST'), 'energy'),
        {**fast('NULL_GAIN'), 'energyGain': None},
        without(fast('FAST_WITHOUT_COST'), 'energy'),
        charged('NOTHING', 0), fast('NEGATIVE', -5),
        fast('TWICE', 3), fast('TWICE', 4)]), ('none', [])]
    out = []
    for name, moves in cases:
        use_data(snapshot if moves is None else moves, {})
        with mock.patch.object(gamemaster.logger, 'warning') as warning:
            fasts, chargeds = gamemaster.get_moves()
        out.append({
            'name': name,
            'gamemaster': None if moves is None
            else json.dumps({'moves': moves}),
            'fast': {k: [m['name'], m['energyGain'], m['turns']]
                     for k, m in sorted(fasts.items())},
            'charged': {k: [m['name'], m['energy']]
                        for k, m in sorted(chargeds.items())},
            'skipped': warning.call_args.args[1] if warning.called else 0})
    return out


def rankings_golden(rankings):
    def mon(sid, rating):
        return {'speciesId': sid, 'speciesName': sid.title(),
                'rating': rating, 'moveset': ['F', 'A', 'B']}
    ties = [mon(f'm{i}', (i * 7) % 5) for i in range(130)]
    malformed = [
        mon('a', 700), without(mon('none', 0), 'rating'), mon('text', 'high'),
        'not even a dict', mon('yes', True), mon('null', None), None, 3,
        mon('half', 700.5), mon('b', 900), without(mon('bare', 1), 'moveset')]
    out = []
    for name, entries in [(lg, None) for lg in LEAGUES] + [
            ('ties', ties), ('malformed', malformed), ('empty', [])]:
        use_data([], {name: rankings[name] if entries is None else entries})
        top = gamemaster.get_rankings(name)
        out.append({'name': name,
                    'entries': None if entries is None else json.dumps(entries),
                    'top': [m['speciesId'] for m in top]})
    return out


def charging_golden(snapshot):
    def attempt(function, *args):
        try:
            return function(*args)
        except ValueError:  # no positive energy on one side
            return None

    def table(fasts, chargeds):
        ids = sorted(chargeds)
        return {'charged': ids, 'fast': {f: {
            'first': [str(attempt(gamemaster.counters_to_charge, f, c, fasts,
                                  chargeds)) for c in ids],
            'sequence': [attempt(gamemaster.charge_sequence, f, c, fasts,
                                 chargeds) for c in ids]}
            for f in sorted(fasts)}}

    use_data(snapshot, {})
    real = table(*gamemaster.get_moves())
    # Energies PvPoke does not have now: gain above cost, zero, 20 against 21.
    grid = table({str(g): {'energyGain': g} for g in range(-1, 25)},
                 {str(c): {'energy': c} for c in range(-1, 101)})
    return {'snapshot': real, 'grid': grid}


# -- timing and types ---------------------------------------------------------

def timing_golden():
    return {'table': [[yours, theirs, pattern] for (yours, theirs), pattern
                      in gamemaster.OPTIMAL_TIMING.items()],
            'patterns': [{'pattern': p,
                          'text': gamemaster.format_timing_pattern(p)}
                         for p in gamemaster.ALL_TIMING_PATTERNS]}


def types_golden():
    table = effectiveness.effectiveness
    types = list(table)
    assert all(list(row) and set(row) == set(types) for row in table.values())
    return {'types': types,
            'table': [[table[a][d] for d in types] for a in types],
            'words': [[value, words] for value, words
                      in effectiveness.effectiveness_to_words.items()]}


# -- cache policy -------------------------------------------------------------

NOW = 1_000_000_000
OLD_TAGS = {'etag': '"old"', 'last_modified': 'Mon'}
NEW_TAGS = {'ETag': '"new"', 'Last-Modified': 'Tue'}
DAY = fetcher.CACHE_TTL


def cache_case(name, age, content, answers, tags=None, save_fails=False):
    """Run fetcher._fetch_json on a cache file `age` seconds old (None: no
    file). `answers` are (status, body, headers), one per request; past the end
    the network is down."""
    requests, pending = [], list(answers)

    def urlopen(request, **_):
        requests.append([request.get_header('If-none-match'),
                         request.get_header('If-modified-since')])
        if not pending:
            raise OSError('no network')
        status, body, headers = pending.pop(0)
        if status != 200:
            raise urllib.error.HTTPError('x', status, 'm', None, io.BytesIO())
        response = mock.MagicMock()
        response.read.return_value = body.encode()
        response.headers = headers
        response.__enter__.return_value = response
        response.__exit__.return_value = False
        return response

    replace = os.replace

    def failing_replace(src, dst):
        if save_fails:
            raise OSError('disk full')
        replace(src, dst)

    with tempfile.TemporaryDirectory() as tmp:
        folder = pathlib.Path(tmp)
        cache, meta = folder / 'great.json', folder / 'great.meta.json'
        if age is not None:
            cache.write_text(content)
            os.utime(cache, (NOW - age, NOW - age))
            if tags:
                meta.write_text(json.dumps(tags))
        fetcher._parsed_cache.clear()
        with mock.patch.object(fetcher, 'CACHE_DIR', folder), \
                mock.patch.object(fetcher, 'time',
                                  types.SimpleNamespace(time=lambda: NOW)), \
                mock.patch.object(urllib.request, 'urlopen', urlopen), \
                mock.patch.object(os, 'replace', failing_replace):
            try:
                served = json.dumps(fetcher._fetch_json('great'))
            except fetcher.NoDataError:
                served = None
        after = None
        if cache.exists():
            mtime = cache.stat().st_mtime
            after = {'text': cache.read_text(),
                     # Python's own writes carry the real clock.
                     'age': age if age is not None and mtime == NOW - age
                     else 0,
                     'tags': fetcher._read_validators(meta)}
    return {'name': name, 'age': age, 'content': content, 'tags': tags or {},
            'answers': [{'status': s, 'body': b, 'etag': h.get('ETag'),
                         'last_modified': h.get('Last-Modified')}
                        for s, b, h in answers],
            'save_fails': save_fails,
            'served': served, 'requests': requests, 'after': after}


def cache_golden():
    old, new, bad = '{"v": "old"}', '{"v": "new"}', '{not json'
    ok = (200, new, NEW_TAGS)
    ages = [('fresh', 5), ('just fresh', DAY - 1), ('exactly a day', DAY),
            ('stale', DAY + 10), ('from the future', -50)]
    cases = [cache_case(f'{name}, {what}', age, old, answers, tags)
             for (name, age), (what, answers), tags in itertools.product(
                 ages, [('200', [ok]), ('304', [(304, '', {})]),
                        ('offline', []), ('500', [(500, '', {})])],
                 [None, OLD_TAGS])
             if tags or what != '304']  # 304 needs a conditional request
    cases += [
        cache_case('nothing cached, 200', None, None, [ok]),
        cache_case('nothing cached, offline', None, None, []),
        cache_case('nothing cached, 404', None, None, [(404, '', {})]),
        cache_case('nothing cached, unreadable body', None, None,
                   [(200, '<html>', NEW_TAGS)]),
        cache_case('only an etag', DAY, old, [(304, '', {})], {'etag': '"e"'}),
        cache_case('stale, unreadable body', DAY, old,
                   [(200, '<html>', NEW_TAGS)], OLD_TAGS),
        cache_case('stale, 200 without validators', DAY, old, [(200, new, {})],
                   OLD_TAGS),
        cache_case('corrupt and fresh, 200', 5, bad, [ok], OLD_TAGS),
        cache_case('corrupt and fresh, offline', 5, bad, [], OLD_TAGS),
        cache_case('corrupt and stale, 200', DAY, bad, [ok], OLD_TAGS),
        cache_case('corrupt and stale, offline', DAY, bad, [], OLD_TAGS),
        cache_case('corrupt and stale, 304 then 200', DAY, bad,
                   [(304, '', {}), ok], OLD_TAGS),
        cache_case('stale, disk full', DAY, old, [ok], OLD_TAGS,
                   save_fails=True),
        cache_case('nothing cached, disk full', None, None, [ok],
                   save_fails=True)]
    return {'time_to_live': DAY, 'cases': cases}


# -----------------------------------------------------------------------------

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--refresh-snapshot', action='store_true')
    if parser.parse_args().refresh_snapshot:
        refresh_snapshot()
    logging.disable(logging.CRITICAL)  # failures are provoked on purpose
    moves = read('quiz_gamemaster.json')['moves']
    rankings = {lg: read(f'quiz_rankings_{lg}.json') for lg in LEAGUES}
    write('quiz_moves.json', moves_golden(moves))
    write('quiz_top100.json', rankings_golden(rankings))
    write('quiz_charging.json', charging_golden(moves))
    write('quiz_timing.json', timing_golden())
    write('quiz_types.json', types_golden())
    write('quiz_cache.json', cache_golden())


if __name__ == '__main__':
    main()
