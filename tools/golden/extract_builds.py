#!/usr/bin/env python3
"""Write the native app's bundled builds from what pogodives.com publishes.

    python3 tools/golden/extract_builds.py

A build is a region of IV spreads whose every member wins the same matchups;
each dive page's "Which one to build?" section shows two or three. The site
publishes what that section shows as one JSON file per dive and moveset; see
pogodives.py for the contract. Rules are copied from there; see rule_text.

Input: the live site, for the primary moveset of every Great and Ultra dive;
cup dives are left out. The files are for the leagues' level cap, 50 in both.
Output: a resource of BattleCore. Same files on the site, same bytes.

Stops, and writes nothing, if a manifest or file is of an unknown version, if
a file differs from its manifest entry or its numbers disagree with each
other, if the files come from more than one simulator or gamemaster, or if a
.pgdx file on the site is from another simulation than the builds.
"""
import base64
import concurrent.futures
import gzip
import json
import math
import pathlib
import re
import sys

sys.dont_write_bytecode = True

import pogodives  # noqa: E402

HERE = pathlib.Path(__file__).resolve().parent
REPO = HERE.parents[1]
PACKAGE = REPO / 'native' / 'Packages' / 'BattleCore'
GAMEMASTER = (PACKAGE / 'Tests' / 'BattleCoreTests' / 'Goldens'
              / 'gopvpsim_gamemaster.json')
OUTPUT = (PACKAGE / 'Sources' / 'BattleCore' / 'Targets' / 'Resources'
          / 'bundled_builds.json')
LEAGUES = ('great', 'ultra')
LEVEL_CAP = 50  # of both; the files only say that it is the league's
SCENARIOS = [f'{a}v{b}' for a in range(3) for b in range(3)]
PRESETS = {'flat': SCENARIOS, 'even': ['0v0', '1v1', '2v2'],
           'one_one': ['1v1']}
# What the pages call them.
ROLES = {'primary': 'Build 1 (primary)', 'fork': 'Build 2 (fork)',
         'rank1': 'Build 3 (bulk)', 'wide': 'Build 1 wide'}
MODE = 'pvpoke:pogodives'  # what the section's numbers are about
# As in SpeciesTable.
VARIANTS = {'Minior (Core only)': 'Minior (Core)'}


def species_ids():
    ids = {}
    for mon in json.loads(GAMEMASTER.read_text('utf-8'))['pokemon']:
        if 'duplicate' not in mon.get('tags', ()):
            ids[mon['speciesName']] = mon['speciesId']
    return ids


def index_of(iv):
    a, d, s = iv
    return a * 256 + d * 16 + s


def app_mask(members):
    """The site has the first spread in a byte's highest bit, the app in its
    lowest."""
    data = base64.b64decode(members, validate=True)
    assert len(data) == 512
    return bytes(int(f'{byte:08b}'[::-1], 2) for byte in data)


def rule_text(rule):
    """The rule as the page prints it, but with no number that shuts out
    members: "Def >= 144.48" for Shadow Golisopod in Ultra League is 144.4799
    and misses 11. 34 others have 144.4793, so it takes four decimals.
    """
    text = rule['text']
    printed = re.findall(r'[<>]= [\d.]+', text)
    if rule['terms']:
        assert len(printed) == len(rule['terms'])
        for old, term in zip(printed, rule['terms']):
            down = term['op'] == '>='
            number, value = float(old[3:]), term['value']
            if number > value if down else number < value:
                value = (math.floor if down else math.ceil)(value * 10000) / 10000
                text = text.replace(old, f'{term["op"]} {value:.4f}')
                print(f'rule corrected: {old} to {value:.4f}')
    return text


def region(source, masks, role, name):
    """What a build and a family have in common."""
    mask = app_mask(source['members'])
    assert int.from_bytes(mask, 'little').bit_count() == source['size']
    if mask not in masks:
        masks.append(mask)
    sure = source['guaranteed']
    assert sure['all_shields'] == len(sure['cells'])
    out = {'role': role, 'name': name, 'size': source['size'],
           'mask': masks.index(mask), 'sure': sure['all_shields']}
    rule = source['rule']
    if rule:
        off = [rule['n_extra'], rule['n_missing']]
        assert rule['exact'] == (off == [0, 0])
        assert rule['n_rule'] == source['size'] + off[0] - off[1]
        out['rule'] = rule_text(rule)
        if any(off):
            out['rule_off'] = off
        if rule['steps']:
            out['steps'] = [[s['hp'], s['def_shortest']]
                            for s in rule['steps']]
    return out


def build(source, masks, preset, cells):
    out = region(source, masks, source['role'], ROLES[source['role']])
    sure, best = source['guaranteed'], source['best_member']
    assert sure['in_preset'] == sum(
        cells[i]['scenario'] in preset['scenarios'] for i in sure['cells'])
    assert sure['material'] == sum(cells[i]['material'] for i in sure['cells'])
    index = index_of(best['iv'])
    assert masks[out['mask']][index // 8] >> index % 8 & 1
    assert best['level'] <= LEVEL_CAP
    return {**out, 'sure_counted': sure['in_preset'],
            'sure_material': sure['material'],
            'sure_all_modes': sure['all_modes'], 'modes': sure['n_modes'],
            'best': [index, best['wins'], best['denominator']]}


def convert(entry, content):
    """One page of the resource. Nothing if no preset has a build."""
    file = pogodives.document(content, 'pogodives-which-build', 1,
                              entry['url'])
    for key in ('slug', 'species', 'shadow', 'league', 'cup', 'stamps',
                'simulated_at'):
        assert file[key] == entry[key], key
    assert file['moveset']['index'] == entry['moveset_index']
    assert file['moveset']['label'] == entry['moveset_label']
    assert file['mode'] == MODE and file['scenarios'] == SCENARIOS
    assert file['level_cap'] == {'variant': 'default', 'max_level': None}
    assert file['n_spreads'] == 4096
    assert file['sp_rank1']['level'] <= LEVEL_CAP
    cells = file['cells']
    assert len(cells) == file['n_decision_cells']
    masks, presets = [], {}
    for preset in file['presets']:
        assert preset['scenarios'] == PRESETS[preset['key']]
        assert preset['n_decision_cells'] == sum(
            c['scenario'] in preset['scenarios'] for c in cells)
        if not preset['builds']:
            continue
        roles = [b['role'] for b in preset['builds']]
        assert roles[0] == 'primary' and len(set(roles)) == len(roles)
        assert 'wide' not in roles
        wide = [preset['wide']] if preset['wide'] else []
        builds = [build(b, masks, preset, cells)
                  for b in preset['builds'] + wide]
        families = []
        for f in (file['families'][i] for i in preset['families']):
            iv = f['seed']['iv']
            families.append(
                {**region(f, masks, f['seed']['kind'],
                          'Family around {}/{}/{}'.format(*iv)),
                 'seed': index_of(iv)})
        presets[preset['key']] = {
            'label': preset['label'],
            'decisions_counted': preset['n_decision_cells'], 'builds': builds,
            **({'families': families} if families else {})}
    return presets and {
        'dive_species': file['species'], 'shadow': file['shadow'],
        'moveset': file['moveset']['label'],
        'page': entry['page'].removesuffix('/index.html'),
        # A date and no more: the time is that of an unnamed time zone.
        'simulated': file['simulated_at'] and file['simulated_at'][:10],
        'opponents': file['n_opponents'],
        'decisions': file['n_decision_cells'],
        'decisions_material': file['n_material_cells'], 'presets': presets,
        'masks': [base64.b64encode(mask).decode() for mask in masks]}


def main():
    def plain(entries):
        return {(e['league'], e['slug']): e for e in entries
                if e['league'] in LEAGUES and pogodives.is_plain(e)}

    entries = plain(pogodives.published_builds())
    dives = plain(e for e in pogodives.published_dives()
                  if e['variant'] == 'default')
    for key, entry in entries.items():
        if key not in dives or pogodives.simulation(
                entry) != pogodives.simulation(dives[key]):
            sys.exit(f'{entry["url"]} and the .pgdx file of {key} are not of '
                     'one simulation')
    without = sorted(dives[key]['slug'] for key in dives.keys() - entries)
    stamps = {pogodives.stamps(e) for e in entries.values()}
    if len(stamps) != 1:
        sys.exit(f'mixed vintages (engine, gamemaster): {sorted(stamps)}')
    (engine, gamemaster), = stamps
    held = json.loads(GAMEMASTER.read_text('utf-8'))['gopvpsim_hash']
    if held != gamemaster:
        sys.exit(f'The dives used gamemaster {gamemaster}, but the species '
                 f'ids come from {held}')

    # A variant comes after the species that it stands for.
    wanted = sorted(entries.values(), key=lambda e: (
        LEAGUES.index(e['league']), e['species'] in VARIANTS, e['species'],
        e['shadow']))
    with concurrent.futures.ThreadPoolExecutor(4) as pool:
        contents = list(pool.map(lambda e: pogodives.fetch(e['url'], e),
                                 wanted))
    ids = species_ids()
    leagues = {league: {} for league in LEAGUES}
    for entry, content in zip(wanted, contents):
        try:
            page = convert(entry, content)
        except AssertionError as error:
            raise ValueError(f'{entry["url"]} disagrees with itself or its '
                             'contract') from error
        if not page:
            without.append(entry['slug'])
            continue
        name = VARIANTS.get(entry['species'], entry['species'])
        key = ids[name + ' (Shadow)' if entry['shadow'] else name]
        # Two dives can be of one gamemaster species (Minior's variant).
        leagues[entry['league']].setdefault(key, []).append(page)

    result = {
        'format': 'gobattlekit-builds', 'version': 2,
        'vintage': {'engine_hash': engine, 'gamemaster_hash': gamemaster,
                    'level_cap': LEVEL_CAP, 'mode': MODE},
        'without_builds': without, 'leagues': leagues}
    text = json.dumps(result, separators=(',', ':'), ensure_ascii=True,
                      allow_nan=False) + '\n'
    OUTPUT.write_text(text, encoding='ascii')
    print(f'{OUTPUT.name}: {len(text)} bytes, '
          f'{len(gzip.compress(text.encode(), mtime=0))} gzipped; '
          f'{ {k: len(v) for k, v in leagues.items()} } species; '
          f'dives without builds: {without or "none"}')
    dates = [e['simulated_at'] or 'unknown' for e in wanted]
    print('simulated', min(dates), 'to', max(dates))


if __name__ == '__main__':
    main()
