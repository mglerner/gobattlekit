# Native app build commands. Run from native/, or with: make -C native <target>
PACKAGE := Packages/BattleCore

.PHONY: test test-release goldens goldens-gopvpsim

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

# Rewrite the gopvpsim golden files from ../gopvpsim, which is only read. The gamemaster stays frozen
# unless the script is run with --refresh-snapshot.
goldens-gopvpsim:
	../../gopvpsim/.venv/bin/python ../tools/golden/generate_gopvpsim_goldens.py
	../../gopvpsim/.venv/bin/python ../tools/golden/generate_dive_goldens.py
