#!/usr/bin/env bash
# The converted chibicc PP.7's browser lane loads (perf/ARCHITECTURE_PP_SPEED.md section 6),
# made before the timed run as a normal job: chibicc's fetched units converted under its sidecar, with
# the four headers the own set lacks given as stand-ins (<glob.h>, <libgen.h>, <sys/wait.h> empty, since
# the port's patch removed every call they declared; <stdnoreturn.h> its one macro).
# usage: perf/pp_speed_prepare.sh <out folder>; the conversion lands in <out folder>/chibicc
set -euo pipefail
repo_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
die() { echo "pp_speed_prepare: $*" >&2; exit 1; }
[ $# = 1 ] || { sed -n '2,7p' "$0" >&2; exit 2; }
cd "$repo_root"
[ -f chibicc/fetch/chibicc/main.c ] || die "chibicc/fetch/chibicc is missing (chibicc/fetch.sh)"
mkdir -p "$1"
out="$(cd "$1" && pwd)"
mkdir -p "$out/stubs/sys"
: > "$out/stubs/glob.h"
: > "$out/stubs/libgen.h"
: > "$out/stubs/sys/wait.h"
echo '#define noreturn _Noreturn' > "$out/stubs/stdnoreturn.h"
printf '{\n "jit_whole_program": true,\n "include_dirs": ["%s"]\n}\n' "$out/stubs" > "$out/chibicc.c2das"
# the units in link order, read from the one list chibicc/sources.das keeps
units=$(sed -n 's/^let UNITS <- \[\(.*\)\]$/\1/p' chibicc/sources.das | tr -d '",')
[ -n "$units" ] || die "chibicc/sources.das lists no UNITS"
tus=""
for unit in $units; do
    tus="$tus${tus:+, }\"$repo_root/chibicc/fetch/chibicc/$unit.c\""
done
printf '{\n "tus": [%s],\n "entry": "main"\n}\n' "$tus" > "$out/chibicc.program.json"
unset PATH_TO_LIBCLANG
# shellcheck source=/dev/null
. scripts/env.sh
das converter/main.das -- --program "$out/chibicc.program.json" --out "$out/chibicc" --target linux --sidecar "$out/chibicc.c2das"
echo "pp_speed_prepare: $out/chibicc ($(cat "$out"/chibicc/*.das "$out"/chibicc/*.das.inc | wc -l) das lines)"
