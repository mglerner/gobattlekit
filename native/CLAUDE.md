# GoBattleKit, native

The SwiftUI rewrite of the app. iOS 27, iPhone only. The Python app in `../src` is still the one on the App Store.

## Layout

- `Packages/BattleCore/Sources/BattleCore`: all logic, Foundation only. `../../gopvpsim` is the authority on modelling; golden files (outputs recorded from the Python code) check it.
- `Packages/BattleCore/Sources/BattleUI`: the design system: colors, type, spacing, cards, buttons, marks, rings and the stat ruler. `App/Screens/Parts.swift` has what several screens build from it.
- `App/Assets.xcassets`: the icon, drawn by `tools/draw_icon.py`, and the accent color.
- `App`: `Model` (the state), `Navigation` (routes and tabs), `Screens`, `Harness` (debug launch arguments and fixtures, which are made-up data), `Resources` (the PvPoke snapshot).
- `App/Effects`: Metal shaders for the quizzes (flood, tap ripple, liquid, glow), each with a plain form for Reduce Motion, `-noAnimations` and where there is no Metal. A shader cannot draw a scroll view: at accessibility text sizes a round has none.
- `App/Model/Data`: everything that is downloaded, through one `Transport`. PvPoke's files and pogodives.com's dives; screens use `AppModel+Data.swift`.
- `AppTests`: tests of `Model/Data`, the Inbox, the texts for data that does not open, and the search index. They are compiled into the test bundle and start no app.
- `App/Resources/Dives`: the simulated matchups (.pgdx files) of every Great and Ultra League dive that has bundled builds, written by `tools/bundle_dives.py`. In each league they must be from the same simulations as the builds and go with them one to one; the script and a test refuse others. The same simulation means equal `stamps` (hashes of simulator and game data) and the same date: the stamps do not cover the rankings that the opponents come from. Master League has neither. The bundled simulated targets are for Great League only.
- `Targets/Resources/bundled_builds.json` in BattleCore: the builds, written by `../tools/golden/extract_builds.py`. Both scripts read only the live pogodives.com (`../tools/golden/pogodives.py`), whose contracts are `docs/which_build_export_format.md` and `docs/meta_export_format.md` in gopvpsim. Run the builds first, then the dives. The site's builds are for the league's level cap, so nothing here says anything of builds at level 51. A rule must select the spreads of its build, but for as many as its card says: a test checks each against the dive.
- `AppUITests`: a few walks through the app.
- `GoBattleKit.xcodeproj` is generated from `project.yml` by XcodeGen. Do not edit or commit it.

## Commands

Run as `make -C native <target>`.

- `test`: the package's tests. No simulator.
- `build`, `uitest`: the app, and `AppTests` with its UI tests. `TESTS=AppUITests/SmokeTests` makes only some of them.
- `build-release`: the app as it would ship, without the harness, for the simulator. It is not installed.
- `shot ROUTE=pokemon:medicham FIXTURE=box DARK=1 AX=1 OUT=build/shot.png EXTRA='-league ultra'`: one picture.
- `shots`: the standard set, into `build/shots/`. Look at the pictures after any UI change. `ONLY='target*'` makes some of it. A new state gets a line in `tools/shots.sh`.
- `goldens`, `goldens-gopvpsim`: rewrite the golden files. A diff that you did not expect means the Python changed.

`swift`, `xcodebuild` and `simctl` fail inside Claude's Bash sandbox.

## Rules

- Lock: every `xcodebuild` and `simctl` call goes through `/Users/mglerner/coding/cocktail/tools/xc-lock.sh`, at that path. It is one lock for the whole machine and picks the simulator (`$SIM`). Never copy it, never name a simulator or say `booted`, never erase one: slot 1 holds a real library of the cocktail app.
- Bundle id (the name iOS knows an app by): `com.mglerner.gobattlekit.dev`. Never `com.mglerner.gobattlekit`: that is the live app, and a build with its id would replace it and touch its data.
- `VerdictEngine` is the only place that decides whether a copy meets a target and what the gap is. Screens show its values and compute none.
- Builds (`BuildWords`, `BuildPlacement`) and targets (`VerdictEngine`) are two facts. "Strict:" is only said of a target whose tier is strict. The region that pogodives.com calls "Build 1 wide" is "Near Build 1" here and not a build, nor is a family ("Similar to 5/5/12"): their cards say "(not a build)" and no count includes them. Never blend them, and never say "meets" of a build. Sentences about them are templates in BattleCore, with tests.
- Words: "build" is a group of IVs, never a verb: "Power up X." only if powering up is the advice, "Use X." if it is at its level, else "First choice: X." Never "best", or that pogodives.com recommends a copy. Copies are "over 1500 CP", not "past the cap". A target is met or missed, by "Defense 136.99", not "Bulk". Wins are of "simulated battles". What newer game data hides is "not shown"; "off" is for the setting. The one-line glosses are in `Gloss`.
- A Mega or Primal form (`TemporaryForm`) is not an evolution: never say "evolves into" one. A copy of its base, or of what evolves into that, counts for it with the same IVs and level and the CP of the form, beside what it counts for anyway; a shadow never does. The base is in the id, not in the gamemaster's families. A CP on such a page says "as Sableye (Mega)", because the game shows another one. What the game does with a form over the limit is `FormOverLimit.rule`, the one place to change: it is judged at the highest level that fits, which is our assumption and said once on the page (`Gloss.form`). The app says nothing of which leagues allow them.
- Level cap: 50 in Great and Ultra, 51 in Master. 51 in the others is the "Best buddy levels" setting, and always for a copy that is above 50 already, whose verdict says so.
- Newer game data hides builds and wins of a species only if its own entry or that of an opponent changed in a way that a simulation reads (`SimulationChanges`, `SimulatedData`). What cannot be compared counts as changed. The game data is part of `Results`, so it changes in one step with the verdicts: read it from there or `AppModel.game`, never from `DataUpdates`.
- Look: slick, fun, modern. The palette (`Tokens.swift`) grew out of the Python app's `theme.py`. Color may carry identity (type and league colors, on hero cards and tiles), but nothing is told by color alone: `gain` is a filled shape, `loss` a hollow one. A mark beside a count is `VerdictMark.Kind(met:possible:of:)`, and beside the line of a species in the Box `Kind(SpeciesVerdict.reach)`: full only if nothing is missed (every copy meets every one of its targets), a slice for some, hollow with a small x for none, hatched if nothing was checked, such as copies over the CP limit. A count is out of what was checked, and says how many were not and why, each reason with its own number. Hero cards and backgrounds: the league's color on screens about the whole box or league (Box, Targets, import, Search), the Pokemon's types on screens about one Pokemon (its page, Check once one is chosen, Compare, a target, a move count question). The gallery tests check the contrast of every pair in light and dark; a new color goes in there. Reduce Motion turns every animation off. No emoji, no art, sprites or logos of the game, no haptics.
- One solid button per screen, for what most people came to do; the others are `.outlined` or `.inline`. A row that leads elsewhere ends in `chevron.right`, one that opens in place in `chevron.down`, a menu in `chevron.up.chevron.down`.
- The Box row, the Pokemon page and Check all answer from `BuildDesk`, with the preset in `BuildChoices.shared`. The Box groups its species by `BoxStandings`, builds first; targets are the second line. The Box never downloads for it.
- A running quiz (`model.isQuizActive`, the only flag for it) is never interrupted: check it before `router.go`. A shared file waits for it in `Intake`, and so does an alert.
- Practice: `BattleCore/Quiz/Drill` has the questions, `Round` (ten questions, one answer each: against a team of three, or a drill of one kind) and every word of them; the app's `RoundRun` adds the pace. A question that has no single true answer for a Pokemon is not asked of it (`Opponent.supports`). A missed question comes back only if it was one of the first five.
- A live question says nothing about when the move is ready: the pad is called "Call it" all the time, its pulse is the same for every fast move, the rail has no line, and nothing glows. After a right call the color covers the screen before the result takes the place of the question, and drains into the pad, which then says what was counted.
- The rail has one scale everywhere, 0 to 100 energy. The symbols of the types (`PokemonType.symbol`) mean only them: no streak, drill or button has one. Under a stage, `Palette.stage` and `Palette.flood` have the colors; a type whose own color turns gray or olive when it is dark has a ramp of its own there.
- What the user knows is `Mastery` (`UserData.mastery`): due days per count, timing pair and type matchup. Only a first answer to Read, Count or a timing question raises an item. "Known" is right on two different days and not missed since. A Pokemon is met once any question was about it (`UserData.metSpecies`), or about one of its counts with another. `RoundCover` saves a round at its end and in the background, each answer once (`UserData.record(_:from:)`). `PracticeHistory`, `PracticeItem` and `QuizKind` are what the first quizzes saved: they are only read, to make a `Mastery` of them (`takeOverHistory`), and must keep decoding.
- Alerts and notices go to what is in front (`Router.top`): set `model.problem` or `model.intake.notice`, and present nothing for them in a screen. A new sheet says in `Sheet.holdsInput` whether an arriving file may close it.
- Network: only `WebTransport` touches it, behind the "Offline only" gate, and never from tests, fixtures or a verdict or quiz path. It has size limits and follows no redirect to another server. What is fetched is written out in `DataPage`; keep the two the same.
- No fake data outside `Harness`. What is not built says so.

## Launch arguments (debug builds)

- `-fixture`: `empty`, `box` (63 Pokemon and one user target), `big` (3000 Pokemon), `practice` (a few rounds played), `practice-many` (four weeks of them), `practice-old` (a file of schema version 2 with results of the first quizzes), `targets` (`box` and six more user targets), `builds` (one species for each state of the Pokemon page). With files of the Python app: `legacy`, `legacy-damaged`, `legacy-changed`, `legacy-lost`, `legacy-targets` (no Pokemon). Data that cannot be read: `lost`, `previous` (the save before it can be), `newer-data` (from a later version).
- `-import box|damaged|empty`: a Poke Genie file arrives as if shared. `-share` takes the same names; the file arrives when the first screen is up. `-quizRunning`: starts in a quiz, before that file arrives.
- `-route`: `box`, `targets`, `practice`, `search`, `search:TEXT`, `settings`, `settings:PAGE` (`data`, `backup`, `help`, `help.start` and the other topics, `credits`, `legal`, `about`), `pokemon:ID` with a PvPoke species id, `compare:ID:7/15/13,9/15/10` with the IVs of one to six copies, `quiz:team`, `quiz:counts`, `quiz:timing`, `quiz:types`, `wall`, `effects[:NAME[.TYPE][:PROGRESS]]` (the gallery of `App/Effects`), `entries`, `check[:ID[,A/D/S[,CP]]]`, `ask:ID[:7/15/13,9/15/10]`, `import` (after an import), and with a `legacy` fixture `receipt`, `unreadable`, `oldapp`.
  - Targets: `targets:all|mine|simulated|handwritten`, `target:great/medicham/Gen bulk 140.33` or `target:mine/UID`, `target-new[:SPECIES NAME]`, `target-edit:UID`, `target-copy:` with what `target:` takes, `target-import[:TEXT]`.
- `-league great|ultra|master`, `-appearance light|dark`, `-textSize` (`AX5` is the largest accessibility size), `-scroll POINTS` (Pokemon page) or `-scroll end` (settings, the wall), `-noAnimations`, `-ready FILE` (written when the screen is done).
- `-seed NUMBER` (the same questions every time), `-play right,wrong,next,end` (steps to play in a round, any order). `on` is `right,next`, and `on*7` does it seven times.
- More steps: `show`, `few` and `many` (the first and last answer), for a live question `early`, `late`, and `move` and `ready` (the form without motion). Under `-play` nothing goes on by itself. `-laneTurn 5.5` holds a live question after so many turns, `-laneTurn -2` at the 2 of the 3, 2, 1 before it; `-stillCalls` uses the form without motion. `-team A,B,C` plays against these three. Shares from 0 to 1 hold what moves, with the shaders also under `-noAnimations`: `-floodAt` and `-drainAt` the color after a right call on its way out and back, `-rippleAt` the ring of a touch on the answers, `-finishAt` the colors of a flawless end. Under a fixture it is always 28 December 2026.
- `-network`: `ok` (what a fixture gets by itself), `offline`, `stale`, `notFound`, `newer` (a later gamemaster, with Medicham changed), `newerElsewhere` (one with a change that no bundled simulation has), `updating` (never answers), `returning` (no connection the first time).
- `-backupFile NAME`: export and import use this file in the app's tmp folder instead of the system's file screens.
- Questions about copies: `-askQuestion TEXT` (asks at once, `_` for a space), `-askModel good|contradicts|garbage|slow|unavailable|system`. Under a fixture there is no model unless one is named; `system` is the real one.
- Pokemon page: `-openCopy 7/15/13` (which row is open), `-preset flat|even|one_one`, `-matchupPlay pvpoke|pogodives`, `-dive downloading|arriving|offline|notPublished|notOnPhone|unreadable`, `-gameDataChanged`, `-timings` (writes tmp/timings.txt).

An unknown fixture or route is an error on screen and in the shot command.

## Accessibility identifiers

`<screen>.<element>[.<id>]`, such as `box.row.medicham`, `pokemon.copy.7/15/13` or `root.league`. A screen itself is just `<screen>`. UI tests find elements by these and check the words on screen through labels. An identifier on a container replaces those of a `safeAreaInset` added before it.
