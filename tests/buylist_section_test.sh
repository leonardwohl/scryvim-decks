#!/usr/bin/env bash
# Tests for .github/scripts/buylist-section. Run: tests/buylist_section_test.sh
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
SECTION="$ROOT/.github/scripts/buylist-section"
fails=0

repo=$(mktemp -d)
trap 'rm -rf "$repo"' EXIT
(
  cd "$repo"
  git init -q -b master
  git config user.email t@t
  git config user.name t
  printf '1 Opt\n1 Forest\n' >a.dec
  printf '1 Opt\n' >b.dec
  git add -A && git commit -q -m base
  printf '3 Forest\n1 Brainstorm\n' >a.dec
  printf '1 Opt\n1 Brainstorm\n' >b.dec
  git add -A && git commit -q -m pr
)

# Everything after the "Plain list" heading.
plain() { awk '/^#### Plain list/ { on = 1 } on' ; }

check() {
  local name=$1 expected=$2 from=$3 to=$4 actual
  actual=$(cd "$repo" && "$SECTION" "$from" "$to" | plain) || true
  if [[ "$actual" == "$expected" ]]; then
    echo "ok   $name"
  else
    echo "FAIL $name"
    diff <(echo "$expected") <(echo "$actual") | sed 's/^/     /' || true
    fails=$((fails + 1))
  fi
}

check "plain list: additions only, in deck order, with counts" '#### Plain list

```
1 Brainstorm
2 Forest
1 Brainstorm
```' HEAD~1 HEAD

check "no plain list when there is nothing to buy" "" HEAD HEAD

if ((fails)); then
  echo "$fails failed"
  exit 1
fi
echo "all passed"
