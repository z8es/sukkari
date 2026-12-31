#!/bin/bash
# Puts the logs and pictures of a run on a branch: results.sh <branch> <job status>
set -u
OUT=$(mktemp -d); mkdir -p "$OUT/shots"
for f in /tmp/sukkari-shots/*.png; do [ -f "$f" ] && sips -s format jpeg -s formatOptions 88 "$f" --out "$OUT/shots/$(basename "${f%.png}").jpg" >/dev/null; done
cp build/shots/*.jpg "$OUT/shots/" 2>/dev/null; cp build/*.log build/*.txt "$OUT/" 2>/dev/null
cd "$OUT" && git init -q -b "$1" && git config user.name ci && git config user.email ci@users.noreply.github.com
echo "$GITHUB_SHA $2" > run.txt
git add -A && git commit -qm "Results of $GITHUB_SHA" && git push -qf "https://x-access-token:$TOKEN@github.com/$GITHUB_REPOSITORY.git" "$1"
