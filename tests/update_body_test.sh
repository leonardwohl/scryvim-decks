#!/usr/bin/env bash
# Tests for .github/scripts/update-body. Run: tests/update_body_test.sh
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
UPDATE="$ROOT/.github/scripts/update-body"
fails=0
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

S='<!-- buylist:start -->'
E='<!-- buylist:end -->'

check() {
  local name=$1 body=$2 section=$3 expected=$4 actual
  printf '%s' "$body" >"$tmp/body"
  printf '%s\n' "$section" >"$tmp/section"
  actual=$("$UPDATE" "$tmp/body" "$tmp/section" 2>&1) || true
  if [[ "$actual" == "$expected" ]]; then
    echo "ok   $name"
  else
    echo "FAIL $name"
    diff <(echo "$expected") <(echo "$actual") | sed 's/^/     /' || true
    fails=$((fails + 1))
  fi
}

check "empty description" "" "LIST" "$S
LIST
$E"

check "appends after the author's text" "My notes.
More notes." "LIST" "My notes.
More notes.

$S
LIST
$E"

check "replaces only the old section" "Top.

$S
OLD
OLD 2
$E

Bottom." "NEW" "Top.

$S
NEW
$E

Bottom."

check "windows line endings from the web editor" $'Top.\r\n\r\n'"$S"$'\r\nOLD\r\n'"$E"$'\r\n' "NEW" "Top.

$S
NEW
$E"

if ((fails)); then
  echo "$fails failed"
  exit 1
fi
echo "all passed"
