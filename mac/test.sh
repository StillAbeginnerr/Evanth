#!/bin/zsh
# Runs the logic tests (no Xcode needed): compiles tests/ with the pure source files they cover.
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build
swiftc -target arm64-apple-macosx14.0 sources/backend/voice/Endpoint.swift sources/backend/agent/Models.swift sources/backend/common/Brand.swift sources/backend/learning/ClaudeLimit.swift tests/*.swift -o build/jarvis-tests
./build/jarvis-tests
