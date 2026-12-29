#!/usr/bin/env python3
"""Export-only pass: re-derive the app's Great-league thresholds from the
NEWEST existing replay blob of every species in gopvpsim's live dive
registry. No dives, no sims; the gopvpsim checkout is only read.

Run with the gopvpsim venv interpreter (the gobattlekit venv has no numpy):

    /Users/mglerner/coding/gopvpsim/.venv/bin/python export_only_from_blobs.py
        [--preflight-only] [--curation FILE] [--out DIR]

Output goes to a NEW folder, out/<YYYYMMDD_HHMMSS>/ (gitignored): one
<species>[_shadow]_great.toml / _parity.json / _verification.md per roster
entry, plus manifest.json (entry -> blob, bake stamps, output stem), which
bundle_into_app.py --replace-great checks for completeness.

PREFLIGHT, all of it before anything is written. It exits non-zero, listing
every problem, if any roster entry:
  * has no blob, or has two pages in the registry (blob file names carry no
    moveset, so the pages could not be told apart);
  * resolves to a blob that is not that exact species / form / league, or is
    a cup dive (read from INSIDE the blob, not trusted from its name);
  * resolves to a blob older than PvPoke's last moves.json change, or baked
    under other pokemon/move data than gopvpsim's current gamemaster;
  * resolves to a blob without resolved anchors, or whose dive command line
    lacks the registry's moveset pins.

Authored gopvpsim thresholds/*.toml are deliberately NOT used: all are marked
stale since 2026-12-05 and dives no longer load them.
"""
from __future__ import annotations

import argparse
import json
import re
import subprocess
import sys
from datetime import datetime
from pathlib import Path

HERE = Path(__file__).resolve().parent
SIM_DIR = Path((HERE / "sibling_path").read_text().strip())
PVPOKE_DIR = SIM_DIR.parent / "pvpoke"
REPLAY_DIR = SIM_DIR / "userdata" / "replay"
LEAGUE = "great"

BLOB_RE = re.compile(r"(\d{8}_\d{6})_(.+)\.replay\.pkl\.gz")
STAMP_FMT = "%Y%m%d_%H%M%S"


# --- selection (stdlib only, unit-tested from the app venv) ----------------

def blob_slug(species: str, league: str, shadow: bool) -> str:
    """The species part of a blob's file name, by the same rule as gopvpsim's
    deep_dive.py: 'Malamar (Mega)' -> 'Malamar_Mega_great'."""
    s = species.replace(" ", "_").replace("(", "").replace(")", "")
    return f"{s}_{league}" + ("_shadow" if shadow else "")


def newest_blob(names, slug: str) -> str | None:
    """Newest file name whose slug is EXACTLY `slug`; None if there is none.

    Exact, because a '*Sableye*' glob also matches Sableye_Mega. Age comes
    from the time stamp in the name, not the mtime.
    """
    stamped = [(m.group(1), n) for n in names
               if (m := BLOB_RE.fullmatch(n)) and m.group(2) == slug]
    return max(stamped)[1] if stamped else None


def blob_time(name: str) -> datetime:
    return datetime.strptime(BLOB_RE.fullmatch(name).group(1), STAMP_FMT)


def check_blob(entry: dict, name: str, blob: dict, cutoff: datetime,
               gm_hash: str) -> list[str]:
    """Problems with using this loaded blob for this roster entry."""
    bad = []
    want = {"species": entry["species"], "league": entry["league"],
            "shadow": bool(entry.get("shadow")), "cup": None}
    got = {"species": blob.get("species"), "league": blob.get("league"),
           "shadow": bool(blob.get("shadow")), "cup": blob.get("cup")}
    if got != want:
        bad.append(f"wrong blob: wanted {want}, blob holds {got}")
    if blob_time(name) < cutoff:
        bad.append(f"older than the last move change ({cutoff:%Y-%m-%d %H:%M})")
    baked = (blob.get("bake_stamp") or {}).get("gamemaster_hash")
    if baked != gm_hash:
        bad.append(f"baked under gamemaster {baked}, current is {gm_hash}")
    if not (blob.get("slayer_iter_result") or {}).get("resolved_anchors"):
        bad.append("no resolved anchors")
    pins = entry.get("extra_args") or []
    missing = [a for a in pins if a not in (blob.get("cli_args_str") or "")]
    if missing:
        bad.append(f"dive command line lacks registry pins {missing}")
    return bad


# --- gopvpsim / pvpoke lookups ---------------------------------------------

def load_roster() -> tuple[list[dict], list[str]]:
    """(Great-league registry entries, skipped synthetic species).

    Cup dives are out: a different meta. So are gopvpsim's synthetic variants
    ('Minior (Core only)'): PvPoke's gamemaster has no such species, so the
    app could never match one.
    """
    sys.path.insert(0, str(SIM_DIR / "scripts"))
    import dive_registry
    from gopvpsim.data import SPECIES_VARIANTS
    gl = [d for d in dive_registry.all_dives()
          if d["league"] == LEAGUE and not d.get("cup")]
    return ([d for d in gl if d["species"] not in SPECIES_VARIANTS],
            [d["species"] for d in gl if d["species"] in SPECIES_VARIANTS])


def last_move_change() -> tuple[datetime, str]:
    """(local time, 'hash subject') of PvPoke's last commit to moves.json."""
    out = subprocess.run(
        ["git", "-C", str(PVPOKE_DIR), "log", "-1", "--format=%ct %h %s", "--",
         "src/data/gamemaster/moves.json"],
        check=True, capture_output=True, text=True).stdout.strip()
    epoch, label = out.split(" ", 1)
    return datetime.fromtimestamp(int(epoch)), label


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--preflight-only", action="store_true")
    ap.add_argument("--curation", type=Path, default=HERE / "curation.toml")
    ap.add_argument("--out", type=Path, default=None,
                    help="output folder; must not exist yet "
                         "(default: out/<run time>)")
    args = ap.parse_args(argv)
    started = datetime.now()
    out = args.out or HERE / "out" / started.strftime(STAMP_FMT)
    if out.exists():
        raise SystemExit(f"{out} exists; refusing to mix two exports")

    import export_thresholds
    roster, skipped = load_roster()
    import sweep_cache  # gopvpsim/scripts, put on sys.path by load_roster
    gm_hash = sweep_cache.gamemaster_hash()
    cutoff, cutoff_label = last_move_change()
    print(f"roster: {len(roster)} Great entries; skipped synthetic: {skipped}")
    print(f"cutoff: {cutoff:%Y-%m-%d %H:%M} (pvpoke {cutoff_label}); "
          f"gamemaster {gm_hash}")

    names = [p.name for p in REPLAY_DIR.iterdir()]
    problems, manifest, seen = [], [], set()
    for d in roster:
        shadow = bool(d.get("shadow"))
        slug = blob_slug(d["species"], LEAGUE, shadow)
        if slug in seen:
            problems.append(f"{slug}: more than one registry page")
            continue
        seen.add(slug)
        name = newest_blob(names, slug)
        if name is None:
            problems.append(f"{slug}: no blob")
            continue
        blob = export_thresholds.load_blob(REPLAY_DIR / name)
        problems += [f"{slug} <- {name}: {p}"
                     for p in check_blob(d, name, blob, cutoff, gm_hash)]
        stamp = blob.get("bake_stamp") or {}
        manifest.append({
            "species": d["species"], "shadow": shadow, "blob": name,
            "engine_hash": stamp.get("engine_hash"),
            "gamemaster_hash": stamp.get("gamemaster_hash"),
            "stem": export_thresholds.slugify(d["species"])
                    + ("_shadow" if shadow else "") + f"_{LEAGUE}",
        })
        print(f"  {slug} <- {name}")
    if problems:
        print("PREFLIGHT FAILED, nothing written:", *problems, sep="\n  ")
        return 1
    print(f"PREFLIGHT OK: {len(manifest)} blobs")
    if args.preflight_only:
        return 0

    for m in manifest:
        print(f"=== {m['stem']}")
        export_thresholds.main([str(REPLAY_DIR / m["blob"]),
                                "--curation", str(args.curation),
                                "--out", str(out)])
    # Written last: its presence means every export above succeeded.
    (out / "manifest.json").write_text(json.dumps({
        "generated": started.isoformat(timespec="seconds"),
        "move_cutoff": f"{cutoff.isoformat()} {cutoff_label}",
        "skipped_synthetic": skipped, "entries": manifest}, indent=2) + "\n")
    print(f"DONE: {len(manifest)} exports in {out}")
    return 0


if __name__ == "__main__":
    import os
    # Read-only input: no .pyc files in the gopvpsim checkout, and serve its
    # cached gamemaster whatever its age instead of refetching over it.
    sys.dont_write_bytecode = True
    os.environ["GOPVPSIM_PIN_DATA_CACHE"] = "1"
    sys.exit(main())
