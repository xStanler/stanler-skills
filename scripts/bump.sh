#!/usr/bin/env bash
# Move every repo in skills.lock to its latest commit (like :Lazy update for lazy-lock.json).
#   scripts/bump.sh            all repos
#   scripts/bump.sh owner/repo just that one
# Then check what changed (git diff skills.lock), test, and commit skills.lock.
set -euo pipefail
cd "$(dirname "$0")/.."
only="${1:-}"
repos="$(awk '!/^[[:space:]]*(#|$)/ && $3 != "local" {print $3}' skills.lock | sort -u)"
for repo in $repos; do
	[[ -n "$only" && "$repo" != "$only" ]] && continue
	new="$(git ls-remote "https://github.com/$repo.git" HEAD | cut -f1)"
	[[ -n "$new" ]] || { echo "!! $repo: couldn't read HEAD"; continue; }
	old="$(awk -v r="$repo" '!/^[[:space:]]*#/ && $3 == r {print $4; exit}' skills.lock)"
	if [[ "$old" == "$new" ]]; then echo "   $repo up to date"; continue; fi
	# Replace the commit on that repo's lines (commented-out undecided lines too)
	awk -v r="$repo" -v o="$old" -v n="$new" '{ if (index($0, r) && index($0, o)) sub(o, n); print }' skills.lock >skills.lock.tmp
	mv skills.lock.tmp skills.lock
	echo "-> $repo ${old:0:12} -> ${new:0:12}  https://github.com/$repo/compare/$old...$new"
done
