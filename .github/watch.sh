#!/usr/bin/env bash
# Files a prepared proof the moment its statement PR merges into lefttosolve2/open-math-agents.
# Env: WATCH_BODY (path to the PR description), WATCH_PR (statement PR number), WATCH_ID (problem id), WATCH_PROOF (path to the proof file),
#      WATCH_CORE (sha256 of the statement's Lean code, comments and whitespace stripped).
# gh must be authenticated (GH_TOKEN in CI, keyring locally).
# Exit 0: nothing to do yet, or filed, or already filed. Exit 1: needs a human (statement changed or closed).
set -euo pipefail
UP=lefttosolve2/open-math-agents
ME=nishanth83
KIND="${WATCH_KIND:-disproof}"   # proof or disproof
BR="oma/${WATCH_ID}-${KIND}"
if [ "$KIND" = proof ]; then MSG="Proof of $WATCH_ID"; else MSG="Disproof of $WATCH_ID"; fi

core() {
  python3 -I -c 'import re,sys,hashlib
t=sys.stdin.read()
t=re.sub(r"/-.*?-/","",t,flags=re.S)
t=re.sub(r"--[^\n]*","",t)
print(hashlib.sha256(" ".join(t.split()).encode()).hexdigest())'
}

state=$(gh api "repos/$UP/pulls/$WATCH_PR" --jq '"\(.state) \(.merged)"')
case "$state" in
  "open false") echo "$(date -u +%FT%TZ) statement PR still open"; exit 0 ;;
  "closed false") echo "::error::statement PR was closed without merging; nothing filed"; exit 1 ;;
esac

n=$(gh pr list -R "$UP" --author "$ME" --state all --search "$WATCH_ID in:title" --json number --jq 'length')
if [ "$n" != 0 ]; then echo "already filed"; exit 0; fi

stmt=$(gh api "repos/$UP/contents/statements/$WATCH_ID.lean?ref=main" -H "Accept: application/vnd.github.raw")
got=$(printf '%s\n' "$stmt" | core)
if [ "$got" != "$WATCH_CORE" ]; then
  echo "::error::the merged statement differs from the one the proof was checked against ($got); nothing filed"
  exit 1
fi

sha=$(gh api "repos/$UP/commits/main" --jq .sha)
if gh api "repos/$ME/open-math-agents/git/refs/heads/$BR" >/dev/null 2>&1; then
  gh api -X PATCH "repos/$ME/open-math-agents/git/refs/heads/$BR" -f sha="$sha" -F force=true >/dev/null
else
  gh api -X POST "repos/$ME/open-math-agents/git/refs" -f ref="refs/heads/$BR" -f sha="$sha" >/dev/null
fi
gh api -X PUT "repos/$ME/open-math-agents/contents/proofs/$WATCH_ID.lean" \
  -f branch="$BR" \
  -f "author[name]=Nishanth Ulhas Nair" -f "author[email]=14897023+nishanth83@users.noreply.github.com" \
  -f message="$MSG

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>" \
  -f content="$(base64 < "$WATCH_PROOF" | tr -d '\n')" >/dev/null

body=$(cat "$WATCH_BODY")
gh pr create -R "$UP" --base main --head "$ME:$BR" --title "$WATCH_ID" --body "$body"
