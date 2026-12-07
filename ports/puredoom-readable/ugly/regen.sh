#!/usr/bin/env bash
# Regenerates the files of puredoom-readable's ugly/doom/ by its recipe (ports/ARCHITECTURE_PUREDOOM.md
# section 3.2): the converter of the commit c2das-re.commit names, archived into <work>/tree with
# compile.patch and file-names.patch applied, converts PureDOOM at that commit's pin with that
# commit's doom/patches, the sources read from the git objects of doom/fetch/PureDOOM (made by
# doom/fetch.sh, never written here); the output goes to <out>, then held to doom.sha256 by
# ports/build_import.das --verify-ugly. Run from anywhere in a c2das-re checkout whose
# dasCRuntime/_build holds the built crt module:
#   ports/puredoom-readable/ugly/regen.sh <work> <out>
# <work> and <out> are new or empty folders; <work> may be deleted afterwards.
set -euo pipefail
usage() { echo "usage: regen.sh <work> <out> (both new or empty folders)" >&2; exit 2; }
[ $# = 2 ] && [ -n "$1" ] && [ -n "$2" ] || usage
for d in "$1" "$2"; do
    if [ -e "$d" ] && { [ ! -d "$d" ] || [ -n "$(ls -A "$d")" ]; }; then
        echo "regen: $d is not a new or empty folder" >&2
        exit 2
    fi
done
here="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
root="$(cd -- "$here/../../.." && pwd)"
mkdir -p "$1" "$2"
work="$(cd -- "$1" && pwd)"
out="$(cd -- "$2" && pwd)"
cd "$root"
source scripts/env.sh >/dev/null
fetch="$root/doom/fetch/PureDOOM"
[ -d "$fetch/.git" ] || { echo "regen: no $fetch checkout; run doom/fetch.sh first" >&2; exit 1; }
commit=$(cut -d' ' -f1 "$here/c2das-re.commit")
tree="$work/tree"
mkdir -p "$tree"
git archive "$commit" | tar -x -C "$tree"
for p in compile.patch file-names.patch; do
    patch -s -p1 -d "$tree" < "$here/$p"
done
pin=$(sed -n 's/^puredoom: *\([0-9a-f]*\).*/\1/p' "$tree/VERSIONS.md" | head -1)
[ -n "$pin" ] || { echo "regen: $commit's VERSIONS.md names no puredoom pin" >&2; exit 1; }
# the old harness converts doom/fetch/PureDOOM/src/DOOM: a link to its own work folder, where the
# pin's sources take that commit's patches
mkdir -p "$tree/doom/work/src" "$tree/doom/fetch/PureDOOM/src"
git -C "$fetch" archive "$pin" src/DOOM | tar -x --strip-components=2 -C "$tree/doom/work/src"
for p in "$tree"/doom/patches/*.patch; do
    patch -s -p3 -d "$tree/doom/work/src" < "$p"
done
ln -s ../../../work/src "$tree/doom/fetch/PureDOOM/src/DOOM"
log="$work/convert.log"
# the run also exits 1 when units converted alone do not link; the program's line is the verdict
(cd "$tree" && "$DASLANG" -load_module "$root/dasCRuntime" -load_module "$tree/c_runtime" doom/run.das -- --convert --layout source) > "$log" 2>&1 < /dev/null || true
grep -q 'doom: program (source): .* partition lines' "$log" || { echo "regen: the program did not convert; $log holds the log" >&2; exit 1; }
(cd "$tree/doom/work/source" && find . -type f ! -name '*.cir.json' ! -name program.modules.txt -print0 | xargs -0 cp --parents -t "$out")
"$DASLANG" -load_module "$root/dasCRuntime" -load_module "$root/c_runtime" ports/build_import.das -- --verify-ugly "$out"
