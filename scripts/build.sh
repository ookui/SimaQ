#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
core="${NOTECORE_DIR:-$(dirname "$PWD")/NoteCore}"
mkdir -p build
# Keep the linker input stable if a test or a second build runs concurrently.
work=$(mktemp -d "$PWD/build/compile.XXXXXX")
trap 'rm -rf "$work"' EXIT
target=build/SimaQ.app
flags=(-swift-version 5 -target arm64-apple-macos13.0 -module-cache-path "${TMPDIR:-/tmp}/simaq-swift-cache" -I Native/CSQLite -lsqlite3 -whole-module-optimization)
case "${1:-}" in
  --legacy-tests)
    target=build/Legacy.app
    sources=(Native/{Assets,Export,LocalData,MarkdownLinks,NoteMetadata,Reader,ScrollSpeed,Search,ShellMenu,WeChatDraftWindow,Workspace,WritingAssistant,main}.swift tests/NativeApp/Legacy*.swift)
    ;;
  ""|--acceptance|--debug)
    ./scripts/rust-core.sh --output "$work"
    flags+=(-D SIMAQ_HOST -I "$core/include" "$work/libnotecore.a" -Xlinker -dead_strip)
    sources=("$core"/Editor/*.swift Native/*.swift Native/{Application,Editor,Navigation,Settings}/*.swift)
    if [[ "${1:-}" == --acceptance ]]; then
      target=build/Acceptance.app
      sources+=(tests/NativeApp/Acceptance.swift)
      flags+=(-D NATIVE_ACCEPTANCE)
    elif [[ "${1:-}" == --debug ]]; then target=build/Debug.app
    else flags+=(-O -num-threads 6); fi
    ;;
  *) echo "Unknown build mode" >&2; exit 2 ;;
esac
app="$work/SimaQ.app"
resources="$app/Contents/Resources"
mkdir -p "$app/Contents/MacOS" "$resources/Web/editor"
swiftc "${flags[@]}" "${sources[@]}" -o "$app/Contents/MacOS/SimaQ"
cp Native/Info.plist "$app/Contents/Info.plist"
if [[ "${1:-}" == --legacy-tests ]]; then
  rsync -a --exclude 'node_modules' --exclude 'src' --exclude 'package*.json' --exclude '*.test.cjs' --exclude '*.mjs' --exclude '.DS_Store' Web/ "$resources/Web/"
else
  # Only the isolated HTML export, journal themes and WeChat integration.
  cp Web/{article.html,wechat-article.js,wechat-editor.js,settings.css} "$resources/Web/"
  cp Web/editor/{math-config.js,math-layout.js,render.js} "$resources/Web/editor/"
  rsync -a --exclude '.DS_Store' Web/editor/vendor/ "$resources/Web/editor/vendor/"
  rsync -a --exclude '.DS_Store' Web/themes/ "$resources/Web/themes/"
fi
rsync -a --exclude '.DS_Store' Templates/ "$resources/Templates/"
rsync -a --exclude '.DS_Store' Samples/ "$resources/Samples/"
cp docs/Guide.html "$resources/Guide.html"
cp Native/SimaQ.icns "$resources/SimaQ.icns"
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
if [[ -e "$target" ]]; then mv "$target" "$work/previous.app"; fi
if ! mv "$app" "$target"; then
  if [[ -e "$work/previous.app" ]]; then mv "$work/previous.app" "$target"; fi
  exit 1
fi
touch "$target"
echo "$PWD/$target"
