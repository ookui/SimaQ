#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
core="${NOTECORE_DIR:-$(dirname "$PWD")/NoteCore}"
work=$(mktemp -d "${TMPDIR:-/tmp}/simaq-history.XXXXXX")
trap 'rm -rf "$work"' EXIT
./scripts/rust-core.sh --output "$work"
sources=("$core"/Editor/*.swift)
for file in Native/*.swift Native/{Application,Editor,Navigation,Settings}/*.swift; do
  if [[ "$file" != "Native/main.swift" ]]; then sources+=("$file"); fi
done
swiftc -D SIMAQ_HOST -swift-version 5 -target arm64-apple-macos13.0 -whole-module-optimization \
  -module-cache-path "${TMPDIR:-/tmp}/simaq-swift-cache" -I Native/CSQLite -I "$core/include" \
  -lsqlite3 "$work/libnotecore.a" -Xlinker -dead_strip "${sources[@]}" tests/NativeApp/{HistoryTests,AppearanceTests}.swift -o "$work/history-tests"
"$work/history-tests"
