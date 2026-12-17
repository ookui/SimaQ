#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
TMPDIR=${TMPDIR:-/tmp}
dir="$(mktemp -d "$TMPDIR/simaq-writing-tests.XXXXXX")"
trap 'rm -rf "$dir"' EXIT
swiftc -swift-version 5 -module-cache-path "$TMPDIR/simaq-swift-cache" Native/WritingAssistant.swift tests/WritingAssistantTests.swift -o "$dir/writing-tests"
"$dir/writing-tests"
