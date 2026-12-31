#!/usr/bin/env python3
"""Copy the simulated matchups that ship in the app from pogodives.com.

    python3 native/tools/bundle_dives.py [--check]

Takes the CORE file (every IV spread against every opponent) of each page of
bundled builds: the primary moveset at the league's normal level cap, not a
cup. The output is those files, byte for byte, and dives_manifest.json: the
site's manifest cut down to them. A file that the app has already is not
fetched again. Same files on the site, same bytes.

Run tools/golden/extract_builds.py first, and bundle_averages.py after.
Stops, and writes nothing, if a file is not from the simulation of its builds
(the stamps, which name the simulator and gamemaster, and the date must be
equal), if the files of a league do not go with the builds of that league one
to one, or if a file differs from its manifest entry.

    --check           write nothing; fail if the app's files are not these
"""
import argparse
import collections
import hashlib
import json
import pathlib
import sys

NATIVE = pathlib.Path(__file__).resolve().parents[1]
sys.dont_write_bytecode = True
sys.path.insert(0, str(NATIVE.parent / 'tools' / 'golden'))

import pogodives  # noqa: E402

OUTPUT = NATIVE / 'App' / 'Resources' / 'Dives'
MANIFEST = 'dives_manifest.json'
BUILDS = (NATIVE / 'Packages' / 'BattleCore' / 'Sources' / 'BattleCore'
          / 'Targets' / 'Resources' / 'bundled_builds.json')


def goes_with(entry):
    """What a file must share with its page of builds."""
    date = entry['simulated_at']
    return (entry['league'], entry['species'], entry['shadow'],
            entry['moveset_label'], *pogodives.stamps(entry),
            date and date[:10])


def collect(there):
    """{file name: content} of everything the app ships. `there` is the same
    of what it has.
    """
    bundled = json.loads(BUILDS.read_text('utf-8'))
    vintage = bundled['vintage']
    entries = sorted((entry for entry in pogodives.published_dives()
                      if entry['league'] in bundled['leagues']
                      and entry['variant'] == 'default'
                      and pogodives.is_plain(entry)),
                     key=lambda entry: entry['file'])
    pages = collections.Counter(
        (league, page['dive_species'], page['shadow'], page['moveset'],
         vintage['engine_hash'], vintage['gamemaster_hash'],
         page['simulated'])
        for league, species in bundled['leagues'].items()
        for pages in species.values() for page in pages)
    dives = collections.Counter(map(goes_with, entries))
    if dives != pages:
        sys.exit('files and builds are not of the same simulations:\n'
                 + '\n'.join(f'  only {name}: {key}' for name, more in (
                     ('files', dives - pages), ('builds', pages - dives))
                     for key in sorted(more, key=str)))

    files = {}
    for entry in entries:
        content = there.get(entry['file'])
        if content is None or hashlib.sha256(
                content).hexdigest() != entry['sha256']:
            print('fetching', entry['file'])
            content = pogodives.fetch('meta/data/' + entry['file'], entry)
        files[entry['file']] = content
    manifest = {'format': 'pgdx-manifest', 'version': 2,
                'engine_hash': vintage['engine_hash'],
                'gamemaster_hash': vintage['gamemaster_hash'],
                'files': entries}
    files[MANIFEST] = (json.dumps(manifest, indent=1) + '\n').encode()
    return files


def main():
    parser = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    parser.add_argument('--check', action='store_true')
    options = parser.parse_args()
    there = {path.name: path.read_bytes() for path in OUTPUT.glob('*')
             if path.name != '.DS_Store'}
    files = collect(there)
    if options.check:
        if there != files:
            sys.exit('the app has other files: run without --check')
    else:
        OUTPUT.mkdir(exist_ok=True)
        for name in there.keys() - files.keys():
            (OUTPUT / name).unlink()
        for name, content in files.items():
            if there.get(name) != content:
                (OUTPUT / name).write_bytes(content)
    size = sum(map(len, files.values()))
    entries = json.loads(files[MANIFEST])['files']
    counts = collections.Counter(entry['league'] for entry in entries)
    print(', '.join(f'{count} {league}' for league, count in counts.items())
          + f' dives, {size} bytes with the manifest')


if __name__ == '__main__':
    main()
