#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
core="${NOTECORE_DIR:-$(dirname "$PWD")/NoteCore}"
swiftc -D SIMAQ_HOST -swift-version 5 -target arm64-apple-macos13.0 -typecheck -whole-module-optimization -module-cache-path "${TMPDIR:-/tmp}/simaq-swift-cache" -I Native/CSQLite -I "$core/include" "$core"/Editor/*.swift Native/*.swift Native/{Application,Editor,Navigation,Settings}/*.swift
