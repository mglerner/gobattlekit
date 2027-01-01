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
shot box-builds       -fixture builds -route box
both box-ultra-builds -fixture builds -route box -league ultra
shot box-ultra-withheld -fixture builds -route box -league ultra -gameDataChanged
both box-master       -fixture box -route box -league master
both box-withheld     -fixture box -route box -network newer
shot box-withheld-AX  -fixture box -route box -network newer -textSize AX5
# Medicham is an opponent of Quagsire and has changed: the results stay, with their date.
both box-dated        -fixture builds -route box -network newer
shot box-big          -fixture big -route box
both pokemon          -fixture box -route pokemon:medicham
shot pokemon-AX       -fixture box -route pokemon:medicham -textSize AX5
both pokemon-targets  -fixture box -route pokemon:medicham -scroll 3400
shot pokemon-targets-AX -fixture box -route pokemon:medicham -scroll 18700 -textSize AX5
# Over the CP cap, not evolved yet, nothing met, no targets, no copies, one with a caveat, a long name.
shot pokemon-overcap  -fixture box -route pokemon:gyarados -scroll 800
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
both pokemon-reachable  -fixture builds -route pokemon:quagsire -scroll 2700
shot pokemon-reachable-AX -fixture builds -route pokemon:quagsire -scroll 13200 -textSize AX5
both pokemon-floors     -fixture builds -route pokemon:quagsire -scroll 3350
shot pokemon-floors-AX  -fixture builds -route pokemon:quagsire -scroll 18500 -textSize AX5
both pokemon-copy       -fixture builds -route pokemon:quagsire -openCopy 0/13/0 -scroll 2050
shot pokemon-copy-AX    -fixture builds -route pokemon:quagsire -openCopy 0/13/0 -scroll 11500 -textSize AX5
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
shot pokemon-ultra-copies -fixture builds -route pokemon:talonflame -league ultra -scroll 1500
shot pokemon-ultra-builds -fixture builds -route pokemon:talonflame -league ultra -scroll 2600
shot pokemon-master     -fixture builds -route pokemon:florges -league master
shot pokemon-evolves    -fixture builds -route pokemon:wooper
# One copy, two, 27 and 620, and the list by build.
shot pokemon-many-one   -fixture many -route pokemon:lapras
shot pokemon-many-two   -fixture many -route pokemon:azumarill
both pokemon-many       -fixture many -route pokemon:sableye
shot pokemon-many-list  -fixture many -route pokemon:sableye -scroll 1500
shot pokemon-many-AX    -fixture many -route pokemon:sableye -scroll 3000 -textSize AX5
both pokemon-many-builds -fixture many -route pokemon:sableye -order build -scroll 620
shot pokemon-many-builds-AX -fixture many -route pokemon:sableye -order build -scroll 3000 -textSize AX5
both pokemon-hundreds   -fixture many -route pokemon:tinkaton
shot pokemon-hundreds-list -fixture many -route pokemon:tinkaton -scroll 1900
shot pokemon-hundreds-all -fixture many -route pokemon:tinkaton -openCopy 11/8/8 -scroll 20000
shot pokemon-hundreds-builds -fixture many -route pokemon:tinkaton -order build -scroll 1800
shot pokemon-hundreds-ultra -fixture many -route pokemon:tinkaton -league ultra
# Which to keep: of 620, 27 with a Mega form, without scores, and a line that is not worth it. Folded and open.
both keep-hundreds      -fixture many -route keep:tinkaton
shot keep-hundreds-AX   -fixture many -route keep:tinkaton -textSize AX5
both keep-hundreds-list -fixture many -route keep:tinkaton -scroll 700
both keep-hundreds-end  -fixture many -route keep:tinkaton -scroll 20000
both keep-hundreds-others -fixture many -route keep:tinkaton -keepOpen others -scroll 5200
shot keep-hundreds-row-AX -fixture many -route keep:tinkaton -scroll 2600 -textSize AX5
both keep-how           -fixture many -route keep:tinkaton -keepOpen how -scroll 420
shot keep-how-AX        -fixture many -route keep:tinkaton -keepOpen how -scroll 1900 -textSize AX5
both keep-forms         -fixture many -route keep:sableye
shot keep-forms-list    -fixture many -route keep:sableye -scroll 900
shot keep-forms-open    -fixture many -route keep:sableye -keepOpen others,unchecked -scroll 20000
both keep-withheld      -fixture many -route keep:tinkaton -gameDataChanged
both pokemon-keep       -fixture many -route pokemon:tinkaton -scroll 380
both keep-dated         -fixture many -route keep:tinkaton -network newer
shot keep-dated-AX      -fixture many -route keep:tinkaton -network newer -textSize AX5
shot keep-two           -fixture many -route keep:azumarill
shot keep-one           -fixture many -route keep:lapras
# The open row: the average score for every number of shields.
both pokemon-shields    -fixture builds -route pokemon:sableye_mega -scroll 850
shot pokemon-shields-even -fixture builds -route pokemon:sableye_mega -preset even -scroll 850
shot pokemon-shields-AX -fixture builds -route pokemon:sableye_mega -scroll 5600 -textSize AX5
# Wins without average scores, and a tie by them.
both pokemon-winsonly   -fixture builds -route pokemon:sableye_mega -dive noAverages
shot pokemon-tie-wins   -fixture builds -route pokemon:azumarill -dive noAverages -preset one_one
# A shadow that the file has as none: the button on the open row, then the copy on the page of the shadow, gone from the Mega's, and the lists.
fix="-fixture builds -correct sableye:14/3/8"
both correct-button     -fixture builds -route pokemon:sableye_mega -scroll 1250
shot correct-button-AX  -fixture builds -route pokemon:sableye_mega -scroll 9450 -textSize AX5
shot correct-toohigh    -fixture builds -route pokemon:corviknight -scroll 300
both correct-shadow     $fix -route pokemon:sableye_shadow -scroll 300
shot correct-shadow-AX  $fix -route pokemon:sableye_shadow -scroll 2550 -textSize AX5
both correct-mega       $fix -route pokemon:sableye_mega
both correct-entries    $fix -route entries
both correct-import     $fix -share box
shot correct-keep       $fix -route keep:sableye_shadow
# A Mega form: its copies are the plain Sableye, some of them over 1500 CP as the Mega, which the game lowers.
both pokemon-mega       -fixture builds -route pokemon:sableye_mega
shot pokemon-mega-AX    -fixture builds -route pokemon:sableye_mega -textSize AX5
shot pokemon-mega-copies -fixture builds -route pokemon:sableye_mega -scroll 1500
shot pokemon-mega-links -fixture builds -route pokemon:sableye_mega -scroll 5000
shot pokemon-mega-none  -fixture empty -route pokemon:sableye_mega
shot pokemon-mega-none-AX -fixture empty -route pokemon:sableye_mega -textSize AX5
shot target-mega-none   -fixture empty -route 'target:great/sableye_mega/Gen bulk 170.26'
shot check-mega         -fixture builds -route check:sableye,4/13/15
both pokemon-downloading -fixture builds -route pokemon:quagsire -dive downloading
both pokemon-offline    -fixture builds -route pokemon:quagsire -dive offline
shot pokemon-unreadable -fixture builds -route pokemon:quagsire -dive unreadable
both pokemon-withheld   -fixture builds -route pokemon:quagsire -gameDataChanged
both pokemon-dated      -fixture builds -route pokemon:quagsire -network newer
shot pokemon-dated-AX   -fixture builds -route pokemon:quagsire -network newer -textSize AX5
shot pokemon-dated-builds -fixture builds -route pokemon:quagsire -network newer -scroll 2700
both compare-dated      -fixture builds -route compare:quagsire:0/14/6,0/13/0 -network newer
shot compare-dated-AX   -fixture builds -route compare:quagsire:0/14/6,0/13/0 -network newer -textSize AX5
both check-dated        -fixture builds -route check:quagsire,4/13/15 -network newer
shot check-dated-AX     -fixture builds -route check:quagsire,4/13/15 -network newer -textSize AX5
both ask-dated          -fixture builds -route ask:quagsire -askModel good -askQuestion Which_one_should_I_power_up_first? -network newer
shot ask-dated-AX       -fixture builds -route ask:quagsire -askModel good -askQuestion Which_one_should_I_power_up_first? -network newer -textSize AX5
shot pokemon-older      -fixture builds -route pokemon:quagsire -network newerElsewhere -scroll 2150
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
# The Practice tab for a new player, one who has begun, one with many known, and one whose data is from the older quizzes.
both practice-new     -fixture empty -route practice
both practice         -fixture practice -route practice
both practice-many    -fixture practice-many -route practice
shot practice-old     -fixture practice-old -route practice
shot practice-ultra   -fixture practice-many -route practice -league ultra
shot practice-master  -fixture empty -route practice -league master
shot practice-AX      -fixture practice-many -route practice -textSize AX5
shot practice-new-AX  -fixture empty -route practice -textSize AX5
both wall             -fixture practice-many -route wall
shot wall-end         -fixture practice-many -route wall -scroll end
shot wall-new         -fixture empty -route wall
shot wall-AX          -fixture practice-many -route wall -textSize AX5
# A round against a team of three: read, count; read, count, next throw; read, count, what can it throw, call, call again.
# `on` is a right answer and the next question.
team="-fixture empty -route quiz:team -seed 12"
both team-read        $team
shot team-read-right  $team -play right
shot team-read-missed $team -play wrong
shot team-read-AX     $team -textSize AX5
both team-count       $team -play on
both team-count-right $team -play on,right
shot team-count-few   $team -play on,few
shot team-count-many  $team -play on,many
shot team-count-shown $team -play on,show
shot team-count-AX    $team -play on -textSize AX5
shot team-count-missed-AX $team -play on,few -textSize AX5
shot team-count-met   -fixture practice-many -route quiz:team -seed 12 -play on
shot team-can-met     -fixture practice-many -route quiz:team -seed 12 -team mimikyu,cramorant,melmetal -play on*7
both team-again       $team -play on,few,next,on*8
shot team-again-AX    $team -play on,few,next,on*8 -textSize AX5
both team-next        $team -play on*4
both team-next-right  $team -play on*4,right
shot team-next-missed $team -play on*4,wrong
shot team-next-AX     $team -play on*4 -textSize AX5
shot team-next-missed-AX $team -play on*4,wrong -textSize AX5
both team-can         $team -play on*7
both team-can-right   $team -play on*7,right
shot team-can-missed  $team -play on*7,wrong
shot team-can-shown   $team -play on*7,show
shot team-can-AX      $team -play on*7 -textSize AX5
shot team-can-missed-AX $team -play on*7,wrong -textSize AX5
both team-call        $team -play on*8 -laneTurn 5
both team-call-lead   $team -play on*8 -laneTurn -2
# The color after a right call, held on its way out and back, for two types.
flood2="-fixture empty -route quiz:team -seed 3 -team mimikyu,cramorant,azumarill"
for at in 0.25 0.55 1; do
    shot "team-flood-$at"   $team -play on*8,right -floodAt $at
    shot "team-flood2-$at"  $flood2 -play on*8,right -floodAt $at
done
shot team-flood-drain $team -play on*8,right -drainAt 0.5
shot team-call-lit    $flood2 -play on*8 -laneTurn 3.2
shot team-ripple      $team -play on -rippleAt 0.35
shot team-call-right  $team -play on*8,right
both team-call-early  $team -play on*8,early
both team-call-late   $team -play on*8,late
shot team-call-again  $team -play on*9 -laneTurn 3
shot team-call-again-missed $team -play on*8,early,next -laneTurn 1
shot team-call-returned $team -play on*9,early,next -laneTurn 1
shot team-call-still  $team -play on*8,move,move,move -stillCalls
shot team-call-AX     $team -play on*8,move,move -textSize AX5
shot team-call-missed-AX $team -play on*8,early -textSize AX5
shot team-notice      $team -play on -share box
shot team-count-XXXL  $team -play on,few -textSize XXXL
shot team-can-XXXL    $team -play on*7,wrong -textSize XXXL
shot team-read-XXXL   $team -play wrong -textSize XXXL
both team-end         $team -play on,wrong,next,on*6,early,next,on*2,wrong,next
both team-end-perfect $team -play on*10
shot team-end-finish  $team -play on*10 -finishAt 0.5
shot team-end-low     $team -play on,show$(printf ",next,show%.0s" {1..17}),next
shot team-end-many    -fixture practice-many -route quiz:team -seed 12 -play on*10
shot team-end-notice  $team -play on*2,wrong,end -share box
shot team-end-early   $team -play on*2,wrong,end
shot team-end-early-right $team -play on*3,end
shot team-end-AX      $team -play on,wrong,next,on*6,early,next,on*2,wrong,next -textSize AX5
# A stage in the colors of each type that has its own. Flying and Steel are in the team above.
# Some of them come second, because the third question needs energy left over.
for one in dark:umbreon:3 normal:lopunny:1 electric:electrode_hisuian:1 rock:cradily:3 ground:marowak:3; do
    IFS=: read -r type id steps <<< "$one"
    shot "stage-$type" -fixture empty -route quiz:team -seed 12 -team "$id,cramorant,melmetal" -play "on*$steps"
done
shot stage-ice         -fixture empty -route quiz:team -league ultra -seed 12 -team walrein_shadow,cramorant,melmetal -play on*3
# The drills.
both drill-counts     -fixture practice-many -route quiz:counts -seed 5
shot drill-counts-missed -fixture practice-many -route quiz:counts -seed 5 -play on,few
shot drill-counts-end -fixture practice-many -route quiz:counts -seed 5 -play on*10
shot drill-counts-end-missed -fixture practice-many -route quiz:counts -league master -seed 3 -play on*9,wrong,next,wrong,next
shot drill-types      -fixture practice-many -route quiz:types -seed 5 -play on
shot drill-types-end  -fixture practice-many -route quiz:types -seed 5 -play on*9,wrong,next,on
both drill-timing     -fixture empty -route quiz:timing -seed 5
both drill-timing-right -fixture empty -route quiz:timing -seed 5 -play right
shot drill-timing-missed -fixture empty -route quiz:timing -seed 5 -play wrong
shot drill-timing-2   -fixture empty -route quiz:timing -seed 5 -play on,right
shot drill-timing-3   -fixture empty -route quiz:timing -seed 5 -play on*2,wrong
shot drill-timing-AX  -fixture empty -route quiz:timing -seed 5 -textSize AX5
shot drill-timing-missed-AX -fixture empty -route quiz:timing -seed 5 -play wrong -textSize AX5
shot drill-timing-XXXL -fixture empty -route quiz:timing -seed 5 -play wrong -textSize XXXL
shot drill-timing-end -fixture empty -route quiz:timing -seed 5 -play on*2,wrong,next,on*8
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
shot pokemon-newdata  -fixture box -route pokemon:medicham -network newer -scroll 2350
shot target-newdata   -fixture box -route 'target:great/medicham/Gen attack 114.28' -network newer
shot target-nocp      -fixture builds -route 'target:great/jellicent/Gen bulk 127.57'
shot pokemon-off      -fixture legacy -route pokemon:medicham -scroll 2350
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
shot help-wall        -fixture box -route settings:help.wall
shot help-counts      -fixture box -route settings:help.counts
shot help-types       -fixture box -route settings:help.types
shot help-timing      -fixture box -route settings:help.timing
shot help-wall-old    -fixture practice-old -route settings:help.wall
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
