#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
./scripts/build.sh --acceptance
folder="$(mktemp -d "${TMPDIR:-/tmp}/simaq-native-test.XXXXXX")"
trap 'rm -rf "$folder"' EXIT
export SIMAQ_TEST_HOME="$folder/settings" SIMAQ_SEARCH_INDEX_DIR="$folder/index" SIMAQ_TEST_ROOT="$folder/fixture"
mkdir -p "$SIMAQ_TEST_ROOT" "$SIMAQ_TEST_HOME"
touch "$SIMAQ_TEST_ROOT/.isolated-test"
export SIMAQ_LAYOUT_OUTPUT="${SIMAQ_LAYOUT_OUTPUT:-$PWD/build/preview}"
mkdir -p "$SIMAQ_LAYOUT_OUTPUT"
if [[ "${1:-}" == --article || "${1:-}" == --all ]]; then export SIMAQ_TEST_ARTICLE=1; fi
if [[ "${1:-}" == --all ]]; then
  ./tests/Editor/run.sh
  ./tests/Navigation/run.sh
  ./tests/Settings/run.sh
fi
build/Acceptance.app/Contents/MacOS/SimaQ
