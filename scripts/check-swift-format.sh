#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
# Expand this list as each target gets its formatting pass (#1053).
exec xcrun swift-format lint --configuration .swift-format --recursive --strict \
    ZigzagCLI ZigzagImageDecoder ZigzagPDFRenderer ZigzagWebApp scripts
