#!/usr/bin/env bash
# PP.7's quotable numbers in one go (perf/ARCHITECTURE_PP_SPEED.md section 6): the
# preprocessor over PureDOOM under the native interpreter and the wasm interpreter in node, an untimed
# warm-up pass and K timed passes each, then the browser loads of the converted chibicc and of the
# probe, cold and warm. Meant to run alone, as the box's exclusive job; everything it needs is built
# and converted before it:
#   PP7_OUT         required: a new folder, the run's record (environment.txt, every lane's log,
#                   loads.json); a folder that already holds an environment.txt is refused
#   PP7_INTERP      the translator page's interpreter, web/translator/interp/build_interp.sh's out/
#   PP7_CHIBICC     the converted chibicc (perf/pp_speed_prepare.sh)
#   PP7_PLAYWRIGHT  a node_modules folder holding playwright; PLAYWRIGHT_BROWSERS_PATH its chromium
#   PP7_NODE        node with wasm memory64 and exnref (emscripten 5.0.7's node 24; default: node on PATH)
#   PP7_HEAVY_LABEL the --label heavy runs this job under: its line of /var/log/heavy-exclusive.log
#                   goes into environment.txt; unset, environment.txt holds a line to paste
#                   heavy's stderr line into
#   PP7_PASSES (9), PP7_LOADS (5); C2DAS_TIMING_CORE pins the native and node lanes
# usage: perf/pp_speed_exclusive.sh, from anywhere; prints the tables, exit 1 when a lane fails.
set -euo pipefail
repo_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo_root"
die() { echo "pp_speed_exclusive: $*" >&2; exit 1; }
# shellcheck source=/dev/null
. suites/fetch_common.sh

# every refusal comes before the first timed step
out="${PP7_OUT:-}"
interp="${PP7_INTERP:-}"
chibicc="${PP7_CHIBICC:-}"
playwright="${PP7_PLAYWRIGHT:-}"
node="${PP7_NODE:-node}"
passes="${PP7_PASSES:-9}"
loads="${PP7_LOADS:-5}"
[ -n "$out" ] || die "PP7_OUT is required: the folder the run's record lands in"
[ ! -e "$out/environment.txt" ] || die "$out already holds a run's record"
[ -f "$interp/daslang_static.wasm" ] && [ -f "$interp/daslang_static.js" ] && [ -f "$interp/interp.json" ] \
    || die "PP7_INTERP names no daslang_static.{js,wasm} with interp.json (web/translator/interp/build_interp.sh)"
[ -f "$chibicc/main.das" ] || die "PP7_CHIBICC names no converted chibicc main.das"
[ -f "$playwright/playwright/package.json" ] || die "PP7_PLAYWRIGHT names no node_modules with playwright"
[ -n "${PLAYWRIGHT_BROWSERS_PATH:-}" ] || die "PLAYWRIGHT_BROWSERS_PATH is not set: playwright's chromium"
[ -f fetch/dasFlex/.das_module ] || die "fetch/dasFlex is missing (scripts/fetch_dasflex.sh): das would drop its -load_module"
[ -d chibicc/fetch/chibicc/include ] || die "chibicc/fetch/chibicc is missing (chibicc/fetch.sh)"
pin=$(sed -n 's/^daScript commit: \([0-9a-f]\{40\}\).*/\1/p' VERSIONS.md)
interp_pin=$(sed -n 's/.*"daslang": "\([0-9a-f]*\)".*/\1/p' "$interp/interp.json")
[ -n "$pin" ] && [ "$interp_pin" = "${pin:0:10}" ] || die "the interpreter in $interp is daScript ${interp_pin:-?}, VERSIONS.md pins ${pin:0:10}"
doom_pin=$(pin_of puredoom)
doom=doom/fetch/PureDOOM
[ -d "$doom/src/DOOM" ] && [ "$(git -C "$doom" rev-parse HEAD 2>/dev/null)" = "$doom_pin" ] \
    || die "$doom is not at VERSIONS.md's puredoom pin $doom_pin (doom/fetch.sh)"
for patch in doom/patches/*.patch; do
    git -C "$doom" apply --reverse --check "$repo_root/$patch" 2>/dev/null || die "$doom lacks $patch (doom/fetch.sh)"
done
# a module of one 64-bit memory, then a function catching into an exnref: what daslang_static needs
"$node" -e 'new WebAssembly.Module(new Uint8Array([0, 97, 115, 109, 1, 0, 0, 0, 5, 3, 1, 4, 1]))' 2>/dev/null || die "$node has no wasm memory64: give PP7_NODE"
"$node" -e 'new WebAssembly.Module(new Uint8Array([0, 97, 115, 109, 1, 0, 0, 0, 1, 4, 1, 96, 0, 0, 3, 2, 1, 0, 10, 16, 1, 14, 0, 2, 105, 31, 64, 1, 3, 0, 11, 208, 105, 11, 26, 11]))' 2>/dev/null \
    || die "$node has no wasm exnref: give PP7_NODE"
browser=$("$node" perf/pp_speed_browser.js --playwright "$playwright" --check) || die "playwright's Chromium is refused"
unset PATH_TO_LIBCLANG
# shellcheck source=/dev/null
. scripts/env.sh
# the lanes start as perf_lanes.das's `timed` starts a sample: the pin, then the guard
mapfile -t start < <(das perf/pp_speed_pin.das | sed -n '/^pp_speed_pin:$/,$p')
[ "${#start[@]}" -ge 2 ] || die "perf/pp_speed_pin.das printed no start"
core="${start[1]}"
timed=("${start[@]:2}")
mkdir -p "$out"
out="$(cd "$out" && pwd)"

# the run's environment, written before the first lane
sha() { sha256sum "$1" | cut -d' ' -f1; }
tree_state() { local s; s=$(git -C "$1" rev-parse HEAD); [ -z "$(git -C "$1" status --porcelain)" ] || s="$s (dirty)"; echo "$s"; }
cp "$interp/interp.json" "$out/interp.json"
{
    echo "c2das-re: $(tree_state .)"
    echo "daScript of the native lane: $(tree_state "$DASLANG_ROOT") at $DASLANG_ROOT"
    echo "daScript pin (VERSIONS.md): $pin"
    echo "interp.json: $(cat "$interp/interp.json")"
    echo "PureDOOM: $(git -C "$doom" rev-parse HEAD) (VERSIONS.md pin $doom_pin, doom/patches applied)"
    echo "dasFlex: $(git -C fetch/dasFlex rev-parse HEAD)"
    echo "sha256 $DASLANG: $(sha "$DASLANG")"
    echo "sha256 daslang_static.js: $(sha "$interp/daslang_static.js")"
    echo "sha256 daslang_static.wasm: $(sha "$interp/daslang_static.wasm")"
    echo "node: $node $("$node" --version)"
    echo "browser: $browser"
    echo "cpu: $(sed -n 's/^model name[[:space:]]*: //p' /proc/cpuinfo | head -1)"
    echo "kernel: $(uname -a)"
    echo "affinity: $(taskset -p $$)"
    echo "start of the native and node lanes (perf_lanes.das timed), pinned core $core: ${timed[*]}"
    env | grep -E '^(PP7_|C2DAS_TIMING_CORE=|PLAYWRIGHT_BROWSERS_PATH=)' | sort | sed 's/^/setting: /'
    heavy_line="<paste the stderr line of heavy here: machine quiet or NOT quiet>"
    if [ -n "${PP7_HEAVY_LABEL:-}" ] && [ -r /var/log/heavy-exclusive.log ]; then
        found=$(grep -F " exclusive $PP7_HEAVY_LABEL busy=" /var/log/heavy-exclusive.log | tail -1 || true)
        [ -z "$found" ] || heavy_line="$found (/var/log/heavy-exclusive.log)"
    fi
    echo "heavy: $heavy_line"
} > "$out/environment.txt"
grep -q '^heavy: <paste' "$out/environment.txt" && echo "pp_speed_exclusive: paste the stderr line of heavy into the heavy: line of $out/environment.txt" >&2

# the lines of a lane's log the tables are made of: the probe's table and the startup timeline
tables() {
    grep -E '^(pp_speed:|\||k tokens/s|MB/s|startup:|wasm-node load:)|^	(arguments|builtin modules|module scan|initialize|compile|simulate|run|teardown|shutdown) |^total compile took .*pp_speed\.das' "$1" || true
}

echo "== native interpreter, a warm-up and $passes passes"
"${timed[@]}" "$DASLANG" -load_module "$C2DAS_ROOT/dasCRuntime" -load_module "$C2DAS_ROOT/c_runtime" -load_module "$C2DAS_ROOT/fetch/dasFlex" \
    -log-compile-time perf/pp_speed.das -- --passes "$passes" --host native --pinned-core "$core" > "$out/native.log" 2>&1 \
    || { tail -20 "$out/native.log"; die "the native lane failed"; }
tables "$out/native.log" | tee "$out/native.tables"

echo
echo "== wasm interpreter under node ($("$node" --version)), a warm-up and $passes passes"
"${timed[@]}" "$node" perf/pp_speed_node.js "$interp" "$repo_root" --passes "$passes" --pinned-core "$core" > "$out/wasm_node.log" 2>&1 \
    || { tail -20 "$out/wasm_node.log"; die "the wasm lane failed"; }
tables "$out/wasm_node.log" | tee "$out/wasm_node.tables"

echo
echo "== headless browser, unpinned, $loads cold and $loads warm loads a program"
TMPDIR="$out" "$node" perf/pp_speed_browser.js --interp "$interp" --root "$repo_root" --playwright "$playwright" \
    --chibicc "$chibicc" --loads "$loads" --passes 1 --out "$out/loads.json" > "$out/browser.log" 2>&1 \
    || { tail -20 "$out/browser.log"; die "the browser lane failed"; }
das perf/pp_speed_loads.das -- "$out/loads.json" | tee "$out/loads.tables"
echo
echo "pp_speed_exclusive: the record in $out"
