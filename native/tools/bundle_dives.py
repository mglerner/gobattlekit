#!/usr/bin/env python3
"""Copy the simulated matchups that ship in the app from gopvpsim's export.

    python3 native/tools/bundle_dives.py [--check]

Takes the CORE file (every IV spread against every opponent) of each plain
Great League dive: the primary moveset at the league's normal level cap. The
output is those files, byte for byte, and dives_manifest.json: the published
manifest cut down to them, with the hashes of the simulator and gamemaster.
Same inputs, same bytes. gopvpsim is only read.

Stops, and writes nothing, if the files are not all from one build of the
simulator and gamemaster, if that is not the one the bundled builds are from,
if a file differs from its manifest entry, or if the files do not go with the
builds one to one.

    --check           write nothing; fail if the app's files are not these
    --gopvpsim PATH   default: ../gopvpsim beside the main checkout
"""
import argparse
import hashlib
import json
import pathlib
import subprocess
import sys

NATIVE = pathlib.Path(__file__).resolve().parents[1]
OUTPUT = NATIVE / 'App' / 'Resources' / 'Dives'
MANIFEST = 'dives_manifest.json'
BUILDS = (NATIVE / 'Packages' / 'BattleCore' / 'Sources' / 'BattleCore'
          / 'Targets' / 'Resources' / 'bundled_builds.json')


def default_gopvpsim():
    """Beside the main checkout, also when this is a worktree of it."""
    common = subprocess.run(
        ['git', '-C', str(NATIVE), 'rev-parse', '--path-format=absolute',
         '--git-common-dir'], capture_output=True, text=True, check=True)
    return pathlib.Path(common.stdout.strip()).parents[1] / 'gopvpsim'


def is_wanted(entry):
    return (entry['kind'] == 'core' and entry['league'] == 'great'
            and entry['cup'] is None and entry['variant'] == 'default'
            and entry['moveset_index'] == 0)


def collect(export):
    """{file name: content} of everything the app ships."""
    published = json.loads((export / 'manifest.json').read_text('utf-8'))
    if (published['format'], published['version']) != ('pgdx-manifest', 2):
        sys.exit('not a pgdx-manifest version 2')
    entries = sorted(filter(is_wanted, published['files']),
                     key=lambda entry: entry['file'])

    vintages = {(entry['stamps']['engine_hash'],
                 entry['stamps']['gamemaster_hash']) for entry in entries}
    if len(vintages) != 1:
        sys.exit(f'mixed vintages (engine, gamemaster): {sorted(vintages)}')
    [(engine, gamemaster)] = vintages
    bundled = json.loads(BUILDS.read_text('utf-8'))
    builds = bundled['vintage']
    if (engine, gamemaster) != (builds['engine_hash'],
                                builds['gamemaster_hash']):
        sys.exit(f'the export is from engine {engine} and gamemaster '
                 f'{gamemaster}, the bundled builds from '
                 f'{builds["engine_hash"]} and {builds["gamemaster_hash"]}')

    dives = sorted((entry['species'], entry['shadow'], entry['moveset_label'])
                   for entry in entries)
    pages = sorted((page['dive_species'], page['shadow'], page['moveset'])
                   for pages in bundled['leagues']['great'].values()
                   for page in pages)
    if dives != pages:
        sys.exit(f'files and builds differ: {set(dives) ^ set(pages)}')

    files = {}
    for entry in entries:
        content = (export / entry['file']).read_bytes()
        if (len(content), hashlib.sha256(content).hexdigest()) != (
                entry['bytes'], entry['sha256']):
            sys.exit(f'{entry["file"]} is not as in its manifest')
        files[entry['file']] = content
    manifest = {'format': published['format'], 'version': published['version'],
                'engine_hash': engine, 'gamemaster_hash': gamemaster,
                'rankings_date': builds['rankings_date'], 'files': entries}
    files[MANIFEST] = (json.dumps(manifest, indent=1) + '\n').encode()
    return files


def main():
    parser = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    parser.add_argument('--check', action='store_true')
    parser.add_argument('--gopvpsim', type=pathlib.Path)
    options = parser.parse_args()
    gopvpsim = options.gopvpsim or default_gopvpsim()
    files = collect(gopvpsim / 'userdata' / 'meta_export')
    there = {path.name: path.read_bytes() for path in OUTPUT.glob('*')
             if path.name != '.DS_Store'}
    if options.check:
        if there != files:
            sys.exit('the app has other files: run without --check')
    else:
        OUTPUT.mkdir(exist_ok=True)
        for name in there.keys() - files.keys():
            (OUTPUT / name).unlink()
        for name, content in files.items():
            (OUTPUT / name).write_bytes(content)
    size = sum(map(len, files.values()))
    print(f'{len(files) - 1} dives, {size} bytes with the manifest')


if __name__ == '__main__':
    main()
