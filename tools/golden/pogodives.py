"""What pogodives.com publishes for programs, for the scripts that bundle it.

The two contracts are in gopvpsim: docs/which_build_export_format.md and
"Public contract" in docs/meta_export_format.md. Only pogodives.com is asked,
without following a redirect. Each file must be as its manifest says.
"""
import hashlib
import json
import sys
import urllib.request

SITE = 'https://pogodives.com/'


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args):
        return None  # then it is an HTTPError


OPENER = urllib.request.build_opener(NoRedirect)
OPENER.addheaders = [('User-Agent', 'Mozilla/5.0')]


def fetch(path, entry=None):
    """The bytes at `path`; with a manifest's entry, only if they are its."""
    with OPENER.open(SITE + path, timeout=60) as response:
        content = response.read()
    if entry and (len(content), hashlib.sha256(content).hexdigest()) != (
            entry['bytes'], entry['sha256']):
        sys.exit(f'{path} is not as in its manifest')
    return content


def document(content, name, version, what):
    """Parsed JSON, if it is of the format and version that is known."""
    value = json.loads(content)
    if (value['format'], value['version']) != (name, version):
        sys.exit(f'{what} is {value["format"]} version {value["version"]}, '
                 f'not {name} version {version}')
    return value


def is_plain(entry):
    """The primary moveset of a league dive, not of a cup."""
    return entry['cup'] is None and entry['moveset_index'] == 0


def published_builds():
    """The manifest's entries for the "Which one to build?" files."""
    path = 'which_build/manifest.json'
    return document(fetch(path), 'pogodives-which-build-manifest', 1,
                    path)['files']


def published_dives(kind='core'):
    """The manifest's entries for the .pgdx files with every spread: how each
    battle ends, or with 'scores' its exact score."""
    path = 'meta/data/manifest.json'
    return [f for f in document(fetch(path), 'pgdx-manifest', 2, path)['files']
            if f['kind'] == kind]


def stamps(entry):
    """(engine, gamemaster): equal ones mean one simulation."""
    return (entry['stamps']['engine_hash'], entry['stamps']['gamemaster_hash'])


def simulation(entry):
    """What a builds file and a .pgdx file of one simulation share. Not only
    the stamps: they do not cover the rankings that the opponents come from.
    """
    return (entry['slug'], entry['moveset_index'], entry['moveset_label'],
            *stamps(entry), entry['simulated_at'])
