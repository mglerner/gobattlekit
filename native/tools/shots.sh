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
both targets          -fixture box -route targets
both practice         -fixture box -route practice
both search           -fixture box -route search
shot search-empty     -fixture empty -route search
both search-results   -fixture box -route search:medi
shot search-results-AX -fixture box -route search:medi -textSize AX5
shot search-ivs       -fixture box -route search:7/15
shot search-none      -fixture box -route search:xyzzy
shot search-none-AX   -fixture box -route search:xyzzy -textSize AX5
shot targets-AX       -fixture box -route targets -textSize AX5
shot practice-AX      -fixture box -route practice -textSize AX5
shot search-AX        -fixture box -route search -textSize AX5
both settings         -fixture box -route settings
shot settings-AX      -fixture box -route settings -textSize AX5
shot settings-end     -fixture box -route settings -scroll end
both data             -fixture box -route settings:data
shot data-AX          -fixture box -route settings:data -textSize AX5
shot data-end         -fixture box -route settings:data -scroll end
shot data-end-AX      -fixture box -route settings:data -scroll end -textSize AX5
shot data-stale       -fixture box -route settings:data -network stale
both data-offline     -fixture box -route settings:data -network offline
shot data-notfound    -fixture box -route settings:data -network notFound
shot data-updating    -fixture box -route settings:data -network updating
both data-newer       -fixture box -route settings:data -network newer
both backup           -fixture box -route settings:backup
shot backup-AX        -fixture box -route settings:backup -textSize AX5
shot help             -fixture box -route settings:help
both help-start       -fixture box -route settings:help.start
shot help-start-AX    -fixture box -route settings:help.start -textSize AX5
shot help-pokemon     -fixture box -route settings:help.pokemon
shot help-targets     -fixture box -route settings:help.targets
shot help-timing      -fixture box -route settings:help.timing
both credits          -fixture box -route settings:credits
shot credits-AX       -fixture box -route settings:credits -textSize AX5
shot credits-end      -fixture box -route settings:credits -scroll end
shot legal            -fixture box -route settings:legal
shot about            -fixture box -route settings:about
shot about-AX         -fixture box -route settings:about -textSize AX5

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
