#!/bin/zsh
# Builds Afterglow and runs every check. Each run gets its own new folder in .checks/ and nothing is deleted.
cd "${0:A:h}" || exit 1
./build.sh || exit 1
mkdir -p .checks || exit 1
D=$(mktemp -d ".checks/$(date +%Y-%m-%d-%H%M%S)-XXXX") || exit 1
A=Afterglow.app/Contents/MacOS/Afterglow
for p in part1 part2 part3 part4 part5 part6 part7 part8 part9 part10 part11 rest; do
  ( $A --check "$D" pictures $p > "$D/$p.log" 2>&1; echo $? > "$D/$p.exit" ) &
done
wait
grep -H FAIL "$D"/*.log
echo "$(cat "$D"/*.log | grep PASS | sort -u | wc -l | tr -d ' ') different checks passed. Logs and pictures: $D"
bad=0; for f in "$D"/*.exit; do [ "$(cat "$f")" = 0 ] || { echo "Failed: ${f:t:r}"; bad=1 }; done
[ $bad = 0 ] && echo "All 12 groups passed"
exit $bad
