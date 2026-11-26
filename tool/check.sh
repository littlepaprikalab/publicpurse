#!/bin/bash
# Runs every check quietly: prints failures and one summary line per step.
# Usage: tool/check.sh [analyze|test|py|all]   (default: all)
set -uo pipefail
cd "$(dirname "$0")/.."
export PATH="/opt/flutter-sdk/flutter/bin:$PATH"
what="${1:-all}"
status=0

run() {  # run <name> <command...>: show output only when the step fails
  local name="$1"; shift
  local out
  if out="$("$@" 2>&1)"; then
    echo "ok    $name"
  else
    echo "FAIL  $name"
    # Drop blank lines and Flutter's running-as-root banner; keep the last 60 lines.
    echo "$out" | grep -vE '^\s*$|Woah! You appear|superuser privileges|^\s*/\s*$|📎' | tail -60
    status=1
  fi
}

if [[ "$what" == all || "$what" == analyze ]]; then
  run "flutter analyze" bash -c 'cd app && flutter analyze --no-pub --no-fatal-infos'
fi
if [[ "$what" == all || "$what" == test ]]; then
  run "flutter test" bash -c 'cd app && flutter test --no-pub -r failures-only'
fi
if [[ "$what" == all || "$what" == py ]]; then
  run "pytest" bash -c 'cd backend && python -m pytest -q -p no:cacheprovider --no-header -rN --tb=short'
fi
exit $status
