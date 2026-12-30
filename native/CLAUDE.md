# GoBattleKit, native

The SwiftUI rewrite of the app. iOS 27, iPhone only. The Python app in `../src` is still the one on the App Store.

## Layout

- `Packages/BattleCore/Sources/BattleCore`: all logic, Foundation only. `../../gopvpsim` is the authority on modelling; golden files (outputs recorded from the Python code) check it.
- `Packages/BattleCore/Sources/BattleUI`: colors, type, spacing, marks and the stat ruler.
- `App`: `Model` (the state), `Navigation` (routes and tabs), `Screens`, `Harness` (debug launch arguments and fixtures, which are made-up data), `Resources` (the PvPoke snapshot).
- `App/Resources/Dives`: the simulated matchups (.pgdx files) of every Great League dive, written by `tools/bundle_dives.py`. They must be from the same simulations as the bundled builds; the script and a test refuse others.
- `AppUITests`: a few walks through the app.
- `GoBattleKit.xcodeproj` is generated from `project.yml` by XcodeGen. Do not edit or commit it.

## Commands

Run as `make -C native <target>`.

- `test`: the package's tests. No simulator.
- `build`, `uitest`: the app, and its UI tests.
- `shot ROUTE=pokemon:medicham FIXTURE=box DARK=1 AX=1 OUT=build/shot.png EXTRA='-league ultra'`: one picture.
- `shots`: the standard set, into `build/shots/`. Look at the pictures after any UI change. A new state gets a line in `tools/shots.sh`.
- `goldens`, `goldens-gopvpsim`: rewrite the golden files. A diff that you did not expect means the Python changed.

`swift`, `xcodebuild` and `simctl` fail inside Claude's Bash sandbox.

## Rules

- Lock: every `xcodebuild` and `simctl` call goes through `/Users/mglerner/coding/cocktail/tools/xc-lock.sh`, at that path. It is one lock for the whole machine and picks the simulator (`$SIM`). Never copy it, never name a simulator or say `booted`, never erase one: slot 1 holds a real library of the cocktail app.
- Bundle id (the name iOS knows an app by): `com.mglerner.gobattlekit.dev`. Never `com.mglerner.gobattlekit`: that is the live app, and a build with its id would replace it and touch its data.
- `VerdictEngine` is the only place that decides whether a copy meets a target and what the gap is. Screens show its values and compute none.
- Builds (`BuildWords`, `BuildPlacement`) and strict stat floors (`VerdictEngine`) are two facts. Never blend them, and never say "meets" of a build. Sentences about them are templates in BattleCore, with tests.
- Level cap: 50 in Great and Ultra, 51 in Master. 51 in the others is the "Best buddy levels" setting.
- Color marks a difference you can act on. `gain` is a filled shape, `loss` a hollow one, and the tint is the text color. No gradients, emoji, sprites or haptics.
- No fake data outside `Harness`. What is not built says so.

## Launch arguments (debug builds)

- `-fixture`: `empty`, `box` (63 Pokemon and one user target), `big` (3000 Pokemon), `builds` (one species for each state of the Pokemon page).
- `-route`: `box`, `targets`, `practice`, `search`, `settings`, `pokemon:ID` with a PvPoke species id, `compare:ID:7/15/13,9/15/10` with the IVs of one to six copies.
- Pokemon page: `-preset flat|even|one_one`, `-play pvpoke|pogodives`, `-dive downloading|arriving|offline|notPublished|notOnPhone|unreadable`, `-gameDataChanged`, `-timings` (writes tmp/timings.txt).
- `-league great|ultra|master`, `-appearance light|dark`, `-textSize` (`AX5` is the largest accessibility size), `-scroll POINTS` (Pokemon page) or `-scroll end` (settings), `-noAnimations`, `-ready FILE` (written when the screen is done).

An unknown fixture or route is an error on screen and in the shot command.

## Accessibility identifiers

`<screen>.<element>[.<id>]`, such as `box.row.medicham`, `pokemon.copy.7/15/13` or `root.league`. A screen itself is just `<screen>`. UI tests find elements by these and check the words on screen through labels.
