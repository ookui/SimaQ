#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
out="$(mktemp -d "${TMPDIR:-/tmp}/simaq-navigation.XXXXXX")"
trap 'rm -rf "$out"' EXIT
flags=(-swift-version 5 -target arm64-apple-macos13.0 -module-cache-path "${TMPDIR:-/tmp}/simaq-nav-swift-cache")
swiftc "${flags[@]}" -I Native/CSQLite -lsqlite3 Native/Navigation/*.swift Native/Settings/NativeTheme.swift \
  Native/{Assets,Workspace,NoteMetadata,Search,MarkdownLinks}.swift tests/Navigation/NavigationTests.swift -o "$out/navigation"
"$out/navigation"
swiftc "${flags[@]}" -O Native/Navigation/NativeGraph*.swift tests/Navigation/NativeGraphTests.swift -o "$out/graph"
"$out/graph" --draw
