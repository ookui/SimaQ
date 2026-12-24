#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
work="$(mktemp -d "${TMPDIR:-/tmp}/simaq-prefs.XXXXXX")"
trap 'rm -rf "$work"' EXIT
core="${NOTECORE_DIR:-$(dirname "$PWD")/NoteCore}"
./scripts/rust-core.sh --output "$work"
flags=(-D SIMAQ_HOST -I "$core/include" -target arm64-apple-macos13.0 -swift-version 5 -module-cache-path "${TMPDIR:-/tmp}/simaq-swift-cache" -whole-module-optimization)
swiftc "${flags[@]}" Native/Settings/*.swift Native/Application/WritingPanel.swift "$core/Editor/WritingMaterial.swift" Native/{LocalData,MarkdownLinks,NoteMetadata,Workspace,WritingAssistant,WeChatDraftWindow,ShellMenu,Assets}.swift tests/Settings/NativeSettingsTests.swift -o "$work/settings"
"$work/settings" --layout
swiftc "${flags[@]}" -I Native/CSQLite -lsqlite3 Native/{LocalData,MarkdownLinks,Search}.swift Native/Settings/{NativeCommands,NativeTheme}.swift Native/Editor/*.swift "$core"/Editor/*.swift "$work/libnotecore.a" Native/Application/SlashPicker.swift tests/Settings/SlashPickerTests.swift -o "$work/slash"
"$work/slash" --layout
swiftc "${flags[@]}" -D SIMAQ_EDITOR_TESTS -I Native/CSQLite -lsqlite3 Native/{MarkdownLinks,Search}.swift Native/Settings/NativeTheme.swift Native/Editor/*.swift "$core"/Editor/*.swift "$work/libnotecore.a" tests/Settings/NativeThemeTests.swift -o "$work/themes"
"$work/themes"
