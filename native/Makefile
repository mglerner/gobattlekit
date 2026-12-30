# Native app build commands. Run from native/, or with: make -C native <target>
PACKAGE := Packages/BattleCore

DD := build/DD
APP := $(DD)/Build/Products/Debug-iphonesimulator/GoBattleKit.app
# Every xcodebuild and simctl call goes through this lock, which belongs to the cocktail repo and covers the whole
# machine. Always this path, never a copy. It sets SIM, the simulator to use, so SIM is expanded by the shell
# inside the lock and not by make.
LOCK := /Users/mglerner/coding/cocktail/tools/xc-lock.sh
XCODEBUILD := $(LOCK) --build sh -c 'xcodegen generate --quiet && exec xcodebuild -project GoBattleKit.xcodeproj \
	-scheme GoBattleKit -destination "platform=iOS Simulator,id=$$SIM" -derivedDataPath $(DD) "$$@"' xcodebuild
SIMULATOR := env APP='$(APP)' tools/simulator.sh

# For `make shot`.
FIXTURE ?= box
ROUTE ?= box
OUT ?= build/shot.png
SHOT_ARGS = -fixture $(FIXTURE) -route '$(ROUTE)' $(if $(DARK),-appearance dark) $(if $(AX),-textSize AX5) \
	-noAnimations $(EXTRA)

SOURCES := $(shell find App Config $(PACKAGE)/Sources $(PACKAGE)/Package.swift project.yml -type f -not -name .DS_Store)
BUILT := build/.built

.PHONY: test test-release goldens goldens-gopvpsim build build-release device run shot shots uitest

test:
	swift test --package-path $(PACKAGE)

# The same tests with the optimizer on, to show it changes no floating-point result.
test-release:
	swift test --package-path $(PACKAGE) -c release

# Rewrite the bundled targets and the golden files whose oracle is the Python app. An unexpected git diff means the Python changed.
goldens:
	../.venv/bin/python ../tools/golden/generate_goldens.py
	../.venv/bin/python ../tools/golden/toml_to_targets_json.py
	../.venv/bin/python ../tools/golden/generate_target_goldens.py
	../.venv/bin/python ../tools/golden/generate_quiz_goldens.py
	../.venv/bin/python ../tools/golden/generate_migration_fixtures.py
	../.venv/bin/python ../tools/golden/generate_legacy_fixture.py

# Rewrite the gopvpsim golden files from ../gopvpsim, which is only read. The gamemaster stays frozen
# unless the script is run with --refresh-snapshot.
goldens-gopvpsim:
	../../gopvpsim/.venv/bin/python ../tools/golden/generate_gopvpsim_goldens.py
	../../gopvpsim/.venv/bin/python ../tools/golden/generate_dive_goldens.py

build:
	@mkdir -p build
	$(LOCK) $(XCODEBUILD) -quiet build
	@touch $(BUILT)

# As it would ship, without the harness, but for the simulator and with the development id. It is not installed.
build-release:
	@mkdir -p build
	$(LOCK) $(XCODEBUILD) -quiet -configuration Release build

# The app as it would ship, signed for development and put on a phone:
#     make device DEVICE=<UDID from `xcrun devicectl list devices`>
# With the development id it sits beside the App Store app. LIVE=1 gives it the live id and name: it then
# REPLACES the App Store app on that phone and takes over its data, and the old version cannot be put back
# without deleting the app. Only when the owner asks for exactly that.
TEAM ?= MF55GHNQC2
DEVICE_ID := $(if $(LIVE),com.mglerner.gobattlekit,com.mglerner.gobattlekit.dev)
DEVICE_NAME := $(if $(LIVE),GoBattleKit,GoBattleKit Dev)
DEVICE_APP := $(DD)/Build/Products/Release-iphoneos/GoBattleKit.app
device:
	@test -n "$(DEVICE)" || { echo "make device DEVICE=<UDID>"; exit 64; }
	@mkdir -p build
	$(LOCK) --build sh -c 'xcodegen generate --quiet && exec xcodebuild -project GoBattleKit.xcodeproj \
		-scheme GoBattleKit -configuration Release -destination "generic/platform=iOS" -derivedDataPath $(DD) \
		-allowProvisioningUpdates DEVELOPMENT_TEAM=$(TEAM) CODE_SIGN_STYLE=Automatic \
		APP_ID=$(DEVICE_ID) APP_DISPLAY_NAME="$(DEVICE_NAME)" -quiet build'
	@id=$$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' $(DEVICE_APP)/Info.plist); \
		[ "$$id" = "$(DEVICE_ID)" ] || { echo "built $$id, wanted $(DEVICE_ID): not installed"; exit 1; }
	xcrun devicectl device install app --device $(DEVICE) $(DEVICE_APP)

# Builds only when a source file is newer than the last good build.
$(BUILT): $(SOURCES)
	@$(MAKE) build

# The app's own (development) data on the simulator, not a fixture.
run: $(BUILT)
	XC_SLOTS=1 $(LOCK) sh -c "$(SIMULATOR) prepare && $(SIMULATOR) shot build/shot.png $(ARGS)"

shot: $(BUILT)
	$(LOCK) sh -c "$(SIMULATOR) prepare && $(SIMULATOR) shot '$(OUT)' $(SHOT_ARGS)"

# The standard set, into build/shots/.
shots: $(BUILT)
	APP='$(APP)' tools/shots.sh build/shots

# TESTS=AppUITests/SmokeTests makes only some of it.
uitest:
	@mkdir -p build && rm -rf build/uitest.xcresult
	$(LOCK) $(XCODEBUILD) -resultBundlePath build/uitest.xcresult $(addprefix -only-testing:,$(TESTS)) test > build/uitest.log 2>&1; \
		status=$$?; grep -E "error:|Test Case.*(passed|failed)|TEST" build/uitest.log; exit $$status
