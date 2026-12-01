#!/usr/bin/env bash
# Fetch the preprocessor corpora of the token oracle's full arm (compare/pp/ARCHITECTURE_TOKEN_ORACLE.md#pp6)
# into compare/pp/fetch/ (gitignored), each at the commit VERSIONS.md pins: mcpp's test-t, tcc's
# tests/pp, gcc's gcc.dg/cpp and c-c++-common/cpp (a blob-less sparse clone at the gcc-torture
# pin), the sqlite amalgamation (its hash checked) and the five macro libraries the
# compare/pp/corpus/macrolibs.txt units include. Idempotent: a clean checkout already at its pin is
# left alone, one with local changes refused; the sqlite tree is kept while its marker names the
# pinned hash. PP_CORPUS_VERSIONS names another file to read every pin from, gcc's tag included.
set -euo pipefail
here="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(cd -- "$here/../.." && pwd)"
. "$repo_root/suites/fetch_common.sh"
versions="${PP_CORPUS_VERSIONS:-$repo_root/VERSIONS.md}"
# the 40-hex commit `versions` pins `name` at; any other answer ends the script. Every pin is read
# into a variable before any folder is touched: an `exit` inside a command's "$(...)" argument ends
# only that substitution, so a missing pin would reach a clone with an empty commit
pin() {
    local p
    p=$(sed -n "s/^$1: *\([0-9a-f]*\).*/\1/p" "$versions" | head -1)
    [[ "$p" =~ ^[0-9a-f]{40}$ ]] || { echo "fetch: $versions: the $1 pin '$p' is not a 40-hex commit" >&2; exit 1; }
    echo "$p"
}
mcpp_pin=$(pin pp-mcpp)
tcc_pin=$(pin pp-tcc)
map_pin=$(pin pp-map-macro)
boost_pin=$(pin pp-boost-preprocessor)
cloak_pin=$(pin pp-cloak)
ml99_pin=$(pin pp-metalang99)
p99_pin=$(pin pp-p99)
gcc_pin=$(pin gcc-torture)
gcc_tag=$(sed -n 's/^gcc-torture: *[0-9a-f]* *(gcc-mirror\/gcc \([^,]*\),.*/\1/p' "$versions" | head -1)
[ -n "$gcc_tag" ] || { echo "fetch: $versions names no gcc-torture tag" >&2; exit 1; }
sqlite_line=$(grep -m1 '^pp-sqlite: ' "$versions" || true)
sqlite_url=$(echo "$sqlite_line" | grep -o 'https://[^ )]*\.zip' | head -1 || true)
sqlite_sha=$(echo "$sqlite_line" | grep -o 'sha256 [0-9a-f]*' | cut -d' ' -f2 || true)
[ -n "$sqlite_url" ] && [[ "$sqlite_sha" =~ ^[0-9a-f]{64}$ ]] || { echo "fetch: $versions names no pp-sqlite url and 64-hex sha256" >&2; exit 1; }
dest="$here/fetch"
mkdir -p "$dest"
# refuse a checkout at its pin that holds local changes: a corpus edited in place is no pinned input
refuse_dirty() {
    local to="$1"
    [ -z "$(git -C "$to" status --porcelain)" ] || { echo "fetch: $to has local changes; remove it to fetch it again" >&2; exit 1; }
}
clone_at() {
    local url="$1" to="$2" commit="$3"
    if at_pin "$to" "$commit" "$to/.git"; then
        refuse_dirty "$to"
        return 0
    fi
    rm -rf "${to:?}"
    git clone -q "$url" "$to"
    git -C "$to" checkout -q "$commit"
    echo "fetch: $(basename "$to") at $commit"
}
clone_at https://github.com/museoa/mcpp.git "$dest/mcpp" "$mcpp_pin"
clone_at https://github.com/TinyCC/tinycc.git "$dest/tcc" "$tcc_pin"
clone_at https://github.com/swansontec/map-macro "$dest/macrolibs/map-macro" "$map_pin"
clone_at https://github.com/boostorg/preprocessor "$dest/macrolibs/preprocessor" "$boost_pin"
clone_at https://github.com/pfultz2/Cloak "$dest/macrolibs/Cloak" "$cloak_pin"
clone_at https://github.com/Hirrolot/metalang99 "$dest/macrolibs/metalang99" "$ml99_pin"
clone_at https://gitlab.inria.fr/gustedt/p99.git "$dest/macrolibs/p99" "$p99_pin"

if at_pin "$dest/gcc" "$gcc_pin" "$dest/gcc/gcc/testsuite/gcc.dg/cpp"; then
    refuse_dirty "$dest/gcc"
else
    rm -rf "${dest:?}/gcc"
    git clone -q --filter=blob:none --no-checkout --depth 1 --branch "$gcc_tag" https://github.com/gcc-mirror/gcc "$dest/gcc"
    git -C "$dest/gcc" sparse-checkout set --no-cone gcc/testsuite/gcc.dg/cpp gcc/testsuite/c-c++-common/cpp
    git -C "$dest/gcc" checkout -q
    [ "$(git -C "$dest/gcc" rev-parse HEAD)" = "$gcc_pin" ] || { echo "fetch: $gcc_tag is not at $gcc_pin" >&2; exit 1; }
    echo "fetch: gcc.dg/cpp at $gcc_pin"
fi

sqlite_dir="$dest/$(basename "$sqlite_url" .zip)"
# the marker holds the hash the zip was checked against, written after the tree is unpacked whole
sqlite_ok="$sqlite_dir/.sha256-ok"
if [ "$(cat "$sqlite_ok" 2>/dev/null)" != "$sqlite_sha" ]; then
    rm -rf -- "${sqlite_dir:?}"
    curl -fsSL "$sqlite_url" -o "$dest/sqlite.zip"
    echo "$sqlite_sha  $dest/sqlite.zip" | sha256sum -c --quiet
    (cd "$dest" && unzip -q -o sqlite.zip)
    rm -f -- "${dest:?}/sqlite.zip"
    echo "$sqlite_sha" > "$sqlite_ok"
    echo "fetch: $(basename "$sqlite_dir")"
fi
