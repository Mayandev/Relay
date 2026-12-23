#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app="${1:-/Applications/Relay.app}"
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
export FOLLOWUP_TEST_HOME="$temp"
sed 's|^let home = FileManager.default.homeDirectoryForCurrentUser$|let home = URL(fileURLWithPath: ProcessInfo.processInfo.environment["FOLLOWUP_TEST_HOME"]!)|' Source/Reader.swift > "$temp/Reader.swift"
sources=(Source/{Accounts,Actions,Activity,Board,Events,Follow,Groups,Handoff,Platforms,Sessions,Gateway,Language,Luna,Model,Pin,Resolution,Setup,SummaryEngine,TaskLinks,Updates,Watcher,Welcome}.swift "$temp/Reader.swift")
cp -R Resources/*.lproj "$temp/"
swiftc "${sources[@]}" Tests/{Properties,Switch,Tracking,Upgrade}.swift -o "$temp/properties"
python3 Tests/mock.py "$temp/properties" "$app" "$temp"
core=(Source/{Accounts,Activity,Events,Follow,Groups,Handoff,Platforms,Language,Sessions,Luna,Resolution,SummaryEngine,TaskLinks,Watcher,Gateway}.swift "$temp/Reader.swift")
swiftc "${core[@]}" Tests/main.swift -o "$temp/events"
"$temp/events" "$app/Contents/Helpers/followup-stop"
swiftc -O "${core[@]}" Tests/Benchmark.swift -o "$temp/benchmark"
"$temp/benchmark"
python3 Tests/invariants.py
