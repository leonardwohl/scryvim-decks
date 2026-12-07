#!/usr/bin/env bash
# List the cards to buy (and the ones freed up) for the deck changes on a branch.
#
#   ./buylist                compare where this branch left master with its last commit
#   ./buylist <base>         same, against another base branch
#   ./buylist <from> <to>    compare two commits or branches exactly as given
#
# Each .dec file is a separate deck: cards are totalled per name (main deck,
# commander, sideboard and maybeboard alike) and only the differences are
# listed. Printings (set codes), comments, count lines and the order of lines
# don't matter. Uncommitted changes are not included.
set -euo pipefail

usage() { sed -n '2,11s/^# \{0,1\}//p' "$0"; }

[[ ${1:-} == -h || ${1:-} == --help ]] && {
  usage
  exit 0
}

case $# in
0 | 1)
  if (($# == 1)); then
    target=$1
  elif git rev-parse -q --verify origin/master >/dev/null; then
    target=origin/master
  else
    target=master
  fi
  from=$(git merge-base "$target" HEAD)
  to=HEAD
  ;;
2)
  from=$1
  to=$2
  ;;
*)
  usage >&2
  exit 2
  ;;
esac

git rev-parse -q --verify "$from^{commit}" >/dev/null || {
  echo "buylist: unknown commit: $from" >&2
  exit 2
}
git rev-parse -q --verify "$to^{commit}" >/dev/null || {
  echo "buylist: unknown commit: $to" >&2
  exit 2
}

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# Card totals of a decklist on stdin, one "key<TAB>count<TAB>name" line per card.
# Mirrors scryvim's line format: `4 Name`, `4x Name`, `SB: Name`, a set code
# `(M10) 146` or `[M10]`, and comments after the card (` # ...`, or ` // ...`
# unless what follows ` //` reads like the second half of a card name such as
# `Fire // Ice`).
totals() {
  awk '
    BEGIN {
      split("deck sideboard commander companion maybeboard", s, " ")
      for (i in s) SECTION[s[i]] = 1
      split("a an and as at by for from in into of on or the to upon with", m, " ")
      for (i in m) MINOR[m[i]] = 1
    }
    function trim(x) { sub(/^[ \t]+/, "", x); sub(/[ \t]+$/, "", x); return x }
    function has_set(x) { return x ~ /[ \t]\([^()]*\)/ || x ~ /[ \t]\[[^]]*\]/ }
    function looks_like_name(x,   n, w, i) {
      sub(/[([].*$/, "", x)
      if (x !~ /^[A-Z]/) return 0
      n = split(x, w, /[ \t]+/)
      for (i = 1; i <= n; i++)
        if (w[i] ~ /^[a-z]/ && !(w[i] in MINOR)) return 0
      return 1
    }
    {
      line = $0
      sub(/\r$/, "", line)
      if (line ~ /^[ \t]*$/ || line ~ /^[ \t]*(\/\/|#)/) next
      word = tolower(trim(line)); sub(/[ \t]*:$/, "", word)
      if (word in SECTION) next

      rest = trim(line)
      sub(/^[Ss][Bb]:[ \t]*/, "", rest)
      count = 1
      if (match(rest, /^[0-9]+[xX]?[ \t]+/)) {
        count = substr(rest, 1, RLENGTH) + 0
        rest = substr(rest, RLENGTH + 1)
      }
      if (match(rest, /[ \t]+#/)) rest = substr(rest, 1, RSTART - 1)

      name = ""
      while (match(rest, /[ \t]+\/\//)) {
        before = substr(rest, 1, RSTART - 1)
        after = trim(substr(rest, RSTART + RLENGTH))
        if (has_set(name before) || after == "" || !looks_like_name(after)) { rest = before; break }
        name = name before " // "
        rest = after
      }
      name = name rest
      sub(/[ \t]+\([^()]*\).*$/, "", name)
      sub(/[ \t]+\[[^]]*\].*$/, "", name)
      name = trim(name)
      gsub(/[ \t]+/, " ", name)
      if (name == "") next

      key = tolower(name)
      if (!(key in total)) { order[++n] = key; display[key] = name }
      total[key] += count
    }
    END { for (i = 1; i <= n; i++) print order[i] "\t" total[order[i]] "\t" display[order[i]] }
  '
}

decks() { git ls-tree -r --name-only "$1" | grep '\.dec$' || true; }

{
  decks "$from"
  decks "$to"
} | sort -u >"$tmp/decks"

buy=0
printed=0
while IFS= read -r deck; do
  label=$deck
  if git cat-file -e "$from:$deck" 2>/dev/null; then
    git show "$from:$deck" | totals >"$tmp/old"
  else
    : >"$tmp/old"
    label="$deck (new)"
  fi
  if git cat-file -e "$to:$deck" 2>/dev/null; then
    git show "$to:$deck" | totals >"$tmp/new"
  else
    : >"$tmp/new"
    label="$deck (deleted)"
  fi

  # "1|2 <TAB> key <TAB> line": additions (1) before removals (2), by name.
  awk -F '\t' '
    FILENAME == ARGV[1] { old[$1] = $2; oname[$1] = $3; next }
    { new[$1] = $2; nname[$1] = $3 }
    END {
      for (k in new) if (new[k] > old[k] + 0) printf "1\t%s\t  + %d %s\n", k, new[k] - old[k], nname[k]
      for (k in old) if (old[k] > new[k] + 0) printf "2\t%s\t  - %d %s\n", k, old[k] - new[k], oname[k]
    }
  ' "$tmp/old" "$tmp/new" | LC_ALL=C sort -t "$(printf '\t')" -k1,1 -k2,2 | cut -f3 >"$tmp/diff"

  [[ -s $tmp/diff ]] || continue
  ((printed)) && echo
  echo "$label"
  cat "$tmp/diff"
  printed=1
  while read -r sign qty _; do
    [[ $sign == + ]] && buy=$((buy + qty))
  done <"$tmp/diff"
done <"$tmp/decks"

if ((printed)); then
  echo
  ((buy == 1)) && echo "Total to buy: 1 card" || echo "Total to buy: $buy cards"
else
  echo "No card changes."
fi
