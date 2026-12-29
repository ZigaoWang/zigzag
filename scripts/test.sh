#!/bin/bash
# Builds and runs the tests, the suites split across several test processes:
# scripts/test.sh [-j workers] [--shard i/n] [--only Suite]...
# --only runs its suites in one process, unless -j is given too. --shard runs every n-th suite by name, from the i-th.
set -uo pipefail
cd "$(dirname "$0")/.."
# Swift Testing marks results with ✔/✘ or, with SF Symbols, 􁁛/􀢄. Its start marker is ◇ or 􀟈. Logs can join
# other output to a result without a newline, so match the marker and phrase anywhere on a line.

workers=8
split_only=0
shard_of=""
only=()
usage="usage: scripts/test.sh [-j workers] [--shard i/n] [--only Suite]..."
while [ $# -gt 0 ]; do
  case "$1" in
    -j) workers="$2"; split_only=1; shift 2 ;;
    --shard) shard_of="$2"; shift 2 ;;
    --only) only+=("$2"); shift 2 ;;
    *) echo "$usage" >&2; exit 2 ;;
  esac
done
[ -z "$shard_of" ] || [[ "$shard_of" =~ ^[0-9]+/[1-9][0-9]*$ ]] || { echo "$usage" >&2; exit 2; }

dd=build/dd
logs=build/test-logs
rm -rf "$logs" && mkdir -p "$logs"
# Each suite's time in the last runs, kept with the repository so every worktree (a landing's too) splits by them.
times=$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)/zz-test-times
[ -d "$(dirname "$times")" ] || times=build/test-times
# The Mac stays awake through the run: a sleeping display or system fails pictures and animation timing.
caffeinate -d -i -s -w $$ 2>/dev/null &
export TEST_RUNNER_ZIGZAG_TEST_VAULT=memory
# Test windows stay invisible; ZZ_SHOW_TEST_WINDOWS=1 lets the tests that need the real screen show theirs.
[ "${ZZ_SHOW_TEST_WINDOWS:-}" = 1 ] && export TEST_RUNNER_ZZ_SHOW_TEST_WINDOWS=1
# Suites run in a process of their own with every string pseudo-localized from launch (docs/i18n/README.md).
pseudo=(PseudoLocalizedLayoutTests)
xcb=(xcodebuild -project Zigzag.xcodeproj -scheme Zigzag -destination 'platform=macOS' -derivedDataPath "$dd")
# ZZ_JOBS caps the compile jobs, so a build leaves room for whoever is using the Mac.
[ -n "${ZZ_JOBS:-}" ] && xcb+=(-jobs "$ZZ_JOBS")

if ! "${xcb[@]}" build-for-testing -allowProvisioningUpdates > "$logs/build.log" 2>&1; then
  grep -E "error:|BUILD FAILED" "$logs/build.log" | head -30
  echo "build failed, see $logs/build.log"; exit 1
fi

# One list of -only-testing suites per worker, the slowest suites (by the last run's times) shared out first.
if [ ${#only[@]} -gt 0 ] && [ $split_only = 1 ]; then
  python3 -I - "$times" "$workers" "$logs" "${pseudo[*]}" "${only[@]}" <<'EOF'
import os, sys
times_file, workers, logs, pseudo, suites = sys.argv[1], int(sys.argv[2]), sys.argv[3], sys.argv[4].split(), sys.argv[5:]
times = {}
if os.path.exists(times_file):
    for line in open(times_file):
        seconds, suite = line.split()
        times[suite] = float(seconds)
shards = [[0.0, []] for _ in range(workers)]
for suite in sorted(set(suites) - set(pseudo), key=lambda s: (-times.get(s, 1.0), s)):
    shard = min(shards, key=lambda s: s[0])
    shard[0] += times.get(suite, 1.0)
    shard[1].append(suite)
for i, (_, names) in enumerate(shards):
    if names: open(f"{logs}/shard-{i}", "w").write(" ".join(f"-only-testing:ZigzagTests/{s}" for s in names))
named = [s for s in suites if s in pseudo]
if named: open(f"{logs}/shard-pseudo", "w").write(" ".join(f"-only-testing:ZigzagTests/{s}" for s in named))
EOF
elif [ ${#only[@]} -gt 0 ]; then
  for suite in "${only[@]}"; do
    if printf '%s\n' "${pseudo[@]}" | grep -qx "$suite"; then shard=shard-pseudo; else shard=shard-0; fi
    printf -- '-only-testing:ZigzagTests/%s ' "$suite" >> "$logs/$shard"
  done
else
  "${xcb[@]}" test-without-building -enumerate-tests -test-enumeration-style flat -test-enumeration-format json \
    -test-enumeration-output-path "$logs/tests.json" > "$logs/enumerate.log" 2>&1 || { echo "couldn't list the tests"; exit 1; }
  python3 -I - "$logs/tests.json" "$times" "$workers" "$logs" "$shard_of" "${pseudo[@]}" <<'EOF'
import json, os, sys
tests, times_file, workers, logs, shard_of = sys.argv[1], sys.argv[2], int(sys.argv[3]), sys.argv[4], sys.argv[5]
pseudo = sys.argv[6:]
# Suites this machine can't run (ZZ_SKIP_SUITES, e.g. keychain suites in the test VM) are left out.
skipped = os.environ.get("ZZ_SKIP_SUITES", "").split()
counts = {}
for value in json.load(open(tests))["values"]:
    for test in value["enabledTests"]:
        suite = test["identifier"].split("/")[1]
        if suite not in pseudo and suite not in skipped: counts[suite] = counts.get(suite, 0) + 1
# --shard i/n keeps every n-th suite by name, from the i-th; the pseudo-localized suites run in shard 0 only.
if shard_of:
    index, total = map(int, shard_of.split("/"))
    names = sorted(counts)
    skipped += [s for k, s in enumerate(names) if k % total != index]
    counts = {s: counts[s] for k, s in enumerate(names) if k % total == index}
    if index != 0:
        skipped += pseudo
        pseudo = []
times = {}
if os.path.exists(times_file):
    for line in open(times_file):
        seconds, suite = line.split()
        times[suite] = float(seconds)
shards = [[0.0, []] for _ in range(workers)]
for suite in sorted(counts, key=lambda s: -times.get(s, 0.1 * counts[s])):
    shard = min(shards, key=lambda s: s[0])
    shard[0] += times.get(suite, 0.1 * counts[suite])
    shard[1].append(suite)
# The first worker runs everything the others don't, so a test -only-testing can't name still runs.
others = [s for _, suites in shards[1:] for s in suites] + pseudo + skipped
open(f"{logs}/shard-0", "w").write(" ".join(f"-skip-testing:ZigzagTests/{s}" for s in others))
if pseudo: open(f"{logs}/shard-pseudo", "w").write(" ".join(f"-only-testing:ZigzagTests/{s}" for s in pseudo))
for i, (_, suites) in enumerate(shards[1:], 1):
    if suites: open(f"{logs}/shard-{i}", "w").write(" ".join(f"-only-testing:ZigzagTests/{s}" for s in suites))
EOF
fi

pids=()
# Ends what this run left running, however it ends: only processes whose executable is in this worktree's build, and
# the helpers launchd started for this run's test hosts (WebKit's too), which it doesn't always end with them.
products="$PWD/$dd/Build/Products/"
app="${products}Debug/Zigzag.app"
hosts="$logs/hosts"
# Processes whose executable path starts with $1.
running_from() {
  ps -axo pid=,comm= | awk -v p="$1" '{ pid = $1; sub(/^ *[0-9]+ /, ""); if (index($0, p) == 1) print pid }'
}
in_build() { running_from "$products"; }
cleanup() {
  trap - EXIT INT TERM
  [ -n "${sampler:-}" ] && { kill "$sampler"; wait "$sampler"; } 2>/dev/null
  [ ${#watchers[@]} -gt 0 ] && { kill "${watchers[@]}"; wait "${watchers[@]}"; } 2>/dev/null
  [ ${#pids[@]} -gt 0 ] && kill "${pids[@]}" 2>/dev/null
  left=$(in_build)
  if [ -n "$left" ]; then
    kill $left 2>/dev/null
    sleep 2
  fi
  # A host's helpers are the services in its launchd domain, which names the app that made it.
  for host in $(sort -u "$hosts" 2>/dev/null); do
    kill -0 "$host" 2>/dev/null && continue
    launchctl print "pid/$host" 2>/dev/null | awk -v app="$app" '
      $1 == "originator" { mine = ($3 == app) }
      /^\tservices = \{/ { on = 1; next }
      on && /^\t\}/ { on = 0 }
      on && $1 ~ /^[1-9][0-9]*$/ { services = services " " $1 }
      END { if (mine && services != "") print services }' | xargs kill -9 2>/dev/null
    # Suites its tests emptied, which the system wrote out again as it ended (DevDefaults.noteEmptiedSuite).
    list="$(getconf DARWIN_USER_TEMP_DIR)ZigzagTests-Suites-$host"
    [ -f "$list" ] || continue
    while read -r suite; do
      case "$suite" in ""|*/*|wang.zigao.zigzag*) continue ;; esac
      file="$HOME/Library/Preferences/$suite.plist"
      [ "$(plutil -convert json -o - "$file" 2>/dev/null)" = "{}" ] && rm -f "$file"
    done < "$list"
    rm -f "$list"
  done
  left=$(in_build)
  [ -n "$left" ] && kill -9 $left 2>/dev/null
  return 0
}
trap cleanup EXIT
trap 'exit 130' INT TERM

# A shard whose log hasn't grown and whose processes used under 1% CPU for ZZ_HANG_MINUTES (8) is hung: its test host
# is sampled to build/test-logs/hang-<shard>.txt, it's stopped, and the suites it left unfinished are marked failed.
hang_minutes=${ZZ_HANG_MINUTES:-8}
# The shard's test hosts: this build's Zigzag started with its ZZ_TEST_SHARD.
shard_hosts() {
  for host in $(running_from "$app/Contents/MacOS/Zigzag"); do
    ps -E -o command= -p "$host" 2>/dev/null | grep -q -E "(^| )ZZ_TEST_SHARD=$1( |$)" && echo "$host"
  done
}
# The process $1 and everything under it.
tree_of() {
  ps -axo pid=,ppid= | awk -v root="$1" '{ parent[$1] = $2 } END {
    for (p in parent) { q = p; while (q != "" && q != 0 && q != 1) { if (q == root) { print p; break } q = parent[q] } } }'
}
# Their CPU time so far, in seconds.
cpu_seconds() {
  [ $# -gt 0 ] || { echo 0; return; }
  ps -o time= -p "$(echo "$@" | tr ' ' ,)" 2>/dev/null | awk '{ n = split($1, f, ":"); s = 0; for (i = 1; i <= n; i++) s = s * 60 + f[i]; t += s } END { printf "%.2f\n", t }'
}
watch_shard() {
  local name=$1 pid=$2 log=$3 since size cpu now last_size last_cpu procs
  since=$(date +%s); last_size=0; last_cpu=0
  while kill -0 "$pid" 2>/dev/null; do
    sleep 15
    procs="$(tree_of "$pid") $(shard_hosts "$name")"
    size=$(wc -c < "$log" 2>/dev/null || echo 0)
    # shellcheck disable=SC2086
    cpu=$(cpu_seconds $procs)
    now=$(date +%s)
    # Any output, a process ending, or 1% of a CPU since the last activity counts as activity.
    if [ "$size" != "$last_size" ] || awk -v c="$cpu" -v l="$last_cpu" -v e=$((now - since)) 'BEGIN { exit !(c < l || c - l >= 0.01 * e) }'; then
      since=$now; last_size=$size; last_cpu=$cpu
      continue
    fi
    [ $((now - since)) -ge $((hang_minutes * 60)) ] || continue
    kill -0 "$pid" 2>/dev/null || return 0
    # The last test that started and didn't finish (else the last started), and the suites left unfinished.
    local last suites hung
    last=$(grep -a -o -E '([◇􀟈] Test .* started|[✔✘􁁛􀢄] Test .* (passed|failed))' "$log" | awk '
      /^[◇􀟈]/ { sub(/^[◇􀟈] Test /, ""); sub(/ started$/, ""); if ($0 != "run") { open[$0] = ++n; latest = $0 } next }
      { sub(/^[✔✘􁁛􀢄] Test /, ""); sub(/ (passed|failed).*$/, ""); delete open[$0] }
      END { for (t in open) if (open[t] > best) { best = open[t]; name = t } print (name != "" ? name : latest) }')
    suites=$(grep -a -o -E '([◇􀟈] Suite [A-Za-z0-9_]+ started|[✔✘􁁛􀢄] Suite [A-Za-z0-9_]+ (passed|failed))' "$log" | awk '
      /^[◇􀟈]/ { open[$3] = 1; next } { delete open[$3] } END { for (s in open) print s }' | sort)
    if [ -z "$suites" ] && grep -q -- -only-testing "$logs/$name"; then
      suites=$(tr ' ' '\n' < "$logs/$name" | sed -n 's|^-only-testing:ZigzagTests/||p' | while read -r s; do
        grep -a -q -E "[✔􁁛] Suite $s passed" "$log" || echo "$s"; done)
    fi
    # In a log of its own: xcodebuild writes over lines added to its log.
    echo "HUNG: $name ($(echo $suites)) after $hang_minutes min, last test: ${last:-none started}" | tee "$logs/$name-hang.log"
    for s in $suites; do echo "✘ Suite $s failed: hung, stopped by the watchdog" >> "$logs/$name-hang.log"; done
    hung=$(shard_hosts "$name")
    rm -f "$logs/hang-$name.txt"
    # shellcheck disable=SC2086
    for host in ${hung:-$pid}; do
      sample "$host" 3 -file "$logs/hang-$name.tmp" >/dev/null 2>&1
      cat "$logs/hang-$name.tmp" >> "$logs/hang-$name.txt" 2>/dev/null; rm -f "$logs/hang-$name.tmp"
    done
    # xcodebuild first, or it starts the test host again.
    procs=$(tree_of "$pid")
    # shellcheck disable=SC2086
    kill $procs 2>/dev/null
    for _ in 1 2 3 4 5 6 7 8 9 10; do kill -0 "$pid" 2>/dev/null || break; sleep 1; done
    # shellcheck disable=SC2086
    kill -9 $procs 2>/dev/null
    # shellcheck disable=SC2086
    kill -9 $hung $(shard_hosts "$name") 2>/dev/null
    return 0
  done
}
watchers=()
# The test hosts are gone by the end, so their IDs are noted while they run.
(while :; do running_from "$app/Contents/MacOS/Zigzag" >> "$hosts"; sleep 1; done) &
sampler=$!
for shard in $(ls "$logs" | grep -E '^shard-([0-9]+|pseudo)$' | sed "s|^|$logs/|"); do
  # The pseudo shard's test host starts with every string pseudo-localized.
  case "$shard" in *-pseudo) export TEST_RUNNER_ZIGZAG_PSEUDO_LOCALIZE=1 ;; *) unset TEST_RUNNER_ZIGZAG_PSEUDO_LOCALIZE ;; esac
  # The test host is told its shard, so the watchdog can find it.
  export TEST_RUNNER_ZZ_TEST_SHARD="${shard##*/}"
  # shellcheck disable=SC2046
  "${xcb[@]}" test-without-building -parallel-testing-enabled NO -test-timeouts-enabled YES \
    -maximum-test-execution-time-allowance 600 -resultBundlePath "$shard.xcresult" $(cat "$shard") > "$shard.log" 2>&1 &
  pids+=($!)
  watch_shard "${shard##*/}" $! "$shard.log" &
  watchers+=($!)
done
unset TEST_RUNNER_ZIGZAG_PSEUDO_LOCALIZE TEST_RUNNER_ZZ_TEST_SHARD
status=0
for pid in "${pids[@]}"; do wait "$pid" || status=1; done
# A shard whose test host crashed or never started ends without a result line: never a pass.
for shard in $(ls "$logs" | grep -E '^shard-([0-9]+|pseudo)\.log$' | sed "s|^|$logs/|"); do
  if ! grep -a -q -E '[✔✘􁁛􀢄] Test run with [0-9]+ tests? in [0-9]+ suites? (passed|failed)' "$shard"; then
    echo "no test results in ${shard##*/}: the test host crashed or didn't start"
    status=1
  fi
  # A test host that crashed or timed out mid-run is started again for the tests left: the test it was in failed.
  # Noted as a failed suite in a log of its own, for whoever reruns the failed suites.
  name=${shard##*/}; name=${name%.log}
  grep -a -o -E '([◇􀟈] Test .* started|[✔✘􁁛􀢄] Test .* (passed|failed)|[◇􀟈] Suite [A-Za-z0-9_]+ started|[✔✘􁁛􀢄] Suite [A-Za-z0-9_]+ (passed|failed)|Restarting after unexpected exit)' "$shard" | awk '
    /^Restarting/ { best = 0; test = ""; for (t in open) if (open[t] > best) { best = open[t]; test = t }
      best = 0; suite = ""; for (s in suites) if (suites[s] > best) { best = suites[s]; suite = s }
      print (suite != "" ? suite : "unknown"), (test != "" ? test : "unknown"); delete open; delete suites; next }
    /^[◇􀟈] Suite/ { suites[$3] = ++n; next }
    /^[✔✘􁁛􀢄] Suite/ { delete suites[$3]; next }
    /^[◇􀟈] Test/ { sub(/^[◇􀟈] Test /, ""); sub(/ started$/, ""); if ($0 != "run") open[$0] = ++n; next }
    { sub(/^[✔✘􁁛􀢄] Test /, ""); sub(/ (passed|failed).*$/, ""); delete open[$0] }' | while read -r suite test; do
    echo "CRASHED: $suite $test in $name, its test host was started again"
    echo "✘ Suite $suite failed: the test host crashed or timed out in $test" >> "$logs/$name-crash.log"
  done
  [ -s "$logs/$name-crash.log" ] && status=1
done

# Suite times for the next run's split, over the last ones, and the summary.
if [ ${#only[@]} -eq 0 ]; then
  cat "$logs"/shard-*.log | grep -a -o -E '[✔✘􁁛􀢄] Suite [A-Za-z0-9_]+ (passed|failed) after [0-9.]+ seconds' \
    | awk '{ print $(NF-1), $3 }' > "$logs/times"
  previous=/dev/null
  [ -f "$times" ] && previous="$times"
  awk '{ t[$2] = $1 } END { for (s in t) print t[s], s }' "$previous" "$logs/times" | sort -k2 > "$times.$$" && mv "$times.$$" "$times"
fi
# Each process's tests and suites from its result bundle, which counts every launch of a restarted test host; its
# last result line when the bundle can't be read.
for shard in $(ls "$logs" | grep -E '^shard-([0-9]+|pseudo)\.log$' | sed "s|^|$logs/|"); do
  xcrun xcresulttool get test-results tests --path "${shard%.log}.xcresult" 2>/dev/null | python3 -I -c '
import json, sys
counts = {"Test Case": 0, "Test Suite": 0}
def walk(node):
    if node.get("nodeType") in counts: counts[node["nodeType"]] += 1
    for child in node.get("children", []): walk(child)
for node in json.load(sys.stdin)["testNodes"]: walk(node)
if not counts["Test Case"]: sys.exit(1)
print("counted", counts["Test Case"], counts["Test Suite"])' 2>/dev/null \
    || grep -a -o -E '[✔✘􁁛􀢄] Test run with [0-9]+ tests? in [0-9]+ suites?' "$shard" | tail -1 | awk '{ print "counted", $5, $8 }'
done > "$logs/counts"
# Matched anywhere on a line: other output can run into the result without a line break.
{ cat "$logs/counts"; cat "$logs"/shard-*.log | grep -a -o -E '[✔✘􁁛􀢄] Test run with [0-9]+ tests? in [0-9]+ suites? (passed|failed)( after [0-9.]+ seconds)?.*'; } | awk -v failed=$status '
  $1 == "counted" { t += $2; s += $3; next }
  { for (i = 1; i <= NF; i++) if ($i == "after" && $(i+1) + 0 > secs) secs = $(i+1) + 0
    if ($0 ~ /failed after/) failed = 1 }
  END { if (t == 0) failed = 1; printf "%d tests in %d suites %s, the slowest process %.1f s\n", t, s, failed ? "failed" : "passed", secs }'
# No tests at all ran: whatever was asked for didn't run, which is never a pass.
grep -a -q -E '[✔✘􁁛􀢄] Test run with [1-9][0-9]* tests?' "$logs"/shard-*.log || status=1
grep -a -h "Test case '.*' failed on" "$logs"/shard-*.log | sed -E "s/Test case '([^']+)'.*/  failed: \1/" | sort -u
# Swift Testing's failures too, so a CI log says what failed without the logs artifact.
# One run with arguments says them before the place: "recorded an issue with 1 argument index → 4 at File.swift:1".
grep -a -h -oE "[✘􀢄] Test .* recorded an issue (with [0-9]+ arguments? .* )?at [^ :]+\.swift:[0-9]+" "$logs"/shard-*.log | sed -E 's/^[✘􀢄] Test /  failed: /' | sort -u | head -80
[ $status -eq 0 ] || echo "see $logs for the full logs"
exit $status
