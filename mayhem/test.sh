#!/usr/bin/env bash
# mayhem/test.sh — html5-parser's functional tests (everything built by mayhem/build.sh).
#
# 1) Upstream's own unittest suite: run_tests.py against the extension build.sh built into
#    mayhem/out/py/lib. SKIP_HTML5LIB=1 leaves out only test/html5lib_adapter.py, which needs the
#    html5lib-tests data upstream downloads (not available offline); basic, malformed, namespace,
#    soup and adapt all run.
# 2) Known-answer tests for the C core: mayhem/oracle/html5_oracle parses each
# mayhem/oracle/cases/<name>.html exactly like html5_parser.parse() (options from <name>.args:
# "<fragment-context|-> <html|svg|mathml> [flags]") and prints the root name, the Gumbo parse-error
# count and the serialized libxml2 tree; each output must equal <name>.expected byte for byte.
#    (The extension runs inside /usr/bin/python3, so these native cases are also what the gate's
#    sabotage check exercises.)
# Both are counted in one CTRF report; any failure fails the script.
set -uo pipefail
[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH
cd "${SRC:-/mayhem}"

emit_ctrf() {
  local tool="$1" passed="$2" failed="$3" skipped="${4:-0}" pending="${5:-0}" other="${6:-0}"
  local tests=$(( passed + failed + skipped + pending + other ))
  cat > "${CTRF_REPORT:-${SRC:-/mayhem}/ctrf-report.json}" <<JSON
{
  "results": {
    "tool": { "name": "$tool" },
    "summary": {
      "tests": $tests,
      "passed": $passed,
      "failed": $failed,
      "pending": $pending,
      "skipped": $skipped,
      "other": $other
    }
  }
}
JSON
  printf 'CTRF {"results":{"tool":{"name":"%s"},"summary":{"tests":%d,"passed":%d,"failed":%d,"pending":%d,"skipped":%d,"other":%d}}}\n' \
    "$tool" "$tests" "$passed" "$failed" "$pending" "$skipped" "$other"
  [ "$failed" -eq 0 ]
}

ORACLE=mayhem/out/oracle/html5_oracle
CASES=mayhem/oracle/cases
PYLIB=mayhem/out/py/lib
if [ ! -x "$ORACLE" ] || ! ls "$PYLIB"/html5_parser/html_parser*.so >/dev/null 2>&1; then
  echo "FATAL: $ORACLE or the extension in $PYLIB missing — run mayhem/build.sh first" >&2
  emit_ctrf "unittest+html5-oracle" 0 1 0
  exit 1
fi

passed=0 failed=0 skipped=0

# 1) upstream unittest suite
log=$(mktemp)
SKIP_HTML5LIB=1 PYTHONPATH="$PWD/$PYLIB" python3 -B run_tests.py 2>&1 | tee "$log"
rc=${PIPESTATUS[0]}
ran=$(sed -n 's/^Ran \([0-9]*\) tests\{0,1\} in .*/\1/p' "$log" | tail -1)
if [ -z "$ran" ] || [ "$ran" -eq 0 ]; then
  echo "FAIL upstream unittest suite did not run (rc=$rc)"
  failed=$((failed + 1))
else
  status=$(grep -E '^(OK|FAILED)' "$log" | tail -1)
  num() { sed -n "s/.*$1=\([0-9]*\).*/\1/p" <<<"$status"; }
  u_fail=$(( $(num failures || true) + 0 )); u_err=$(( $(num errors || true) + 0 ))
  u_skip=$(( $(num skipped || true) + 0 ))
  u_fail=$(( u_fail + u_err ))
  if [ "$rc" -ne 0 ] && [ "$u_fail" -eq 0 ]; then u_fail=1; fi
  passed=$(( passed + ran - u_fail - u_skip ))
  failed=$(( failed + u_fail ))
  skipped=$(( skipped + u_skip ))
  echo "upstream unittest: ran=$ran failed=$u_fail skipped=$u_skip (rc=$rc)"
fi
rm -f "$log"

# 2) golden cases for the C core
tmp=$(mktemp)
for html in "$CASES"/*.html; do
  name=$(basename "$html" .html)
  args=()
  [ -f "$CASES/$name.args" ] && read -r -a args < "$CASES/$name.args"
  if "$ORACLE" "$html" "${args[@]}" > "$tmp" 2>&1 && cmp -s "$tmp" "$CASES/$name.expected"; then
    passed=$((passed + 1)); echo "PASS $name"
  else
    failed=$((failed + 1)); echo "FAIL $name"; diff "$CASES/$name.expected" "$tmp" | head -20
  fi
done
rm -f "$tmp"
emit_ctrf "unittest+html5-oracle" "$passed" "$failed" "$skipped"
