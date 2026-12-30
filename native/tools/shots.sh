#!/bin/bash
# The standard screenshot set: every route, light and dark, plus the states that tend to break.
# Called by `make shots`. Adapted from the cocktail repo's tools/shots.sh. To cover a new state, add a line; the name becomes the file name.
#
# One worker per simulator slot goes through the whole list and makes the pictures that no other worker has
# claimed. WORK holds the claims; only the workers, which this script starts itself, get it as an argument.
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
        [ ! -e "$WORK/finished" ] && mkdir "$WORK/$name.claimed" 2>/dev/null || return 0
        "$tools/simulator.sh" shot "$OUT/$name.png" -noAnimations "$@" && touch "$WORK/$name.ok"
    }
else
    rm -rf "$OUT"
    mkdir -p "$OUT"
    WORK=$(mktemp -d "$OUT-work.XXXXXX") || exit 1
    shot() { echo "$1" >> "$WORK/names"; }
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
# One species for each state of the page: see BuildsFixture.swift.
both pokemon-builds     -fixture builds -route pokemon:quagsire
shot pokemon-builds-AX  -fixture builds -route pokemon:quagsire -textSize AX5
shot pokemon-builds-even -fixture builds -route pokemon:quagsire -preset even
both pokemon-reachable  -fixture builds -route pokemon:quagsire -scroll 1150
shot pokemon-reachable-AX -fixture builds -route pokemon:quagsire -scroll 6500 -textSize AX5
both pokemon-floors     -fixture builds -route pokemon:quagsire -scroll 2050
shot pokemon-floors-AX  -fixture builds -route pokemon:quagsire -scroll 9500 -textSize AX5
shot pokemon-end        -fixture builds -route pokemon:quagsire -scroll 9000
shot pokemon-tie        -fixture builds -route pokemon:azumarill
shot pokemon-one        -fixture builds -route pokemon:lapras
shot pokemon-nobuild    -fixture builds -route pokemon:clodsire
shot pokemon-allhigh    -fixture builds -route pokemon:corviknight
shot pokemon-somehigh   -fixture builds -route pokemon:stunfisk_galarian
shot pokemon-bestbuddy  -fixture builds -route pokemon:sableye
shot pokemon-nolevel    -fixture builds -route pokemon:jellicent
shot pokemon-neither    -fixture builds -route pokemon:gyarados
shot pokemon-floorsonly -fixture builds -route pokemon:baxcalibur -league ultra
shot pokemon-ultra      -fixture builds -route pokemon:talonflame -league ultra
shot pokemon-master     -fixture builds -route pokemon:florges -league master
shot pokemon-evolves    -fixture builds -route pokemon:wooper
both pokemon-downloading -fixture builds -route pokemon:quagsire -dive downloading
both pokemon-offline    -fixture builds -route pokemon:quagsire -dive offline
shot pokemon-unreadable -fixture builds -route pokemon:quagsire -dive unreadable
both pokemon-withheld   -fixture builds -route pokemon:quagsire -gameDataChanged
shot pokemon-none       -fixture empty -route pokemon:tinkaton
shot pokemon-caveat     -fixture empty -route pokemon:aegislash_blade
shot pokemon-big        -fixture big -route pokemon:medicham
both compare            -fixture box -route compare:medicham:7/15/13,9/15/10
shot compare-AX         -fixture box -route compare:medicham:7/15/13,9/15/10 -textSize AX5
both compare-list       -fixture box -route compare:medicham:7/15/13,9/15/10 -scroll 560
shot compare-list-AX    -fixture box -route compare:medicham:7/15/13,9/15/10 -textSize AX5 -scroll 3000
shot compare-rankone    -fixture builds -route compare:lapras:0/10/11
shot compare-six        -fixture builds -route compare:quagsire:0/14/6,1/15/8,0/13/0,5/5/13,15/1/0,12/1/8
shot compare-same       -fixture builds -route compare:azumarill:1/14/11,1/14/12
shot compare-high       -fixture builds -route compare:stunfisk_galarian:0/15/11,12/7/10
shot compare-pvpoke     -fixture box -route compare:medicham:7/15/13,9/15/10 -play pvpoke
shot compare-offline    -fixture box -route compare:medicham:7/15/13,9/15/10 -dive offline
both targets          -fixture box -route targets
both practice         -fixture box -route practice
both search           -fixture box -route search
shot targets-AX       -fixture box -route targets -textSize AX5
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
