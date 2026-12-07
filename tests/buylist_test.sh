#!/usr/bin/env bash
# Tests for ./buylist.sh. Run: tests/buylist_test.sh
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
BUYLIST="$ROOT/buylist.sh"
fails=0

# Make a repo whose master has the files in $1 (a function that writes them),
# and a branch "pr" with the files from $2 on top.
make_repo() {
  local dir
  dir=$(mktemp -d)
  (
    cd "$dir"
    git init -q -b master
    git config user.email t@t
    git config user.name t
    "$1"
    git add -A
    git commit -q --allow-empty -m base
    git checkout -q -b pr
    "$2"
    git add -A
    git commit -q --allow-empty -m pr
  )
  echo "$dir"
}

check() {
  local name=$1 expected=$2 actual
  actual=$(cd "$REPO" && "$BUYLIST" "${@:3}" 2>&1) || true
  if [[ "$actual" == "$expected" ]]; then
    echo "ok   $name"
  else
    echo "FAIL $name"
    diff <(echo "$expected") <(echo "$actual") | sed 's/^/     /' || true
    fails=$((fails + 1))
  fi
}

# --- reorder, section moves and comments produce nothing -------------------
base1() {
  cat >a.dec <<'EOF'
// Commander
1 Atraxa, Grand Unifier

// ramp (otag:ramp)
1 Sol Ring
4x Forest
EOF
}
pr1() {
  cat >a.dec <<'EOF'
// Commander
1 Atraxa, Grand Unifier

// lands (t:land)
2 Forest
2 Forest (M10) 246
// ramp stuff (otag:ramp)
1 Sol Ring [C21]
EOF
}
REPO=$(make_repo base1 pr1)
check "reorder, printings and comments are not changes" "No card changes."

# --- quantities, additions and removals --------------------------------------
base2() {
  printf '1 Sol Ring\n1 Forest\n1 Opt\n' >a.dec
}
pr2() {
  printf '1 Sol Ring\n3 Forest\n1 Brainstorm\n' >a.dec
}
REPO=$(make_repo base2 pr2)
check "quantities, additions and removals" "a.dec
  + 1 Brainstorm
  + 2 Forest
  - 1 Opt

Total to buy: 3 cards"

# --- sideboard, maybeboard, comments after cards, split cards ----------------
base3() {
  printf 'Deck\n1 Opt\n' >a.dec
}
pr3() {
  cat >a.dec <<'EOF'
Deck
1 Opt
1 Fire // Ice
1 Delver of Secrets // flip early
1 Lightning Bolt # cheap
SB: 1 Duress
SB: Negate
Sideboard
2x Pyroblast
Maybeboard:
1 Fable of the Mirror-Breaker // Reflection of Kiki-Jiki
EOF
}
REPO=$(make_repo base3 pr3)
check "sideboard, maybeboard and trailing comments" "a.dec
  + 1 Delver of Secrets
  + 1 Duress
  + 1 Fable of the Mirror-Breaker // Reflection of Kiki-Jiki
  + 1 Fire // Ice
  + 1 Lightning Bolt
  + 1 Negate
  + 2 Pyroblast

Total to buy: 8 cards"

# --- new and deleted decks, moves between decks, unchanged decks -------------
base4() {
  printf '1 Sol Ring\n1 Opt\n' >old.dec
  printf '1 Forest\n' >same.dec
  printf '1 Opt\n' >other.dec
}
pr4() {
  git rm -q old.dec
  printf '1 Sol Ring\n1 Island\n' >new.dec
  printf '1 Forest\n' >same.dec
  printf '1 Opt\n1 Sol Ring\n' >other.dec
  printf 'notes\n' >notes.md
}
REPO=$(make_repo base4 pr4)
check "new, deleted and unchanged decks" "new.dec (new)
  + 1 Island
  + 1 Sol Ring

old.dec (deleted)
  - 1 Opt
  - 1 Sol Ring

other.dec
  + 1 Sol Ring

Total to buy: 3 cards"

# --- compares from where the branch left master, not master's tip ------------
REPO=$(make_repo base2 pr2)
(cd "$REPO" && git checkout -q master && printf '1 Mox Pearl\n' >m.dec && git add -A && git commit -q -m later && git checkout -q pr)
check "base is the merge base with master" "a.dec
  + 1 Brainstorm
  + 2 Forest
  - 1 Opt

Total to buy: 3 cards"

# --- explicit refs are compared as given -------------------------------------
check "explicit refs" "a.dec
  + 1 Opt
  - 1 Brainstorm
  - 2 Forest

m.dec (new)
  + 1 Mox Pearl

Total to buy: 2 cards" pr master

# --- singular total ------------------------------------------------------------
base5() { printf '1 Opt\n' >a.dec; }
pr5() { printf '1 Opt\n1 Ponder\n' >a.dec; }
REPO=$(make_repo base5 pr5)
check "singular total" "a.dec
  + 1 Ponder

Total to buy: 1 card"

if ((fails)); then
  echo "$fails failed"
  exit 1
fi
echo "all passed"
