"""The bundled-TOML default thresholds: lossless round-trip + provenance pin.

DEFAULT_THRESHOLDS loads from the bundled default_thresholds.toml via
load_bundled_thresholds(). That file is now produced by the threshold
re-dive pipeline (tools/threshold_export/bundle_into_app.py). Since the
2026-12-29 refresh every Great target is pipeline-"generated" from the
2026-12-19 gopvpsim dives (the authored spreads behind the old "expert" ones
predate several move updates and were retired), while the hand-maintained
Ultra/Master targets of Florges and Baxcalibur are kept verbatim.

These tests keep the original intent across that growth:
  * lossless round-trip — the file decodes to a dict that re-emits to the
    exact same bytes (so nothing is silently dropped or reordered) and the
    module-level name is the loader's output, not a stale literal;
  * type-strict leaves — every numeric leaf keeps its int-vs-float identity
    (the match engine and screens rely on it) and ivs stay int triples;
  * provenance behavior — class/source/desc survive the loader and
    target_class / drop_generated_targets / has_generated_targets honor
    them, now that real 'generated' targets are present.
Representative values from updated / preserved species are pinned directly.
"""
import hashlib
import re
import sys
import tomllib
from pathlib import Path

import pytest

from gobattlekit.data.thresholds import (
    DEFAULT_THRESHOLDS, load_bundled_thresholds, BUNDLED_THRESHOLDS_PATH,
    target_class, drop_generated_targets, has_generated_targets,
)

# Make the bundler's emitter importable for the byte-identical round-trip pin.
_TOOLS = Path(__file__).resolve().parents[1] / 'tools' / 'threshold_export'
sys.path.insert(0, str(_TOOLS))
from bundle_into_app import emit_app_toml, APP_HEADER  # noqa: E402


def _leaves(obj, path=''):
    """Flatten to {path: scalar} so we can compare values AND types."""
    if isinstance(obj, dict):
        for k, v in obj.items():
            yield from _leaves(v, f'{path}/{k}')
    elif isinstance(obj, list):
        for i, v in enumerate(obj):
            yield from _leaves(v, f'{path}/{i}')
    else:
        yield path, obj


class TestLosslessRoundTrip:
    def test_default_thresholds_is_the_loaded_toml(self):
        # The module-level name is produced by the loader, not a literal.
        assert DEFAULT_THRESHOLDS == load_bundled_thresholds()

    def test_file_re_emits_to_identical_bytes(self):
        # The bundler's emitter is a fixed point on the shipped file: decode
        # then re-emit must reproduce it byte for byte. This is the strongest
        # "nothing was lost / nothing drifted" pin we can have now that the
        # content is pipeline-generated rather than a frozen literal.
        orig = BUNDLED_THRESHOLDS_PATH.read_text()
        data = tomllib.loads(orig)
        assert emit_app_toml(data, header=APP_HEADER) == orig

    def test_decode_re_emit_decode_is_stable(self):
        re_emitted = emit_app_toml(DEFAULT_THRESHOLDS, header=APP_HEADER)
        assert tomllib.loads(re_emitted) == DEFAULT_THRESHOLDS

    def test_species_count(self):
        # 68 Great species (gopvpsim's 2026-12-19 GL registry, minus its
        # synthetic 'Minior (Core only)') + Baxcalibur, which has only
        # hand-maintained Ultra/Master targets = 69.
        great = [s for s, b in DEFAULT_THRESHOLDS.items() if b.get('Great')]
        assert len(great) == 68
        assert set(DEFAULT_THRESHOLDS) - set(great) == {'Baxcalibur'}
        # Left the registry, so their legacy-era targets must be gone.
        for gone in ('Sylveon', 'Drapion (Shadow)', 'Spidops'):
            assert gone not in DEFAULT_THRESHOLDS

    def test_no_onlytop_in_bundled_default(self):
        # onlytop lives in SENTIMENTAL, not DEFAULT; the export pipeline never
        # emits it. Pin its absence so the schema stays scan-safe.
        for leagues in DEFAULT_THRESHOLDS.values():
            for targets in leagues.values():
                if isinstance(targets, dict):
                    for spec in targets.values():
                        assert 'onlytop' not in spec


class TestLeafTypesAreStrict:
    def test_every_stat_leaf_is_int_or_float_not_bool(self):
        for path, value in _leaves(DEFAULT_THRESHOLDS):
            seg = path.rsplit('/', 1)[-1]
            if seg in ('attack', 'defense', 'stamina'):
                assert type(value) in (int, float), path
                assert not isinstance(value, bool), path

    def test_ivs_are_int_triples(self):
        for species, leagues in DEFAULT_THRESHOLDS.items():
            for league, targets in leagues.items():
                if not isinstance(targets, dict):
                    continue
                for name, spec in targets.items():
                    if 'ivs' not in spec:
                        continue
                    for triple in spec['ivs']:
                        assert len(triple) == 3, f'{species}/{league}/{name}'
                        for x in triple:
                            assert type(x) is int, f'{species}/{league}/{name}'

    def test_re_emit_preserves_leaf_types(self):
        # int vs float is load-bearing; confirm it survives a round-trip.
        reloaded = tomllib.loads(emit_app_toml(DEFAULT_THRESHOLDS, header=APP_HEADER))
        a = dict(_leaves(DEFAULT_THRESHOLDS))
        b = dict(_leaves(reloaded))
        assert set(a) == set(b)
        for path, value in a.items():
            assert type(b[path]) is type(value), path
            assert b[path] == value, path


class TestPreservedSpecies:
    def test_florges_keeps_all_three_leagues(self):
        florges = DEFAULT_THRESHOLDS['Florges']
        assert set(k for k in florges if isinstance(florges[k], dict)) == {
            'Great', 'Ultra', 'Master'}

    def test_florges_ultra_and_master_are_verbatim(self):
        florges = DEFAULT_THRESHOLDS['Florges']
        assert florges['Ultra'] == {
            'Inadequance': {'ivs': [[0, 14, 15], [0, 15, 3], [5, 11, 5]]},
        }
        assert florges['Master'] == {
            'Basic': {'attack': 190, 'defense': 217, 'stamina': 167},
            'Inadequance': {
                'ivs': [[15, 15, 15], [15, 15, 14], [15, 15, 13], [15, 15, 12]],
            },
        }
        basic = florges['Master']['Basic']
        assert all(type(v) is int for v in basic.values())

    def test_baxcalibur_keeps_only_ultra_and_master(self):
        bax = DEFAULT_THRESHOLDS['Baxcalibur']
        assert set(k for k in bax if isinstance(bax[k], dict)) == {
            'Ultra', 'Master'}
        assert bax['Ultra']['Bulk / R1 (1/15/15)']['ivs'] == [[1, 15, 15]]
        assert bax['Ultra']['General Bulk (def >= 120)']['defense'] == 120
        assert bax['Master']['Hundo (15/15/15)']['ivs'] == [[15, 15, 15]]

    def test_every_great_target_is_generated(self):
        # No authored (stale) spread may ride along in the Great league.
        for species, leagues in DEFAULT_THRESHOLDS.items():
            for name, spec in leagues.get('Great', {}).items():
                assert spec['class'] == 'generated', f'{species}/{name}'

    def test_species_with_other_leagues_keep_their_credit(self):
        assert 'Inadequance' in DEFAULT_THRESHOLDS['Florges']['sources']
        assert 'DragapultSim' in DEFAULT_THRESHOLDS['Baxcalibur']['sources']


class TestRepresentativeValues:
    def test_tinkaton_generated_floor(self):
        spec = DEFAULT_THRESHOLDS['Tinkaton']['Great']['Gen bulk 143.72']
        assert spec['defense'] == 143.72 and type(spec['defense']) is float
        assert spec['attack'] == 0 and type(spec['attack']) is int
        assert spec['stamina'] == 0 and type(spec['stamina']) is int

    def test_mega_and_regional_forms_differ_from_the_base_form(self):
        # The old blob glob fed the Mega / Galarian blob to the base form.
        for base, form in (('Sableye', 'Sableye (Mega)'),
                           ('Malamar', 'Malamar (Mega)'),
                           ('Stunfisk', 'Stunfisk (Galarian)')):
            assert (DEFAULT_THRESHOLDS[base]['Great']
                    != DEFAULT_THRESHOLDS[form]['Great'])

    def test_shadow_species_keyed_with_suffix(self):
        # Shadow exports carry the base name in-file; the bundler keys them
        # with the ' (Shadow)' suffix the app expects.
        assert 'Quagsire (Shadow)' in DEFAULT_THRESHOLDS
        assert 'Altaria (Shadow)' in DEFAULT_THRESHOLDS
        assert 'Altaria' in DEFAULT_THRESHOLDS  # base form distinct


class TestProvenanceHelpers:
    def test_has_generated_targets_now_true(self):
        assert has_generated_targets(DEFAULT_THRESHOLDS) is True

    def test_many_species_have_generated_targets(self):
        n = 0
        for leagues in DEFAULT_THRESHOLDS.values():
            for targets in leagues.values():
                if not isinstance(targets, dict):
                    continue
                if any(target_class(s, 'default') == 'generated'
                       for s in targets.values()):
                    n += 1
                    break
        assert n >= 20  # in practice 68

    def test_drop_generated_removes_only_generated(self):
        filtered = drop_generated_targets(DEFAULT_THRESHOLDS)
        # No generated targets survive.
        assert has_generated_targets(filtered) is False
        # Only the hand-maintained expert targets are left.
        assert set(filtered) == {'Florges', 'Baxcalibur'}
        assert filtered['Baxcalibur']['Ultra'] == DEFAULT_THRESHOLDS['Baxcalibur']['Ultra']
        # Florges keeps its preserved Ultra/Master (no generated targets there).
        assert filtered['Florges']['Ultra'] == DEFAULT_THRESHOLDS['Florges']['Ultra']
        assert filtered['Florges']['Master'] == DEFAULT_THRESHOLDS['Florges']['Master']

    def test_provenance_round_trips_when_present(self):
        # A class/source/desc target survives the loader and is honored by
        # target_class / the generated filters.
        toml = (
            '[Testmon.Great."SIM Target"]\n'
            'defense = 130.5\n'
            'stamina = 100\n'
            'class = "generated"\n'
            'source = "pipeline"\n'
            'desc = "beats the test dummy"\n'
        )
        data = tomllib.loads(toml)
        spec = data['Testmon']['Great']['SIM Target']
        assert spec['class'] == 'generated'
        assert spec['source'] == 'pipeline'
        assert spec['desc'] == 'beats the test dummy'
        assert isinstance(spec['defense'], float)
        assert isinstance(spec['stamina'], int)
        assert target_class(spec, 'default') == 'generated'
        assert has_generated_targets(data) is True
        assert drop_generated_targets(data) == {}


class TestLoaderRobustness:
    def test_missing_file_raises(self, tmp_path):
        with pytest.raises(Exception):
            load_bundled_thresholds(tmp_path / 'nope.toml')

    def test_corrupt_file_raises(self, tmp_path):
        bad = tmp_path / 'bad.toml'
        bad.write_text('this is = not valid = toml [[[')
        with pytest.raises(Exception):
            load_bundled_thresholds(bad)

    def test_bundled_path_points_at_packaged_asset(self):
        assert BUNDLED_THRESHOLDS_PATH.name == 'default_thresholds.toml'
        assert BUNDLED_THRESHOLDS_PATH.exists()


class TestBundlerRegressionGuards:
    """Pin two bugs the re-dive pipeline hit on 2026-06-26, both of which kept
    the suite green at the time:
      * bundle_into_app.py double-quoted already-quoted species headers,
        grafting junk keys like '"Corsola (Galarian)"' (literal quote chars in
        the key) and silently NOT updating those species;
      * that same skipped-update path left a contributor's personal handle in a
        species' `sources` string instead of replacing it with the scrubbed
        source. Per the privacy rule the handle may live only in .md dev docs /
        git history, never in shipped (bundled) data.
    """

    # Personal handles that must never appear in shipped thresholds, stored as
    # (length, sha256 of the lowercased handle) so the names themselves never
    # appear in source. Matching ignores case and non-alphanumerics, so
    # "Some_Handle" and "some handle" both hit "somehandle".
    FORBIDDEN_HANDLE_DIGESTS = (
        (12, 'b437ed48f82e63455d7d0f1c0cac110ce6dca701afae72cf65bb4899c5bc92df'),
        (10, '1ea67162825241112dd0ab37a674d360fcc44a87b30cf66aa2cd31a36cd675ff'),
    )

    @classmethod
    def _handle_hits(cls, text):
        """Indices of FORBIDDEN_HANDLE_DIGESTS entries found in ``text``."""
        flat = re.sub(r'[^a-z0-9]', '', text.lower())
        hits = []
        for i, (n, digest) in enumerate(cls.FORBIDDEN_HANDLE_DIGESTS):
            windows = {flat[j:j + n] for j in range(len(flat) - n + 1)}
            if any(hashlib.sha256(w.encode()).hexdigest() == digest
                   for w in windows):
                hits.append(i)
        return hits

    def test_handle_scanner_self_test(self):
        # Positive control: the scanner must find a planted handle. Digest of
        # a dummy handle, checked through the same code path.
        dummy = 'zzplantedzz'
        saved = self.FORBIDDEN_HANDLE_DIGESTS
        try:
            type(self).FORBIDDEN_HANDLE_DIGESTS = (
                (len(dummy), hashlib.sha256(dummy.encode()).hexdigest()),)
            assert self._handle_hits('x ZZ_planted-ZZ y') == [0]
            assert self._handle_hits('nothing here') == []
        finally:
            type(self).FORBIDDEN_HANDLE_DIGESTS = saved

    def test_no_junk_double_quoted_species_keys(self):
        for species in DEFAULT_THRESHOLDS:
            assert '"' not in species, f'junk (double-quoted) species key: {species!r}'

    def test_no_private_handles_in_bundled_dict(self):
        def strings(obj):
            if isinstance(obj, dict):
                for k, v in obj.items():
                    yield k
                    yield from strings(v)
            elif isinstance(obj, list):
                for v in obj:
                    yield from strings(v)
            elif isinstance(obj, str):
                yield obj
        blob = '\n'.join(strings(DEFAULT_THRESHOLDS))
        hits = self._handle_hits(blob)
        assert not hits, f'private handle(s) #{hits} present in bundled thresholds'

    def test_no_private_handles_in_bundled_file_text(self):
        hits = self._handle_hits(BUNDLED_THRESHOLDS_PATH.read_text())
        assert not hits, f'private handle(s) #{hits} present in {BUNDLED_THRESHOLDS_PATH}'
