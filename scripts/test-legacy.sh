#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ "${1:-}" == "--all" ]]; then
  "$0"
  exec "$0" --performance
fi
# This separate host is for comparing the original DOM fixtures only.
./scripts/build.sh --legacy-tests
app="$PWD/build/Legacy.app/Contents/MacOS/SimaQ"
testdir="$(mktemp -d "${TMPDIR:-/tmp}/simaq-acceptance.XXXXXX")"
export SIMAQ_TEST_HOME="$testdir/state"
export SIMAQ_SEARCH_INDEX_DIR="$testdir/index"
if [[ "${1:-}" == "--performance" ]]; then
    export SIMAQ_TEST_ROOT="$testdir/corpus"
    python3 benchmarks/generate_corpus.py "$SIMAQ_TEST_ROOT"
    phases=(app-search-timing)
else
    export SIMAQ_TEST_ROOT="$testdir/fixture"
    cp -R Samples "$SIMAQ_TEST_ROOT"
    # Preferences repurposes the graph fixture folder as a journal. Check navigation first.
    phases=(app-integration app-restore app-graph app-preferences app-editing app-list-outdent app-caret app-wechat app-math app-file-previews app-inline-images app-image-drop app-image-end app-scroll-settings app-writing)
    if [[ "${1:-}" == "--writing" ]]; then phases=(app-writing); fi
    if [[ "${1:-}" == "--graph" ]]; then phases=(app-integration app-graph); fi
    if [[ "${1:-}" == "--image-drop" ]]; then phases=(app-image-drop app-inline-images); fi
    if [[ "${1:-}" == "--caret" ]]; then phases=(app-caret); fi
    if [[ "${1:-}" == "--list-outdent" ]]; then phases=(app-list-outdent); fi
fi
failed=()
for phase in "${phases[@]}"; do
  export SIMAQ_TEST_OUTPUT="$testdir/$phase.json"
  export SIMAQ_TEST_SCRIPT="$PWD/tests/$phase.js"
  if ! "$app"; then
    failed+=("$phase")
    cat "$SIMAQ_TEST_OUTPUT" 2>/dev/null || true
    continue
  fi
  cat "$SIMAQ_TEST_OUTPUT"
  echo
done
echo "Test results: $testdir"
if (( ${#failed[@]} )); then
  echo "Failed phases: ${failed[*]}" >&2
  exit 1
fi
