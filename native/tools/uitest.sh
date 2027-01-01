#!/bin/bash
# Runs the app's tests in parts, because the simulator lock stops whatever holds it for 40 minutes. Each part takes the lock for
# itself. Called by `make uitest`, with the command that holds the lock and runs xcodebuild:
#
#     TESTS='AppUITests/SmokeTests' tools/uitest.sh COMMAND [ARGUMENT ...]     only these, in one part
#
# Each part leaves build/uitest-NAME.log and build/uitest-NAME.xcresult. All parts run, also after one that failed.
set -u
[ $# -gt 0 ] || { echo "usage: tools/uitest.sh COMMAND [ARGUMENT ...]" >&2; exit 64; }
mkdir -p build
rm -rf build/uitest*.xcresult build/uitest*.log
command=("$@")
parts=0 failed= total=0 began=$SECONDS

# Arguments: the part's name, then which tests.
part() {
    local name=$1 log=build/uitest-$1.log start=$SECONDS status count
    shift
    "${command[@]}" -resultBundlePath "build/uitest-$name.xcresult" "$@" test > "$log" 2>&1
    status=$?
    grep -E "error:|Test Case.*(passed|failed)|Test run with|TEST|xc-lock: stopping" "$log"
    # The UI tests, and those of AppTests, which are counted in one line.
    count=$(($(grep -cE "Test Case .* passed" "$log") + $(sed -nE 's/.*Test run with ([0-9]+) tests? .* passed.*/\1/p' "$log" | awk '{ n += $1 } END { print n + 0 }')))
    # A name that is no test's runs nothing, and xcodebuild calls that a success.
    if [ "$status" = 0 ] && [ "$count" = 0 ]; then
        echo "no test ran"
        status=1
    fi
    parts=$((parts + 1)) total=$((total + count))
    [ "$status" = 0 ] || failed="$failed $name"
    echo "uitest part $name: $count passed, $([ "$status" = 0 ] && echo ok || echo "FAILED ($status)"), $((SECONDS - start)) s"
}

if [ -n "${TESTS:-}" ]; then
    only=()
    for test in $TESTS; do only+=("-only-testing:$test"); done
    part chosen "${only[@]}"
else
    # Two parts by name, and the last has all others, so that a new class is never left out.
    first=(AskTests BuildTests) second=(PracticeTests TargetsTests)
    part 1 "${first[@]/#/-only-testing:AppUITests/}"
    part 2 "${second[@]/#/-only-testing:AppUITests/}"
    part 3 "${first[@]/#/-skip-testing:AppUITests/}" "${second[@]/#/-skip-testing:AppUITests/}"
fi
echo "uitest: $total passed in $parts part(s), $((SECONDS - began)) s, $([ -z "$failed" ] && echo "all ok" || echo "FAILED:$failed")"
[ -z "$failed" ]
