#!/usr/bin/env python
"""Write the native app's bundled builds from pogodives.com's dive pages.

    python3 tools/golden/extract_builds.py

A build is a region of IV spreads whose every member wins the same matchups;
each dive page's "Which one to build?" section shows two or three. Everything
here is what that section shows, read from the pages that gopvpsim generated
locally (userdata/website/). Its texts are copied, never written here.
gopvpsim is only read, and nothing is simulated.

Input: the first page (the primary moveset) of every Great and Ultra dive in
gopvpsim's dive registry; cup dives are left out. A page has the section once
per level cap if they differ; the one for level 50 is taken.
Output: a resource of BattleCore. Same inputs, same bytes.

Stops if a page is missing, if pages or the published .pgdx files come from
more than one build of the simulator or gamemaster, or if a page's numbers
disagree with each other.

    --gopvpsim PATH   default: ../gopvpsim beside the main checkout
"""
import argparse
import base64
import collections
import gzip
import html.parser
import json
import pathlib
import re
import subprocess
import sys
import tomllib

sys.dont_write_bytecode = True  # leave no .pyc files in gopvpsim

HERE = pathlib.Path(__file__).resolve().parent
REPO = HERE.parents[1]
PACKAGE = REPO / 'native' / 'Packages' / 'BattleCore'
GAMEMASTER = (PACKAGE / 'Tests' / 'BattleCoreTests' / 'Goldens'
              / 'gopvpsim_gamemaster.json')
OUTPUT = (PACKAGE / 'Sources' / 'BattleCore' / 'Targets' / 'Resources'
          / 'bundled_builds.json')
SCENARIOS = [f'{a}v{b}' for a in range(3) for b in range(3)]
PRESETS = {'flat': SCENARIOS, 'even': ['0v0', '1v1', '2v2'],
           'one_one': ['1v1']}
# As in the page's own script.
ROLES = {'primary': 'Build 1 (primary)', 'fork': 'Build 2 (fork)',
         'rank1': 'Build 3 (bulk)', 'wide': 'Build 1 wide'}
MODE = 'pvpoke:pogodives'  # what the section's numbers are about
# As in SpeciesTable.
VARIANTS = {'Minior (Core only)': 'Minior (Core)'}


def default_gopvpsim():
    """Beside the main checkout, also when this is a worktree of it."""
    common = subprocess.run(
        ['git', '-C', str(REPO), 'rev-parse', '--path-format=absolute',
         '--git-common-dir'], capture_output=True, text=True, check=True)
    return pathlib.Path(common.stdout.strip()).parents[1] / 'gopvpsim'


def species_ids():
    ids = {}
    for mon in json.loads(GAMEMASTER.read_text('utf-8'))['pokemon']:
        if 'duplicate' not in mon.get('tags', ()):
            ids[mon['speciesName']] = mon['speciesId']
    return ids


class Tables(html.parser.HTMLParser):
    """The rows of the section's builds tables, as text.

    rows[preset]['build' or 'family'][index] is {'cells': [text], 'approx':
    the hover text of an approximate rule or None, 'steps': [[HP, defense]],
    'notes': [text]}.
    """

    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.rows = {}
        self.preset = self.row = self.text = None
        self.table = False

    def handle_starttag(self, tag, attrs):
        attrs = dict(attrs)
        classes = (attrs.get('class') or '').split()
        if tag == 'div' and 'wb-preset' in classes:
            self.preset = attrs['data-preset']
        elif tag == 'table':
            if 'wb-builds-table' in classes:
                self.table = True
                self.rows[self.preset] = {'build': {}, 'family': {}}
            self.steps = 'wb-steps' in classes
        elif not self.table:
            return
        elif tag == 'tr':
            self.cells = []
            for kind in ('build', 'family'):
                if f'data-{kind}' in attrs:
                    self.row = {'cells': self.cells, 'approx': None,
                                'steps': [], 'notes': []}
                    self.rows[self.preset][kind][
                        int(attrs[f'data-{kind}'])] = self.row
        elif tag == 'td' or tag == 'p' and 'wb-fid' in classes:
            self.text = []
        elif tag == 'abbr' and 'wb-approx' in classes:
            self.row['approx'] = attrs['title']

    def handle_data(self, data):
        if self.text is not None:
            self.text.append(data)

    def handle_endtag(self, tag):
        if tag == 'table':
            self.table = self.table and self.steps
            self.steps = False
        elif self.text is None:
            pass
        elif tag == 'p':
            self.row['notes'].append(self.taken())
        elif tag == 'td' and self.steps:
            self.cells.append(self.taken())
            if len(self.cells) == 2:
                self.row['steps'].append([float(x) for x in self.cells])
        elif tag == 'td':
            self.cells.append(self.taken())

    def taken(self):
        text, self.text = ' '.join(''.join(self.text).split()), None
        return text


def bits(mask):
    data = base64.b64decode(mask, validate=True)
    assert len(data) == 512
    return int.from_bytes(data, 'little')


def index_of(iv):
    a, d, s = (int(x) for x in iv.split('@')[0].split('/'))
    return a * 256 + d * 16 + s


def read_page(path):
    """(DATA, the section's payload or None, its table rows)"""
    text = path.read_text('utf-8')
    data, _ = json.JSONDecoder().raw_decode(
        text, text.index('var DATA = ') + len('var DATA = '))
    start = text.find('<details class="wb-root"')
    if start < 0:
        return data, None, None
    # A best-buddy copy, for level 51, comes later and inside a <template>.
    opened, closed = (text.rfind(t, 0, start)
                      for t in ('<template', '</template>'))
    assert closed >= opened, f'{path}: the first section is in a template'
    head = '<script type="application/json" class="wb-data">'
    script = text.index(head, start)
    payload = json.loads(text[script + len(head):
                              text.index('</script>', script)])
    parser = Tables()
    parser.feed(text[start:script])
    return data, payload, parser.rows


def region(size, mask, role, row, name, extra):
    """What a build and a family have in common."""
    cells = row['cells']
    assert len(cells) == 7 and cells[0].startswith(name), (name, cells)
    assert int(cells[2].replace(',', '')) == size == bits(mask).bit_count()
    # The "~" of an approximate rule is dropped here and kept as `approx`.
    rule = cells[1].removeprefix('~ ')
    assert (rule != cells[1]) == (row['approx'] is not None)
    out = {'role': role, 'name': name, 'size': size, 'rule': rule,
           'guarantees': cells[3], **extra}
    notes = row['notes']
    if row['approx']:
        # The page rounds: with 1 spread of 1207 wrong it says both that the
        # rule fits exactly and that it does not. Only the latter is true.
        notes = [n for n in notes if not n.startswith('The rule fits exactly')]
    for key, value in (('approx', row['approx']), ('steps', row['steps']),
                       ('notes', notes)):
        if value:
            out[key] = value
    for key, value in (('rarest', cells[4]), ('gives_up', cells[5])):
        if value != '--':
            out[key] = value
    return out


def convert(data, payload, rows, label):
    """One species of the resource."""
    assert payload['mi'] == 0 and payload['mode'] == MODE, label
    page = payload['bp']
    assert page['mode'] == MODE and page['scenLabels'] == SCENARIOS, label
    # The masks' order is that of BattleCore's IVs.all.
    assert data['nIvs'] == 4096 and all(
        a * 256 + d * 16 + s == i for i, (a, d, s) in
        enumerate(zip(data['ivA'], data['ivD'], data['ivS']))), label
    masks, mask_index = [], {}

    def add(mask):
        if mask not in mask_index:
            mask_index[mask] = len(masks)
            masks.append(mask)
        return mask_index[mask]

    assert set(page['presets']) <= set(PRESETS), label
    presets = {}
    for key in (k for k in PRESETS if k in page['presets']):
        block = page['presets'][key]
        assert block['scens'] == PRESETS[key], label
        builds, families = [], []
        for i, b in enumerate(block['builds']):
            area = page['regions'][b['region']]
            assert (area['size'], area['nG']) == (b['size'], b['nG']), label
            assert bits(area['mask']) >> b['mostWinning']['idx'] & 1, label
            assert index_of(b['mostWinning']['iv']) == b['mostWinning']['idx']
            builds.append(region(
                b['size'], area['mask'], b['role'], rows[key]['build'][i],
                ROLES[b['role']],
                {'mask': add(area['mask']), 'sure': b['nG'],
                 'sure_counted': b['nGw'], 'sure_material': b['nGmat'],
                 'sure_all_modes': b['nAllModes'], 'modes': b['nModes'],
                 'best': [b['mostWinning'][k] for k in ('idx', 'wins', 'den')]}))
        roles = [b['role'] for b in builds]
        assert roles[0] == 'primary' and len(set(roles)) == len(roles), label
        assert 'wide' not in roles[:-1], label
        for i, f in enumerate(block['families']):
            f = page['families'][f]
            families.append(region(
                f['size'], f['mask'], f['kind'], rows[key]['family'][i],
                'Family around ' + f['iv'].split('@')[0],
                {'mask': add(f['mask']), 'sure': f['nG'],
                 'seed': f['seedIdx']}))
            assert f['nDec'] == page['nDecision'], label
        assert len(rows[key]['build']) == len(builds), label
        assert len(rows[key]['family']) == len(families), label
        presets[key] = {
            'label': block['label'], 'summary': block['summary'],
            'decisions_counted': block['nDecW'], 'builds': builds,
            **({'families': families} if families else {})}
    return {'opponents': page['nOpp'], 'decisions': page['nDecision'],
            'decisions_material': page['nMaterial'], 'presets': presets,
            'masks': masks}


def label_of(moveset):
    return moveset if isinstance(moveset, str) else moveset['label']


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--gopvpsim', type=pathlib.Path)
    sim = (parser.parse_args().gopvpsim or default_gopvpsim()).resolve()
    sys.path.insert(0, str(sim / 'scripts'))
    from dive_registry import derive_dives

    manifest = json.loads(
        (sim / 'userdata' / 'meta_export' / 'manifest.json').read_text())
    published = {(f['league'], f['species'], f['shadow']): f
                 for f in manifest['files']
                 if f['kind'] == 'core' and f['cup'] is None
                 and f['moveset_index'] == 0 and f['variant'] == 'default'}
    ids = species_ids()
    stamps = collections.defaultdict(list)
    for f in published.values():
        stamps[f['stamps']['engine_hash'], f['stamps']['gamemaster_hash']
               ].append(f['file'])
    leagues, without, rendered, snapshots = {}, [], [], set()
    for league in ('great', 'ultra'):
        species = {}
        for dive in derive_dives(league):
            folder = sim / 'userdata' / 'website' / dive['slug']
            vintage = tomllib.loads((folder / 'vintage.toml').read_text())
            stamps[vintage['engine_hash'], vintage['gamemaster_hash']].append(
                dive['slug'])
            rendered.append(vintage['rendered_at'])
            data, payload, rows = read_page(folder / dive['html_base'])
            shadow = bool(dive.get('shadow'))
            assert (data['species'], data['league'], data['cup']) == (
                dive['species'], league, None), dive['slug']
            assert data['levelCaps']['default'] == 50, dive['slug']
            snapshots.add(data['rankSnapshot'])
            name = VARIANTS.get(dive['species'], dive['species'])
            key = ids[name + ' (Shadow)' if shadow else name]
            link = data['focalLink']  # none for a species that changes form
            assert link is None or link['id'] == key, (dive['slug'], key)
            file = published[league, dive['species'], shadow]
            moveset = label_of(data['movesets'][0])
            assert moveset == file['moveset_label'], dive['slug']
            if not payload or 'bp' not in payload or not payload['bp'][
                    'presets']:
                without.append(dive['slug'])
                continue
            entry = {'dive_species': dive['species'], 'shadow': shadow,
                     'moveset': moveset, 'page': dive['slug'],
                     **convert(data, payload, rows, dive['slug'])}
            # Two dives can be of one gamemaster species (Minior's variant).
            species.setdefault(key, []).append(entry)
        leagues[league] = species
    if len(stamps) != 1:
        sys.exit('Mixed vintages: ' + ', '.join(
            f'{k}: {len(v)} files, such as {v[0]}' for k, v in stamps.items()))
    if len(snapshots) != 1:
        sys.exit(f'Mixed rankings: {sorted(snapshots)}')
    (engine, gamemaster), = stamps
    held = json.loads(GAMEMASTER.read_text('utf-8'))['gopvpsim_hash']
    if held != gamemaster:
        sys.exit(f'The dives used gamemaster {gamemaster}, but the species '
                 f'ids come from {held}')
    commit = subprocess.run(['git', '-C', str(sim), 'rev-parse', 'HEAD'],
                            capture_output=True, text=True, check=True)
    result = {
        'format': 'gobattlekit-builds', 'version': 1,
        'vintage': {
            # Of the checkout that was read. The pages do not say which
            # commit made them; the hashes are what identifies them.
            'gopvpsim_commit': commit.stdout.strip(),
            'engine_hash': engine, 'gamemaster_hash': gamemaster,
            'rankings_date': snapshots.pop(),
            'rendered_date': max(rendered)[:10], 'level_cap': 50,
            'mode': MODE},
        'without_builds': without, 'leagues': leagues}
    text = json.dumps(result, separators=(',', ':'), ensure_ascii=True,
                      allow_nan=False) + '\n'
    OUTPUT.write_text(text, encoding='ascii')
    print(f'{OUTPUT.name}: {len(text)} bytes, '
          f'{len(gzip.compress(text.encode(), mtime=0))} gzipped; '
          f'{ {k: len(v) for k, v in leagues.items()} } species; '
          f'pages without builds: {without or "none"}')
    print('pages rendered', min(rendered), 'to', max(rendered))


if __name__ == '__main__':
    main()
