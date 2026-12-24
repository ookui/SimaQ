#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
core="${NOTECORE_DIR:-$(dirname "$PWD")/NoteCore}"
if [[ ! -x "$core/build.sh" || ! -f "$core/Editor/NativeReaderView.swift" ]]; then
    echo "Missing NoteCore at $core. Check out NoteCore beside SimaQ or set NOTECORE_DIR." >&2
    exit 1
fi
if [[ -z "${RUSTC:-}" ]] && ! command -v rustc >/dev/null && [[ -x "$PWD/build/toolchain/local/bin/rustc" ]]; then
    export RUSTC="$PWD/build/toolchain/local/bin/rustc"
fi
exec "$core/build.sh" --abi 1 --output "$PWD/build" "$@"
