#!/bin/zsh
set -eu
cd "$(dirname "$0")/.."

# XcodeGen groups the CLI and web app by destination in a Swift dictionary. Keep the two
# embed phases in the same order across runs with the same toolchain.
SWIFT_DETERMINISTIC_HASHING=1 exec xcodegen generate "$@"
