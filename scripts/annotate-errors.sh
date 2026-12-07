#!/usr/bin/env bash
# Runs a build command; if it fails, repeats its error lines as GitHub
# annotations, which show on the run's summary page (job logs need a
# signed-in viewer, annotations don't).
set -o pipefail
log="$(mktemp)"
"$@" 2>&1 | tee "$log"
status=$?
if [ "$status" -ne 0 ]; then
  grep -E 'error:|Error:|BUILD FAILED|TEST FAILED|Testing failed|failed \(|Could not' -A2 "$log" \
    | grep -v '^--$' | head -40 \
    | while IFS= read -r line; do
        line="${line//'%'/'%25'}"
        echo "::error::${line:0:900}"
      done
fi
exit "$status"
