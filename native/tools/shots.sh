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
both box-ultra-builds -fixture builds -route box -league ultra
shot box-ultra-withheld -fixture builds -route box -league ultra -gameDataChanged
both box-master       -fixture box -route box -league master
both box-withheld     -fixture box -route box -network newer
shot box-withheld-AX  -fixture box -route box -network newer -textSize AX5
shot box-big          -fixture big -route box
both pokemon          -fixture box -route pokemon:medicham
shot pokemon-AX       -fixture box -route pokemon:medicham -textSize AX5
both pokemon-targets  -fixture box -route pokemon:medicham -scroll 2050
shot pokemon-targets-AX -fixture box -route pokemon:medicham -scroll 12500 -textSize AX5
# Over the CP cap, not evolved yet, nothing met, no targets, no copies, one with a caveat, a long name.
shot pokemon-overcap  -fixture box -route pokemon:gyarados -scroll 400
shot pokemon-misses   -fixture box -route pokemon:altaria
shot pokemon-misses-AX -fixture box -route pokemon:altaria -textSize AX5
shot pokemon-untargeted -fixture box -route pokemon:gyarados
shot pokemon-none     -fixture empty -route pokemon:tinkaton
shot pokemon-caveat   -fixture empty -route pokemon:aegislash_blade
shot pokemon-long     -fixture box -route pokemon:corsola_galarian -textSize XXXL
shot pokemon-listed   -fixture box -route pokemon:florges -league master
# One species for each state of the page: see BuildsFixture.swift.
both pokemon-builds     -fixture builds -route pokemon:quagsire
shot pokemon-builds-AX  -fixture builds -route pokemon:quagsire -textSize AX5
shot pokemon-builds-even -fixture builds -route pokemon:quagsire -preset even
both pokemon-reachable  -fixture builds -route pokemon:quagsire -scroll 1150
shot pokemon-reachable-AX -fixture builds -route pokemon:quagsire -scroll 6500 -textSize AX5
both pokemon-floors     -fixture builds -route pokemon:quagsire -scroll 2050
shot pokemon-floors-AX  -fixture builds -route pokemon:quagsire -scroll 9500 -textSize AX5
both pokemon-copy       -fixture builds -route pokemon:quagsire -openCopy 0/13/0 -scroll 1150
shot pokemon-copy-AX    -fixture builds -route pokemon:quagsire -openCopy 0/13/0 -scroll 6500 -textSize AX5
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
both pokemon-ultra      -fixture builds -route pokemon:talonflame -league ultra
shot pokemon-ultra-AX   -fixture builds -route pokemon:talonflame -league ultra -textSize AX5
shot pokemon-ultra-high -fixture builds -route pokemon:florges -league ultra
shot pokemon-ultra-copies -fixture builds -route pokemon:talonflame -league ultra -scroll 750
shot pokemon-ultra-builds -fixture builds -route pokemon:talonflame -league ultra -scroll 2000
shot pokemon-master     -fixture builds -route pokemon:florges -league master
shot pokemon-evolves    -fixture builds -route pokemon:wooper
both pokemon-downloading -fixture builds -route pokemon:quagsire -dive downloading
both pokemon-offline    -fixture builds -route pokemon:quagsire -dive offline
shot pokemon-unreadable -fixture builds -route pokemon:quagsire -dive unreadable
both pokemon-withheld   -fixture builds -route pokemon:quagsire -gameDataChanged
shot pokemon-older      -fixture builds -route pokemon:quagsire -network newerElsewhere -scroll 700
shot compare-withheld   -fixture box -route compare:medicham:7/15/13,9/15/10 -network newer
shot pokemon-big        -fixture big -route pokemon:medicham
both compare            -fixture box -route compare:medicham:7/15/13,9/15/10
shot compare-AX         -fixture box -route compare:medicham:7/15/13,9/15/10 -textSize AX5
both compare-list       -fixture box -route compare:medicham:7/15/13,9/15/10 -scroll 560
shot compare-list-AX    -fixture box -route compare:medicham:7/15/13,9/15/10 -textSize AX5 -scroll 3000
shot compare-rankone    -fixture builds -route compare:lapras:0/10/11
shot compare-six        -fixture builds -route compare:quagsire:0/14/6,1/15/8,0/13/0,5/5/13,15/1/0,12/1/8
shot compare-same       -fixture builds -route compare:azumarill:1/14/11,1/14/12
shot compare-high       -fixture builds -route compare:stunfisk_galarian:0/15/11,12/7/10
shot compare-pvpoke     -fixture box -route compare:medicham:7/15/13,9/15/10 -matchupPlay pvpoke
shot compare-ultra      -fixture builds -route compare:talonflame:12/13/13,6/12/12 -league ultra
shot compare-offline    -fixture box -route compare:medicham:7/15/13,9/15/10 -dive offline
# Questions about copies: one stub model per state, see StubAskModel.
first="-fixture builds -route ask:quagsire -askQuestion Which_one_should_I_power_up_first?"
both ask                -fixture builds -route ask:quagsire
shot ask-AX             -fixture builds -route ask:quagsire -textSize AX5
for state in good contradicts garbage slow unavailable; do
    both "ask-$state"     $first -askModel $state
    shot "ask-$state-AX"  $first -askModel $state -textSize AX5
done
shot ask-why            -fixture builds -route ask:quagsire -askQuestion 'why is 0/14/6 ahead of 1/15/8?' -askModel unavailable
shot ask-stardust       -fixture builds -route ask:quagsire -askQuestion "which should I power up first if I'm short on stardust?" -askModel unavailable
shot ask-buddy          -fixture builds -route ask:sableye -askQuestion 'is any of these worth a best buddy?' -askModel unavailable
shot ask-nothing        -fixture builds -route ask:quagsire -askQuestion "what's the weather like" -askModel unavailable
shot ask-offline        -fixture builds -route ask:quagsire -askQuestion 'why is 0/14/6 ahead of 1/15/8?' -askModel unavailable -dive offline
shot ask-compare        -fixture builds -route ask:quagsire:0/13/0,1/15/8 -askModel good
shot ask-ultra          -fixture builds -route ask:talonflame -league ultra -askQuestion 'why is 12/13/13 ahead of 6/12/12?' -askModel unavailable
shot ask-none           -fixture empty -route ask:quagsire
shot settings-ask       -fixture box -route settings -askModel good -scroll end
# Getting Pokemon in: checking one, what was typed in, imports, the older app's data.
both check            -fixture box -route check:azumarill
both check-miss       -fixture box -route check:azumarill,4/14/11
shot check-met        -fixture box -route check:azumarill,15/0/0,817
shot check-nocp       -fixture box -route check:marill,15/0/0
shot check-wrongcp    -fixture box -route check:azumarill,4/14/11,801
shot check-overcap    -fixture box -route check:azumarill,12/15/14,1749
shot check-untargeted -fixture box -route check:gyarados,0/15/15
shot check-ultra      -fixture builds -route check:talonflame,13/13/13 -league ultra
shot check-ultra-waiting -fixture builds -route check:talonflame -league ultra
shot check-only       -fixture empty -route check:quagsire_shadow,0/15/15
shot check-pick       -fixture box -route check
shot check-AX         -fixture box -route check:azumarill -textSize AX5
shot check-answer-AX  -fixture box -route check:marill,4/14/11 -textSize AX5
both entries          -fixture box -route entries
shot entries-AX       -fixture box -route entries -textSize AX5
shot entries-empty    -fixture empty -route entries
both import           -fixture box -import box
shot import-new       -fixture builds -import box
shot import-AX        -fixture box -import box -textSize AX5
shot import-damaged   -fixture box -import damaged
shot import-typing    -fixture box -route check:azumarill,4/14/11 -share box
shot import-typing-AX -fixture box -route check:azumarill,4/14/11 -share box -textSize AX5
shot import-damaged-sheet -fixture box -route settings -import damaged
shot import-quiz      -fixture box -import box -quizRunning -seed 9
shot import-quiz-AX   -fixture box -import box -quizRunning -seed 9 -textSize AX5
both receipt          -fixture legacy
shot receipt-merge-import -fixture legacy -import box
shot receipt-AX       -fixture legacy-damaged -route receipt -textSize AX5
both receipt-damaged  -fixture legacy-damaged
shot receipt-unreadable -fixture legacy-damaged -route unreadable
shot receipt-changed  -fixture legacy-changed
shot receipt-lost     -fixture legacy-lost
# Data that cannot be read, and an empty Box after the older app.
shot box-lost         -fixture lost
shot box-lost-AX      -fixture lost -textSize AX5
shot box-previous     -fixture previous
shot box-notopened    -fixture newer-data
shot box-empty-legacy -fixture legacy-targets -route box
shot box-legacy       -fixture legacy -route box
both practice         -fixture practice -route practice
shot practice-fresh   -fixture empty -route practice -league ultra
# Quizzes: a question, a wrong pick, the answer (found or not), the result.
# A round against a team of three. Its questions: read, count; read, count; read, count, call, call again.
team="-fixture practice -route quiz:team -seed 5"
four=right,next,right,next,right,next,right,next
calls=$four,right,next,right,next
both team-hub         -fixture empty -route practice
shot team-hub-ultra   -fixture practice -route practice -league ultra
shot team-hub-master  -fixture empty -route practice -league master
shot team-hub-AX      -fixture empty -route practice -textSize AX5
both team-read        $team
shot team-read-right  $team -play right
shot team-read-missed $team -play wrong
shot team-read-AX     $team -textSize AX5
both team-count       $team -play right,next
both team-count-right $team -play right,next,right
shot team-count-few   $team -play right,next,few
shot team-count-many  $team -play right,next,many
shot team-count-shown $team -play right,next,show
shot team-count-AX    $team -play right,next -textSize AX5
shot team-count-missed-AX $team -play right,next,few -textSize AX5
shot team-again       $team -play right,next,few,next,right,next,right,next
shot team-again-back  $team -play right,next,few,next,right,next,right,next,right,next
both team-call        $team -play $calls -laneTurn 5
both team-call-flood  $team -play $calls,flood
shot team-call-right  $team -play $calls,right
shot team-call-early  $team -play $calls,early
shot team-call-late   $team -play $calls,late
shot team-call-again  $team -play $calls,right,next -laneTurn 3
shot team-call-again-missed $team -play $calls,early,next -laneTurn 1
shot team-call-still  $team -play $calls,move,move,move -stillCalls
shot team-call-still-AX $team -play $calls,move,move -stillCalls -textSize AX5
shot team-call-AX     $team -play $calls -laneTurn 5 -textSize AX5
shot team-notice      $team -play right,next -share box
shot team-count-XXXL  $team -play right,next,few -textSize XXXL
shot team-read-XXXL   $team -play wrong -textSize XXXL
both team-end         $team -play right,next,few,next,right,next,right,next,right,next,right,next,right,next,early,next,right,next
shot team-end-perfect $team -play $calls,right,next,right,next
shot team-end-early   $team -play right,next,right,next,wrong,end
shot team-end-AX      $team -play right,next,few,next,right,next,right,next,right,next,right,next,right,next,early,next,right,next -textSize AX5
great="-route quiz:move_count_great -seed 5"
both quiz-moves       -fixture practice $great
shot quiz-moves-AX    -fixture practice $great -textSize AX5
both quiz-moves-wrong -fixture practice $great -play wrong
both quiz-moves-right -fixture practice $great -play wrong,right
shot quiz-moves-right-AX -fixture practice $great -play wrong,right -textSize AX5
both quiz-streak      -fixture practice $great -play right,next,right,next,right,next,right
shot quiz-moves-out   -fixture practice $great -play wrong,wrong,wrong
shot quiz-moves-four  -fixture practice $great -play right,next,right,next,right,next,wrong,right
shot quiz-moves-four-AX -fixture practice $great -play right,next,right,next,right,next -textSize AX5
both quiz-timing      -fixture practice -route quiz:timing -seed 6 -play wrong
shot quiz-timing-AX   -fixture practice -route quiz:timing -seed 6 -textSize AX5
both quiz-timing-right -fixture practice -route quiz:timing -seed 6 -play right,next,wrong,right
shot quiz-timing-right-AX -fixture practice -route quiz:timing -seed 6 -play right,next,wrong,right -textSize AX5
shot quiz-timing-same -fixture practice -route quiz:timing -seed 6 -play right
both quiz-types       -fixture practice -route quiz:type -seed 9
shot quiz-moves-end-AX -fixture practice $great -play wrong -scroll end -textSize AX5
shot quiz-timing-end-AX -fixture practice -route quiz:timing -seed 6 -play right,next,wrong,right -scroll end -textSize AX5
shot quiz-types-end-AX -fixture practice -route quiz:type -seed 9 -scroll end -textSize AX5
shot quiz-types-XXXL  -fixture practice -route quiz:type -seed 9 -textSize XXXL
shot quiz-timing-XXXL -fixture practice -route quiz:timing -seed 6 -play right,next,wrong,right -textSize XXXL
shot quiz-types-AX    -fixture practice -route quiz:type -seed 9 -textSize AX5
both quiz-types-wrong -fixture practice -route quiz:type -seed 9 -play right,next,wrong
both quiz-summary     -fixture practice $great -play right,next,wrong,right,next,wrong,wrong,wrong,end
shot quiz-summary-AX  -fixture practice $great -play right,next,wrong,right,next,wrong,wrong,wrong,end -textSize AX5
shot quiz-summary-perfect -fixture empty -route quiz:type -seed 9 -play right,next,right,end
shot quiz-summary-best -fixture practice $great -play right,next,right,end
shot practice-AX      -fixture practice -route practice -textSize AX5
# Targets: the list by filter, one target, the form, an import.
both targets          -fixture targets -route targets
both targets-mine     -fixture targets -route targets:mine
shot targets-simulated -fixture box -route targets:simulated
shot targets-handwritten -fixture box -route targets:handwritten -league ultra
shot targets-simulated-ultra -fixture box -route targets:simulated -league ultra
both targets-empty    -fixture empty -route targets:mine
shot targets-empty-AX -fixture empty -route targets:mine -textSize AX5
both target           -fixture targets -route 'target:great/stunfisk_galarian/Gen bulk 130.30'
shot target-AX        -fixture targets -route 'target:great/stunfisk_galarian/Gen bulk 130.30' -textSize AX5
shot target-end       -fixture targets -route 'target:great/medicham/Gen bulk 140.33' -scroll 700
# The older app's targets that were set aside, and game data newer than the targets.
shot targets-setaside -fixture legacy-damaged -route targets:mine -league master
shot pokemon-newdata  -fixture box -route pokemon:medicham -network newer -scroll 1550
shot target-newdata   -fixture box -route 'target:great/medicham/Gen attack 114.28' -network newer
shot target-nocp      -fixture builds -route 'target:great/jellicent/Gen bulk 127.57'
shot pokemon-off      -fixture legacy -route pokemon:medicham -scroll 1500
shot pokemon-prevo-high -fixture box -route pokemon:baxcalibur
shot search-nocp      -fixture builds -route search:jellicent
shot check-fewer      -fixture builds -route check:sableye,13/3/8
shot pokemon-newdata-search -fixture box -route pokemon:medicham -network newer -scroll 9000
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
both search           -fixture box -route search
shot targets-AX       -fixture targets -route targets -textSize AX5
shot search-empty     -fixture empty -route search
both search-results   -fixture box -route search:medi
shot search-results-AX -fixture box -route search:medi -textSize AX5
shot search-ivs       -fixture box -route search:7/15
shot search-none      -fixture box -route search:xyzzy
shot search-none-AX   -fixture box -route search:xyzzy -textSize AX5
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
shot help-team        -fixture box -route settings:help.team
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
