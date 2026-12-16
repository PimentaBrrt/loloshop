#!/usr/bin/env bash
# Fail when a tree made by build-tree.sh checks PhotoCraft's releases outside what the layer
# stubs. Loloshop updates through install/atualizar.ps1: such a check would offer to replace
# Loloshop with PhotoCraft.
#
#   layer/update-guard.sh <dir>
#
# Looks for the calls that start a check (craft-update's check_at_start, check_now and
# check_for_update) in the app's code; tests are left out (test modules, tests.rs files, tests/
# folders and #[cfg(test)] items), as their updaters never reach the network. A call that can't
# start a check goes in ALLOWED, with the reason.
set -euo pipefail
cd "$1"

# file:code pairs (the code trimmed).
ALLOWED=(
  # Help › Check for Updates, the check at start and the result dialog's Check Again: all on
  # app.updates_rt.updater, which the layer leaves None (checked below), so none can run.
  "crates/ui-egui/src/updates_ui.rs:updater.check_now();"
  "crates/ui-egui/src/updates_ui.rs:updater.check_at_start();"
  "crates/ui-egui/src/updates_ui.rs:CheckChoice::CheckNow | CheckChoice::CheckAgain => updater.check_now(),"
)

# Those calls are harmless only while no updater exists: the layer's Runtime::default has none,
# and nothing else in the app's code builds one.
if ! grep -qE '^ *updater: None,$' crates/ui-egui/src/updates_ui.rs; then
  echo "::error::updates_ui.rs no longer leaves the updater out (updater: None in Runtime::default)"
  exit 1
fi
# preview_release (updates_ui.rs) builds one with its checks off for the snapshot example
# (crates/ui-egui/examples), which isn't part of the app.
built=$(for f in $(grep -rlE 'Updater::new\(' apps crates --include='*.rs' | grep -vE '(^|/)tests(/|\.rs$)|_tests\.rs$'); do
  awk -v file="$f" '
    /^(pub(\([a-z]+\))? )?mod tests/ { exit }
    /^pub fn preview_release\(/ { skip = 1 }
    skip && /^}/ { skip = 0; next }
    /Updater::new\(/ && !skip { print file ":" FNR ": " $0 }' "$f"
done)
if [ -n "$built" ]; then
  echo "$built"
  echo "::error::PhotoCraft builds an updater outside its tests; see above"
  exit 1
fi

found=$(grep -rlE '\.check_at_start\(|\.check_now\(|check_for_update\(' apps crates --include='*.rs' \
  | grep -vE '(^|/)tests(/|\.rs$)|_tests\.rs$' || true)
calls=$(for f in $found; do
  awk -v file="$f" '
    /^(pub(\([a-z]+\))? )?mod tests/ { exit }
    /#\[cfg\((all\()?test/ { attr = FNR }
    /\.check_at_start\(|\.check_now\(|check_for_update\(/ && !(attr && FNR - attr <= 3) {
      code = $0; sub(/^[ \t]+/, "", code); print file ":" code
    }' "$f"
done)

bad=0
while IFS= read -r call; do
  [ -n "$call" ] || continue
  ok=0
  for a in "${ALLOWED[@]}"; do [ "$call" = "$a" ] && ok=1; done
  if [ "$ok" = 0 ]; then echo "$call"; bad=1; fi
done <<< "$calls"
if [ "$bad" = 1 ]; then
  echo "::error::PhotoCraft checks for updates outside the layer's stub; see the calls above"
  exit 1
fi
echo "No update check outside the layer's stub."
