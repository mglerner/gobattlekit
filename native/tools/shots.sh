#!/bin/bash
# The standard screenshot set: every route, light and dark, plus the states that tend to break.
# Called by `make shots`. Adapted from the cocktail repo's tools/shots.sh. To cover a new state, add a line; the name becomes the file name.
#
# One worker per simulator slot goes through the whole list and makes the pictures that no other worker has
# claimed. ONLY='target*' in the environment makes just the pictures with such names. WORK holds the claims; only the workers, which this script starts itself, get it as an argument.
set -u
OUT=${1:?output folder}
WORK=${2:-}
tools=$(dirname "$0")
LOCK=/Users/mglerner/coding/cocktail/tools/xc-lock.sh

if [ -n "$WORK" ]; then
    "$tools/simulator.sh" prepare || exit 1
    shot() {
        local name=$1
        shift
        [[ $name == ${ONLY:-*} ]] || return 0
        [ ! -e "$WORK/finished" ] && mkdir "$WORK/$name.claimed" 2>/dev/null || return 0
        "$tools/simulator.sh" shot "$OUT/$name.png" -noAnimations "$@" && touch "$WORK/$name.ok"
    }
else
    [ -n "${ONLY:-}" ] || rm -rf "$OUT"
    mkdir -p "$OUT"
    WORK=$(mktemp -d "$OUT-work.XXXXXX") || exit 1
    shot() { [[ $1 != ${ONLY:-*} ]] || echo "$1" >> "$WORK/names"; }
fi
both() {
    local name=$1
    shift
    shot "$name" "$@"
    shot "$name-dark" "$@" -appearance dark
}

both box              -fixture box -route box
shot box-AX           -fixture box -route box -textSize AX5
both box-empty        -fixture empty -route box
shot box-empty-AX     -fixture empty -route box -textSize AX5
shot box-ultra        -fixture box -route box -league ultra
shot box-big          -fixture big -route box
both pokemon          -fixture box -route pokemon:medicham
shot pokemon-AX       -fixture box -route pokemon:medicham -textSize AX5
both pokemon-targets  -fixture box -route pokemon:medicham -scroll 1550
shot pokemon-targets-AX -fixture box -route pokemon:medicham -scroll 6000 -textSize AX5
shot pokemon-end      -fixture box -route pokemon:medicham -scroll 9000
# Over the CP cap, not evolved yet, nothing met, no targets, no copies, one with a caveat, a long name.
shot pokemon-overcap  -fixture box -route pokemon:gyarados -scroll 400
shot pokemon-misses   -fixture box -route pokemon:altaria
shot pokemon-untargeted -fixture box -route pokemon:gyarados
shot pokemon-none     -fixture empty -route pokemon:tinkaton
shot pokemon-caveat   -fixture empty -route pokemon:aegislash_blade
shot pokemon-long     -fixture box -route pokemon:corsola_galarian -textSize XXXL
shot pokemon-listed   -fixture box -route pokemon:florges -league master
# Targets: the list by filter, one target, the form, an import.
both targets          -fixture targets -route targets
both targets-mine     -fixture targets -route targets:mine
shot targets-simulated -fixture box -route targets:simulated
shot targets-handwritten -fixture box -route targets:handwritten -league ultra
both targets-empty    -fixture empty -route targets:mine
shot targets-empty-AX -fixture empty -route targets:mine -textSize AX5
both target           -fixture targets -route 'target:great/stunfisk_galarian/Gen bulk 130.30'
shot target-AX        -fixture targets -route 'target:great/stunfisk_galarian/Gen bulk 130.30' -textSize AX5
shot target-end       -fixture targets -route 'target:great/medicham/Gen bulk 140.33' -scroll 700
shot target-outdated  -fixture box -route 'target:ultra/baxcalibur/General Bulk (def >= 120)' -league ultra
shot target-mine      -fixture targets -route target:mine/00000000-0000-0000-0000-000000000001
both target-new       -fixture targets -route target-new:Medicham
shot target-new-AX    -fixture targets -route target-new:Medicham -textSize AX5
shot target-edit      -fixture targets -route target-edit:00000000-0000-0000-0000-000000000001
shot target-edit-end  -fixture targets -route target-edit:00000000-0000-0000-0000-000000000001 -scroll end
shot target-copy      -fixture targets -route 'target-copy:ultra/florges/Inadequance' -scroll end
import='target-import:{"Medicham": {"Great": {"Mirror bulk": {"attack": 0, "defense": 139.5, "stamina": 0, "source": "pogodives.com"}, "The three I want": {"ivs": [[7,15,13],[6,15,14]]}}}, "Medicham (Shiny)": {"Great": {"Mirror bulk": {"defense": 139.5}}}}'
both target-import    -fixture targets -route "$import"
shot target-import-AX -fixture targets -route "$import" -textSize AX5
shot target-import-bad -fixture targets -route 'target-import:{"Medicham": {"Great": {"Bulk": {"defence": 139.5}}}}'
both practice         -fixture box -route practice
both search           -fixture box -route search
shot targets-AX       -fixture targets -route targets -textSize AX5
shot practice-AX      -fixture box -route practice -textSize AX5
shot search-AX        -fixture box -route search -textSize AX5
both settings         -fixture box -route settings
shot settings-AX      -fixture box -route settings -textSize AX5
shot settings-end     -fixture box -route settings -scroll end

# A worker that comes to the end of the list: every picture is claimed.
if [ -n "${2:-}" ]; then touch "$WORK/finished"; exit; fi

trap 'rm -rf "$WORK"' EXIT
# The workers stop after the picture they are at.
trap 'touch "$WORK/finished"; wait; exit 130' INT TERM HUP
for i in $(seq 1 "${XC_SLOTS:-4}"); do
    (
        told=
        until [ -e "$WORK/finished" ]; do
            "$LOCK" --try "$0" "$OUT" "$WORK"
            [ $? -eq 75 ] || break
            [ -n "$told" ] || echo "shots.sh: worker $i waits for a free simulator slot" >&2
            told=1
            sleep 2
        done
    ) &
done
wait

failed=0
while read -r name; do
    [ -e "$WORK/$name.ok" ] || { failed=$((failed + 1)); echo "FAILED: $name" >&2; }
done < "$WORK/names"
echo "$(ls "$OUT" | wc -l | tr -d ' ') pictures in $OUT, $failed failed"
[ "$failed" -eq 0 ]
