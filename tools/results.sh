#!/bin/bash
# Puts the test log and the pictures on the branch ci-results: results.sh tested|done <job status>
set -u
OUT=$(mktemp -d); mkdir -p "$OUT/shots"
for f in /tmp/sukkari-shots/*.png; do [ -f "$f" ] && sips -s format jpeg -s formatOptions 88 "$f" --out "$OUT/shots/$(basename "${f%.png}").jpg" >/dev/null; done
cp build/shots/*.jpg "$OUT/shots/" 2>/dev/null; cp build/test.log /tmp/pictures.log "$OUT/" 2>/dev/null
cd "$OUT" && git init -q -b ci-results && git config user.name ci && git config user.email ci@users.noreply.github.com
echo "$1 $GITHUB_SHA $2" > run.txt
git add -A && git commit -qm "Results of $GITHUB_SHA" && git push -qf "https://x-access-token:$TOKEN@github.com/$GITHUB_REPOSITORY.git" ci-results
