#!/bin/zsh
# Prints the iCloud record types Zigzag/Sync names, one per line, sorted: at a git ref when given, else on disk.
# Usage: scripts/record-types.sh [ref]
set -euo pipefail
cd "$(dirname "$0")/.."
# Record types are declared as `fooType = "Foo"` or `static let type = "Foo"` (SyncRecords.swift, SyncOpenTabs.swift).
pattern='[A-Za-z]*[tT]ype = "[A-Z][A-Za-z]*"'
if [[ -n "${1:-}" ]]; then
  git grep -hoE "$pattern" "$1" -- Zigzag/Sync
else
  grep -rhoE "$pattern" Zigzag/Sync
fi | sed -E 's/.*"(.*)"/\1/' | sort -u
