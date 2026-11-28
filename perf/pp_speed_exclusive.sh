#!/usr/bin/env bash
# PP.7's quotable numbers in one go (perf/ARCHITECTURE_PP_SPEED.md section 6): the
# preprocessor over PureDOOM under the native interpreter and the wasm interpreter in node, K passes
# each, then the browser loads of the converted chibicc and of the probe, cold and warm. Meant to run
# alone, as the box's exclusive job; everything it needs is built and converted before it:
#   PP7_INTERP      the translator page's interpreter, web/translator/interp/build_interp.sh's out/
#   PP7_CHIBICC     the converted chibicc (converter/main.das --program over chibicc/sources.das's units)
#   PP7_PLAYWRIGHT  a node_modules folder holding playwright; PLAYWRIGHT_BROWSERS_PATH its chromium
#   PP7_NODE        node with wasm memory64 (emscripten 5.0.7's node 24; default: node on PATH)
#   PP7_OUT         the folder the raw logs and loads.json land in (default: a fresh temp folder)
#   PP7_PASSES (9), PP7_LOADS (5)
# usage: perf/pp_speed_exclusive.sh, from anywhere; prints the tables, exit 1 when a lane fails.
set -euo pipefail
repo_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo_root"
die() { echo "pp_speed_exclusive: $*" >&2; exit 1; }

# every refusal comes before the first timed step
interp="${PP7_INTERP:-}"
chibicc="${PP7_CHIBICC:-}"
playwright="${PP7_PLAYWRIGHT:-}"
node="${PP7_NODE:-node}"
passes="${PP7_PASSES:-9}"
loads="${PP7_LOADS:-5}"
[ -f "$interp/daslang_static.wasm" ] && [ -f "$interp/daslang_static.js" ] || die "PP7_INTERP names no daslang_static.{js,wasm} (web/translator/interp/build_interp.sh)"
[ -f "$chibicc/main.das" ] || die "PP7_CHIBICC names no converted chibicc main.das"
[ -d "$playwright/playwright" ] || die "PP7_PLAYWRIGHT names no node_modules with playwright"
[ -n "${PLAYWRIGHT_BROWSERS_PATH:-}" ] || die "PLAYWRIGHT_BROWSERS_PATH is not set: playwright's chromium"
[ -d doom/fetch/PureDOOM/src/DOOM ] || die "doom/fetch/PureDOOM is missing (doom/fetch.sh)"
[ -d chibicc/fetch/chibicc/include ] || die "chibicc/fetch/chibicc is missing (chibicc/fetch.sh)"
# a module of one 64-bit memory: what daslang_static's memory64 build needs
"$node" -e 'new WebAssembly.Module(new Uint8Array([0, 97, 115, 109, 1, 0, 0, 0, 5, 3, 1, 4, 1]))' 2>/dev/null || die "$node has no wasm memory64: give PP7_NODE"
unset PATH_TO_LIBCLANG
# shellcheck source=/dev/null
. scripts/env.sh
out="${PP7_OUT:-$(mktemp -d)}"
mkdir -p "$out"

# the lines of a lane's log the tables are made of: the probe's table and the startup timeline
tables() {
    grep -E '^(pp_speed:|\||k tokens/s|MB/s|startup:|wasm-node load:)|^	(builtin modules|module scan|compile|simulate|run) |^total compile took .*pp_speed\.das' "$1" || true
}

echo "== native interpreter, $passes passes"
das -log-compile-time perf/pp_speed.das -- --passes "$passes" --host native > "$out/native.log" 2>&1 || { tail -20 "$out/native.log"; die "the native lane failed"; }
tables "$out/native.log"

echo
echo "== wasm interpreter under node ($("$node" --version)), $passes passes"
"$node" perf/pp_speed_node.js "$interp" "$repo_root" --passes "$passes" > "$out/wasm_node.log" 2>&1 || { tail -20 "$out/wasm_node.log"; die "the wasm lane failed"; }
tables "$out/wasm_node.log"

echo
echo "== headless browser, $loads cold and $loads warm loads a program"
TMPDIR="$out" "$node" perf/pp_speed_browser.js --interp "$interp" --root "$repo_root" --playwright "$playwright" \
    --chibicc "$chibicc" --loads "$loads" --passes 1 --out "$out/loads.json" > "$out/browser.log" 2>&1 \
    || { tail -20 "$out/browser.log"; die "the browser lane failed"; }
das perf/pp_speed_loads.das -- "$out/loads.json"
echo
echo "pp_speed_exclusive: raw logs in $out"
