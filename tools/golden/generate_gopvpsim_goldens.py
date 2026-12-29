#!/usr/bin/env python
"""Write the BattleCore golden files whose oracle is gopvpsim.

    ../gopvpsim/.venv/bin/python tools/golden/generate_gopvpsim_goldens.py

gopvpsim (the repo behind pogodives.com) is the authority on game rules: level
caps, shadow multipliers, evolution lines, species ids. It is only read: its
functions are called and its published .pgdx files are decoded; nothing is
written there. generate_goldens.py, whose oracle is this repo's Python app, is
separate.

Everything is derived from the committed Goldens/gopvpsim_gamemaster.json, a
trimmed copy of the gamemaster that gopvpsim ran on, and from gopvpsim's .pgdx
exports of the SAME gamemaster (checked by hash). Same inputs, same bytes.

    --refresh-snapshot   first rewrite that copy from gopvpsim's cached
                         gamemaster (never from the network)
    --gopvpsim PATH      default: ../gopvpsim beside this repo

gopvpsim_manifest.json records the gopvpsim commit, the gamemaster and the
.pgdx files used.

Rank tables hold one base64 string per column: little-endian numbers, one per
spread, in ascending (attack, defense, stamina) IV order. Doubles are the exact
bits.
"""
import argparse
import base64
import hashlib
import json
import os
import pathlib
import struct
import subprocess
import sys

sys.dont_write_bytecode = True  # leave no .pyc files in gopvpsim
os.environ['GOPVPSIM_PIN_DATA_CACHE'] = '1'  # a stale cache is not refetched

REPO = pathlib.Path(__file__).resolve().parents[2]
GOLDENS = (REPO / 'native' / 'Packages' / 'BattleCore' / 'Tests'
           / 'BattleCoreTests' / 'Goldens')
SNAPSHOT = GOLDENS / 'gopvpsim_gamemaster.json'

parser = argparse.ArgumentParser()
parser.add_argument('--refresh-snapshot', action='store_true')
parser.add_argument('--gopvpsim', type=pathlib.Path,
                    default=REPO.parent / 'gopvpsim')
ARGS = parser.parse_args()
SIM = ARGS.gopvpsim.resolve()
sys.path[:0] = [str(SIM / 'src'), str(SIM / 'scripts')]

import gopvpsim  # noqa: E402
from gopvpsim import data, evolution_lines, pokemon  # noqa: E402
import meta_export  # noqa: E402
import sweep_cache  # noqa: E402


def write(name, payload):
    text = json.dumps(payload, separators=(',', ':'), ensure_ascii=True,
                      allow_nan=False)
    (GOLDENS / name).write_text(text + '\n', encoding='ascii')
    print(f'{name}: {len(text) + 1} bytes')


# -- the frozen gamemaster ----------------------------------------------------

def refresh_snapshot():
    cache = data.CACHE_DIR / 'gamemaster.json'
    assert cache.exists(), f'no cached gamemaster at {cache}'
    gm = json.loads(cache.read_text('utf-8'))
    entries = []
    for mon in gm['pokemon']:
        entry = {k: mon[k] for k in ('speciesId', 'speciesName', 'baseStats')}
        if 'duplicate' in mon.get('tags', ()):
            entry['tags'] = ['duplicate']
        if 'family' in mon:
            entry['family'] = mon['family']
        entries.append(json.dumps(entry, ensure_ascii=True))
    head = {'timestamp': gm['timestamp'],
            # Of the whole gamemaster, as stamped into the .pgdx files.
            'gopvpsim_hash': sweep_cache.gamemaster_hash(),
            'note': 'PvPoke gamemaster as cached by gopvpsim, trimmed to the '
                    'fields BattleCore reads. Rewritten only by '
                    'generate_gopvpsim_goldens.py --refresh-snapshot.'}
    SNAPSHOT.write_text(json.dumps(head)[:-1] + ',\n"pokemon": [\n'
                        + ',\n'.join(entries) + '\n]}\n', encoding='ascii')
    print(f'{SNAPSHOT.name}: {len(entries)} entries')


def use_gamemaster(gm):
    """Make every gopvpsim function run on this gamemaster."""
    for module in (data, evolution_lines, pokemon):
        module.load_gamemaster = lambda: gm
    gopvpsim.invalidate_caches()


# -- constants ----------------------------------------------------------------

def rules_golden():
    leagues = {}
    for name in ('great', 'ultra', 'master'):
        cap, best_buddy = pokemon.bestbuddy_caps(name)
        leagues[name] = {'cp': pokemon.LEAGUES[name].cp, 'max_level': cap,
                         'best_buddy_level': best_buddy}
    levels = [lv for lv in sorted(pokemon.CPM) if lv <= pokemon.MAX_CPM_LEVEL]
    return {'leagues': leagues,
            'levels': levels, 'cpm': [pokemon.CPM[lv] for lv in levels],
            'shadow_attack': pokemon.SHADOW_ATK_BONUS,
            'shadow_defense': pokemon.SHADOW_DEF_MULT}


# -- rank tables --------------------------------------------------------------

COLUMNS = {'rank': 'H', 'level_x2': 'B', 'cp': 'H', 'hp': 'H',
           'atk': 'd', 'def': 'd'}


def table(species, shadow, league, best_buddy, rows):
    """`rows` are ((attack, defense, stamina) IVs, column values) pairs."""
    rows = sorted(rows)
    assert [ivs for ivs, _ in rows] == [
        (a, d, s) for a in range(16) for d in range(16) for s in range(16)]
    out = {'species': species, 'shadow': shadow, 'league': league,
           'best_buddy': best_buddy}
    for name, code in COLUMNS.items():
        packed = struct.pack(f'<{len(rows)}{code}', *(r[name] for _, r in rows))
        out[name] = base64.b64encode(packed).decode('ascii')
    return out


# (species, shadow, league, best buddy)
RANKED = [
    ('Azumarill', False, 'great', False),
    ('Medicham', False, 'great', False),
    ('Medicham', False, 'great', True),
    ('Tinkaton', False, 'great', False),
    ('Ninetales', True, 'great', False),
    ('Swampert', True, 'great', False),
    ('Corsola (Galarian)', False, 'great', False),
    ('Aegislash (Blade)', False, 'great', False),
    ('Tinkaton', False, 'ultra', False),
    ('Giratina (Altered)', False, 'ultra', False),
    ('Talonflame', True, 'ultra', False),
    ('Talonflame', True, 'ultra', True),
    ('Aegislash (Blade)', False, 'ultra', False),
    ('Mewtwo', False, 'master', False),
    ('Dragonite', True, 'master', False),
]


def ranks_golden():
    tables = []
    for species, shadow, league, best_buddy in RANKED:
        # Without best buddy, let gopvpsim choose the level cap itself.
        cap = pokemon.bestbuddy_caps(league)[1] if best_buddy else None
        ranked = pokemon.iv_rank(species, league=league, max_level=cap,
                                 shadow=shadow)
        tables.append(table(species, shadow, league, best_buddy, [
            ((e['atk_iv'], e['def_iv'], e['sta_iv']),
             {'rank': e['rank'], 'level_x2': int(2 * e['level']),
              'cp': e['cp'], 'hp': e['hp'], 'atk': e['atk'],
              'def': e['def_']}) for e in ranked]))
    medicham = {(e['atk_iv'], e['def_iv'], e['sta_iv']): e['rank']
                for e in pokemon.iv_rank('Medicham')}
    assert medicham[5, 15, 15] == 1
    return tables


# (slug, variant) of published spread tables; moveset 0 of each.
PUBLISHED = [
    ('Azumarill_great', 'default'),
    ('Azumarill_great', 'l51'),
    ('Medicham_great', 'default'),
    ('Medicham_great', 'l51'),
    ('Altaria_great_shadow', 'default'),
    ('Corsola_Galarian_great', 'l51'),
    ('Tinkaton_ultra', 'default'),
    ('Corviknight_ultra_shadow', 'l51'),
]
EXPORTS = SIM / 'userdata' / 'meta_export'


def published_golden(gamemaster_hash):
    """The spread tables of published .pgdx files, and which files they were."""
    files = json.loads((EXPORTS / 'manifest.json').read_text('utf-8'))['files']
    tables, sources = [], []
    for slug, variant in PUBLISHED:
        [entry] = [f for f in files if f['kind'] == 'core'
                   and (f['slug'], f['variant'], f['moveset_index'])
                   == (slug, variant, 0)]
        raw = (EXPORTS / entry['file']).read_bytes()
        assert hashlib.sha256(raw).hexdigest() == entry['sha256'], entry['file']
        core = meta_export.read_core(raw)
        header, cols = core['header'], core['spreads']
        # Exports of another gamemaster would not be comparable.
        assert header['stamps']['gamemaster_hash'] == gamemaster_hash, slug
        assert header['level_cap']['variant'] == variant and not header['cup']
        cols = {k: v.tolist() for k, v in cols.items()}
        tables.append(table(
            header['species'], header['shadow'], header['league'],
            variant == 'l51',
            [((cols['atk_iv'][i], cols['def_iv'][i], cols['hp_iv'][i]),
              {'rank': cols['sp_rank'][i], 'level_x2': cols['level_x2'][i],
               'cp': cols['cp'][i], 'hp': cols['hp'][i],
               'atk': cols['atk'][i], 'def': cols['def'][i]})
             for i in range(header['n_spreads'])]))
        sources.append({'file': entry['file'], 'sha256': entry['sha256']})
    return tables, sources


# -- species ids --------------------------------------------------------------

def species_ids_golden(gm):
    """species_id() for every display name, and for every (species, shadow)
    pair that the published .pgdx files refer to, focal or opponent."""
    pairs = set()
    files = json.loads((EXPORTS / 'manifest.json').read_text('utf-8'))['files']
    for f in files:
        if f['kind'] == 'core':
            header = meta_export.unpack((EXPORTS / f['file']).read_bytes())[0]
            pairs.add((header['species'], header['shadow']))
            pairs.update((o['species'], o['shadow'])
                         for o in header['opponents'])
    return {
        'names': {name: data.species_id(name) for name in
                  sorted({m['speciesName'] for m in gm['pokemon']})},
        'pgdx_pairs': [{'species': s, 'shadow': shadow,
                        'id': data.species_id(s, shadow=shadow)}
                       for s, shadow in sorted(pairs)]}


# -- evolution lines ----------------------------------------------------------

def mon(sid, parent=None, evolutions=(), name=None, family='F', **extra):
    fam = {'id': family}
    if parent is not None:
        fam['parent'] = parent
    if evolutions is None or evolutions:
        fam['evolutions'] = None if evolutions is None else list(evolutions)
    return {'speciesId': sid, 'speciesName': name or sid.capitalize(),
            'baseStats': {'atk': 100, 'def': 100, 'hp': 100},
            'family': fam, **extra}


EVOLUTION_CASES = [
    ('single species', [mon('a')]),
    ('null evolutions', [mon('a', evolutions=None)]),
    ('empty parent is no parent', [
        mon('a', '', ['b']), mon('b', 'gone')]),
    ('branches, not in name order', [
        mon('a', evolutions=['z', 'b', 'm']), mon('z', 'a'), mon('b', 'a'),
        mon('m', 'a', ['n']), mon('n', 'm')]),
    ('finals sort by name, not id', [
        mon('a', evolutions=['x', 'y']), mon('x', 'a', name='Zed'),
        mon('y', 'a', name='Ant')]),
    ('final shared by three roots', [
        mon('r1', evolutions=['f', 'own']), mon('r2', evolutions=['f']),
        mon('r3', evolutions=['f']), mon('f', 'r1'), mon('own', 'r1')]),
    ('shared middle stage is walked once', [
        mon('r1', evolutions=['m']), mon('r2', evolutions=['m']),
        mon('m', 'r1', ['f']), mon('f', 'm')]),
    ('cycle below a root', [
        mon('a', evolutions=['b']), mon('b', 'a', ['c']),
        mon('c', 'b', ['b'])]),
    ('cycle with a way out', [
        mon('a', evolutions=['b']), mon('b', 'a', ['c', 'f']),
        mon('c', 'b', ['b']), mon('f', 'b')]),
    ('cycle without a root', [mon('a', 'b', ['b']), mon('b', 'a', ['a'])]),
    ('unlisted final in a parent cycle', [mon('a', 'b'), mon('b', 'a')]),
    ('all evolutions missing', [mon('a', evolutions=['gone'])]),
    ('parent missing', [mon('b', 'gone')]),
    ('female form listed as the male twice', [
        mon('p', evolutions=['m', 'm']), mon('m', 'p', name='Pig'),
        mon('m_female', 'p', name='Pig (Female)')]),
    ('unlisted final two stages up', [
        mon('a', evolutions=['b']), mon('b', 'a', ['c']), mon('c', 'b'),
        mon('c_alolan', 'b', name='C (Alolan)')]),
    ('unlisted middle stage', [
        mon('a', evolutions=['b']), mon('b', 'a'),
        mon('b2', 'a', ['c2']), mon('c2', 'b2')]),
    ('unlisted shadow final of an unshadowed parent', [
        mon('a', evolutions=['b']), mon('b', 'a'),
        mon('b_shadow', 'a', name='B (Shadow)')]),
    ('shadow line beside the plain one', [
        mon('a', evolutions=['b']), mon('b', 'a'),
        mon('a_shadow', evolutions=['b_shadow'], name='A (Shadow)'),
        mon('b_shadow', 'a_shadow', name='B (Shadow)')]),
    ('duplicate entry after the real one', [
        mon('a', evolutions=['b']), mon('b', 'a'),
        mon('bm', 'a', name='B', tags=['duplicate', 'duplicatecup'])]),
    ('duplicate entry first, and it is the one listed', [
        mon('bm', 'a', name='B', tags=['duplicate']),
        mon('a', evolutions=['bm']), mon('b', 'a')]),
    ('only duplicate entries', [
        mon('b1', name='B', tags=['duplicate']),
        mon('b2', name='B', tags=['duplicate'])]),
    ('two untagged entries of one name', [
        mon('a', evolutions=['b1', 'b2']), mon('b1', 'a', name='B'),
        mon('b2', 'a', name='B')]),
    ('other families, and none', [
        mon('a', evolutions=['b']), mon('b', 'a', family='G'),
        {k: v for k, v in mon('loner').items() if k != 'family'},
        mon('blank', family='')]),
]


def evolution_golden(snapshot):
    cases = []
    for name, mons in [('snapshot', None)] + EVOLUTION_CASES:
        gm = snapshot if mons is None else {'pokemon': mons}
        use_gamemaster(gm)
        names = sorted({m['speciesName'] for m in gm['pokemon']})
        cases.append({
            'name': name,
            'gamemaster': None if mons is None else json.dumps(gm),
            'ids': {n: data.species_id(n) for n in names},
            'lines': dict(sorted(
                evolution_lines.load_evolution_lines().items())),
            'finals': {n: evolution_lines.get_final_forms(n) for n in names}})
    use_gamemaster(snapshot)

    # Cases the Python app's copy of this function misses.
    finals = cases[0]['finals']
    assert finals['Koffing'] == ['Weezing', 'Weezing (Galarian)']
    assert finals['Munchlax'] == ['Snorlax', 'Snorlax (Shadow)']
    assert finals['Lechonk'] == ['Oinkologne', 'Oinkologne (Female)']
    return cases


# -----------------------------------------------------------------------------

def git(*args):
    return subprocess.run(
        ['git', '--no-optional-locks', '-C', str(SIM), *args],
        check=True, capture_output=True, text=True).stdout.strip()


def main():
    if ARGS.refresh_snapshot:
        refresh_snapshot()
    snapshot = json.loads(SNAPSHOT.read_text('ascii'))
    dirty = git('status', '--porcelain', '--', 'src', 'scripts')
    assert not dirty, f'gopvpsim has uncommitted code changes:\n{dirty}'

    use_gamemaster(snapshot)
    published, sources = published_golden(snapshot['gopvpsim_hash'])
    write('gopvpsim_rules.json', rules_golden())
    write('gopvpsim_ranks.json', ranks_golden())
    write('gopvpsim_published_ranks.json', published)
    write('gopvpsim_species_ids.json', species_ids_golden(snapshot))
    write('gopvpsim_evolution.json', evolution_golden(snapshot))
    manifest = {
        'gopvpsim_commit': git('rev-parse', 'HEAD'),
        'gopvpsim_commit_date': git('log', '-1', '--format=%cI'),
        'gamemaster_timestamp': snapshot['timestamp'],
        'gamemaster_hash': snapshot['gopvpsim_hash'],
        'snapshot_sha256': hashlib.sha256(SNAPSHOT.read_bytes()).hexdigest(),
        'pgdx_files': sources}
    (GOLDENS / 'gopvpsim_manifest.json').write_text(
        json.dumps(manifest, indent=1) + '\n', encoding='ascii')


if __name__ == '__main__':
    main()
