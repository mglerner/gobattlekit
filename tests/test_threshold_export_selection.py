"""Blob selection + preflight of tools/threshold_export (no gopvpsim needed).

Pins the 2026-12 failures of the old shell version: its '*Sableye*' globs fed
the newest Sableye (Mega), Malamar (Mega) and Stunfisk (Galarian) blobs to the
base forms, and nothing checked a blob's age or contents.
"""
import json
import sys
from datetime import datetime
from pathlib import Path

import pytest

_TOOLS = Path(__file__).resolve().parents[1] / 'tools' / 'threshold_export'
sys.path.insert(0, str(_TOOLS))
from bundle_into_app import bundle  # noqa: E402
from export_only_from_blobs import (  # noqa: E402
    blob_slug, check_blob, newest_blob,
)

NAMES = [
    '20261210_192705_Sableye_great.replay.pkl.gz',
    '20261219_043000_Sableye_great.replay.pkl.gz',
    '20261219_043100_Sableye_great_shadow.replay.pkl.gz',
    '20261219_043200_Sableye_ultra.replay.pkl.gz',
    '20261219_043300_Sableye_great_euic2027.replay.pkl.gz',
    '20261219_050046_Sableye_Mega_great.replay.pkl.gz',
    '20261219_050100_Stunfisk_Galarian_great.replay.pkl.gz',
    '20261219_050200_Sableye_great.replay.pkl.gz.tmp',
]


class TestNewestBlob:
    @pytest.mark.parametrize('species, shadow, expected', [
        ('Sableye', False, NAMES[1]),
        ('Sableye', True, NAMES[2]),
        ('Sableye (Mega)', False, NAMES[5]),
        ('Stunfisk (Galarian)', False, NAMES[6]),
        ('Stunfisk', False, None),  # only the Galarian form has a blob
    ])
    def test_exact_form_only(self, species, shadow, expected):
        slug = blob_slug(species, 'great', shadow)
        assert newest_blob(NAMES, slug) == expected


CUTOFF = datetime(2026, 12, 1, 17, 0)
ENTRY = {'species': 'Cradily', 'league': 'great', 'shadow': True,
         'extra_args': ['--fast', 'ACID']}
NAME = '20261219_050000_Cradily_great_shadow.replay.pkl.gz'


def _blob(**overrides):
    return {'species': 'Cradily', 'league': 'great', 'shadow': True,
            'cup': None, 'cli_args_str': 'Cradily --shadow --fast ACID',
            'bake_stamp': {'gamemaster_hash': 'aaa'},
            'slayer_iter_result': {'resolved_anchors': ['anchor']},
            **overrides}


class TestCheckBlob:
    def test_good_blob_passes(self):
        assert check_blob(ENTRY, NAME, _blob(), CUTOFF, 'aaa') == []

    @pytest.mark.parametrize('overrides, fragment', [
        ({'species': 'Cradily (Mega)'}, 'wrong blob'),
        ({'shadow': False}, 'wrong blob'),
        ({'league': 'ultra'}, 'wrong blob'),
        ({'cup': 'euic2027'}, 'wrong blob'),
        ({'bake_stamp': {'gamemaster_hash': 'old'}}, 'gamemaster'),
        ({'bake_stamp': None}, 'gamemaster'),
        ({'slayer_iter_result': None}, 'no resolved anchors'),
        ({'cli_args_str': 'Cradily --shadow'}, 'pins'),
    ])
    def test_each_defect_is_reported(self, overrides, fragment):
        problems = check_blob(ENTRY, NAME, _blob(**overrides), CUTOFF, 'aaa')
        assert len(problems) == 1 and fragment in problems[0]

    def test_blob_older_than_the_move_change_is_reported(self):
        problems = check_blob(
            ENTRY, NAME.replace('20261219', '20261130'), _blob(), CUTOFF, 'aaa')
        assert len(problems) == 1 and 'older' in problems[0]


class TestReplaceGreat:
    CURRENT = {
        'Gone': {'sources': 'old', 'Great': {'T': {'defense': 1}}},
        'Handmade': {'sources': 'credit', 'Great': {'T': {'defense': 1}},
                     'Ultra': {'U': {'defense': 2}}},
        'Fresh': {'sources': 'old', 'Great': {'T': {'defense': 1}}},
        'Both': {'sources': 'credit', 'Great': {'T': {'defense': 1}},
                 'Master': {'M': {'defense': 3}}},
    }

    @pytest.fixture
    def export_dir(self, tmp_path):
        for sp in ('Fresh', 'Both'):
            (tmp_path / f'{sp.lower()}_great.toml').write_text(
                f'[{sp}]\nsources = "new"\n'
                f'[{sp}.great.targets."N"]\ndefense = 9\n')
        (tmp_path / 'manifest.json').write_text(json.dumps(
            {'entries': [{'stem': 'fresh_great'}, {'stem': 'both_great'}]}))
        return tmp_path

    def test_only_fresh_great_survives_and_other_leagues_are_kept(self, export_dir):
        merged, audit = bundle(export_dir, self.CURRENT, replace_great=True)
        new = {'N': {'defense': 9}}
        assert merged == {
            'Handmade': {'sources': 'credit', 'Ultra': {'U': {'defense': 2}}},
            'Fresh': {'sources': 'new', 'Great': new},
            'Both': {'sources': 'credit', 'Great': new,
                     'Master': {'M': {'defense': 3}}},
        }
        assert audit['great_removed'] == ['Gone', 'Handmade']
        assert audit['dropped_empty'] == ['Gone']

    def test_without_the_flag_unexported_species_are_kept(self, export_dir):
        merged, _ = bundle(export_dir, self.CURRENT)
        assert merged['Gone'] == self.CURRENT['Gone']

    def test_partial_export_is_refused(self, export_dir):
        (export_dir / 'both_great.toml').unlink()
        with pytest.raises(SystemExit, match='does not match its manifest'):
            bundle(export_dir, self.CURRENT, replace_great=True)

    def test_missing_manifest_is_refused(self, export_dir):
        (export_dir / 'manifest.json').unlink()
        with pytest.raises(SystemExit, match='manifest.json'):
            bundle(export_dir, self.CURRENT, replace_great=True)
