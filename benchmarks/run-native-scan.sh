#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
core="${NOTECORE_DIR:-$(dirname "$PWD")/NoteCore}"
work=$(mktemp -d "${TMPDIR:-/tmp}/simaq-bench.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
export MACOSX_DEPLOYMENT_TARGET=13.0
uname -m -r
swiftc --version
./scripts/rust-core.sh --output "$work"

# Compile the application's actual Swift bridge without the rest of the window host.
# Fail if the definition moves, instead of measuring a stale copy.
awk '/^enum TextScan \{/ { found=1 } found { print } /^extension SQSpan / && found { done=1; exit }
    END { if (!done) exit 1 }' Native/Application/Documents.swift > "$work/bridge.inc"
{ echo 'import Foundation'; echo 'import NoteCore'; cat "$work/bridge.inc"; } > "$work/TextScan.swift"
# Only the source parser and serializer are needed here, without filesystem or UI.
awk 'BEGIN { print "import Foundation" }
     /^struct NativeMediaSource \{/ { found=1 }
     /@MainActor func resolve\(/ && found { print "}"; done=1; exit }
     found { print }
     END { if (!done) exit 1 }' "$core"/Editor/NativeMedia.swift > "$work/NativeMediaSource.swift"
swiftc -O -whole-module-optimization -swift-version 5 -target arm64-apple-macos13.0 \
    -module-cache-path "${TMPDIR:-/tmp}/simaq-swift-cache" -I "$core/include" "$work/libnotecore.a" \
    "$core"/Editor/{ImageMetadata,ImageRowEdit,MarkdownSpacing}.swift "$work/NativeMediaSource.swift" \
    "$work/TextScan.swift" benchmarks/native_scan.swift -o "$work/native-scan"
"$work/native-scan"
