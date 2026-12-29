#!/bin/sh
# Builds once, then runs the independent test suites side by side.
set -eu
cd "$(dirname "$0")/.."
swift build --build-tests
swift test --skip-build --filter HushCoreTests & core=$!
swift test --skip-build --filter HushSystemTests & system=$!
swift test --skip-build --filter HushTests & app=$!
status=0
wait "$core" || status=1
wait "$system" || status=1
wait "$app" || status=1
exit "$status"
