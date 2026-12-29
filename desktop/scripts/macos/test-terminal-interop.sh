#!/usr/bin/env bash
set -euo pipefail
PROJECT_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
: "${DAISY_SOURCE:?Set DAISY_SOURCE to the matching upstream checkout}"
: "${DAISY_TEST_PYTHON:?Set DAISY_TEST_PYTHON to a Python with daisy test dependencies}"
TEST_BUILD_DIR="$(mktemp -d /tmp/nb-tui-build.XXXXXX)"
trap 'rm -f "$TEST_BUILD_DIR/terminal-host"; rmdir "$TEST_BUILD_DIR"' EXIT
SOURCES=(AppPaths AtomicFile Models AppLog ConfigManager
         ProcessRunner RuntimeEnvironment FileLock TerminalAccess TerminalTUIConnection)
INPUTS=()
for source in "${SOURCES[@]}"; do INPUTS+=("$PROJECT_ROOT/macos/$source.swift"); done
swiftc -parse-as-library "${INPUTS[@]}" "$PROJECT_ROOT/tests/DaisyTerminalInterop/main.swift" -o "$TEST_BUILD_DIR/terminal-host"
"$DAISY_TEST_PYTHON" "$PROJECT_ROOT/tests/DaisyTerminalInterop/interop.py" "$DAISY_SOURCE" "$TEST_BUILD_DIR/terminal-host"
