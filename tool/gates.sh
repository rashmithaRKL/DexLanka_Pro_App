#!/bin/sh
# All mobile gates at once: format, analyzer, tests. One PASS/FAIL line each.
cd "$(dirname "$0")/.." || exit 1
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
dart format --output=none --set-exit-if-changed lib/erp test tool >"$out/format" 2>&1 & f=$!
flutter analyze --no-pub >"$out/analyze" 2>&1 & a=$!
flutter test --no-pub >"$out/test" 2>&1 & t=$!
failed=0
report() {
  if wait "$2"; then echo "$1 PASS $3"; else failed=1; echo "$1 FAIL"; grep -vE '^00:[0-9]+ \+[0-9]+: /' "$out/$1" | tail -40; fi
}
report format $f
report analyze $a
report test $t
tail -1 "$out/test" | tr '\r' '\n' | tail -1
exit $failed
