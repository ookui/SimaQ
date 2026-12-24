#!/bin/bash
set -e
cd "$(dirname "$0")/../.."
work=$(mktemp -d "${TMPDIR:-/tmp}/simaq-editor.XXXXXX")
trap 'rm -rf "$work"' EXIT
core="${NOTECORE_DIR:-$(dirname "$PWD")/NoteCore}"
./scripts/rust-core.sh --output "$work"
flags=(-D SIMAQ_HOST -I "$core/include" -target arm64-apple-macos13.0 -swift-version 5 -module-cache-path "${TMPDIR:-/tmp}/simaq-swift-cache" -I Native/CSQLite)
swiftc "${flags[@]}" -D SIMAQ_EDITOR_TESTS -enable-testing -emit-library -emit-module \
    -module-name SimaQEditor -emit-module-path "$work/SimaQEditor.swiftmodule" \
    -whole-module-optimization Native/MarkdownLinks.swift Native/Search.swift Native/Settings/NativeTheme.swift Native/Editor/*.swift \
    "$core"/Editor/*.swift "$work/libnotecore.a" -lsqlite3 -o "$work/libSimaQEditor.dylib"
suites=("$@")
if [[ $# -eq 0 ]]; then suites=("$core"/Tests/*Tests.swift tests/Editor/*Tests.swift); fi
failed=()
for path in "${suites[@]}"; do
    suite=$(basename "$path" .swift)
    echo "== $suite =="
    source="tests/Editor/$suite.swift"
    if [[ -f "$core/Tests/$suite.swift" ]]; then source="$core/Tests/$suite.swift"; fi
    { echo '@testable import SimaQEditor'; cat tests/Editor/FixturePasteboard.swift "$source"; } >"$work/$suite.swift"
    args=()
    case "$suite" in
        NativeTableTests) args=(--controls);;
        NativeDiagramTests) args=(--draw);;
    esac
    if ! swiftc "${flags[@]}" -parse-as-library -I "$work" -L "$work" -lSimaQEditor "$work/$suite.swift" -o "$work/$suite" ||
       ! "$work/$suite" "${args[@]}"; then failed+=("$suite"); fi
done
if [[ ${#failed[@]} -gt 0 ]]; then echo "Failed ${failed[*]}" >&2; exit 1; fi
echo "Passed ${#suites[@]} native editor test suites."
