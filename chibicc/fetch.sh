#!/usr/bin/env bash
# Fetch chibicc at the commit the `chibicc:` line of VERSIONS.md pins into chibicc/fetch/chibicc/
# (gitignored), apply chibicc/patches/*.patch to it and build the native compiler
# chibicc/fetch/chibicc/chibicc from the patched sources at -O2, the oracle of the converted one,
# with the stamp chibicc/fetch/chibicc/chibicc.clang-version beside it naming the clang that built it.
# Idempotent: a checkout at the pin with the patches applied is left as it is.
set -euo pipefail
here="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(cd -- "$here/.." && pwd)"
source "$repo_root/suites/fetch_common.sh"

pin=$(pin_of chibicc)
[ -n "$pin" ] || { echo "fetch: VERSIONS.md names no chibicc pin" >&2; exit 1; }
tree="$here/fetch/chibicc"
if [ ! -d "$tree/.git" ] || [ "$(git -C "$tree" rev-parse HEAD)" != "$pin" ]; then
    rm -rf "${tree:?}"
    git clone -q https://github.com/rui314/chibicc "$tree"
    git -C "$tree" checkout -q "$pin"
    echo "fetch: chibicc $pin"
    changed=1
fi
for patch in "$here"/patches/*.patch; do
    if git -C "$tree" apply --reverse --check "$patch" 2>/dev/null; then
        continue
    fi
    git -C "$tree" apply "$patch" || { echo "fetch: $patch does not apply to $tree" >&2; exit 1; }
    echo "fetch: applied $(basename "$patch")"
    changed=1
done
# the oracle is a native reference: built by the pinned clang, the `clang --version:` line of VERSIONS.md
clang="${PATH_TO_LIBCLANG:?scripts/env.sh sets PATH_TO_LIBCLANG, whose bin/clang builds the oracle}/bin/clang"
want=$(sed -n 's/^clang --version: `\([^`]*\)`.*/\1/p' "$repo_root/VERSIONS.md")
got=$("$clang" --version 2>/dev/null | version_line || true)
[ -n "$want" ] && [ "$got" = "$want" ] || { echo "fetch: the native reference $clang is \`$got\`, VERSIONS.md pins \`$want\`: set PATH_TO_LIBCLANG to the pinned archive (. scripts/env.sh)" >&2; exit 1; }
# the stamp beside the oracle names the clang that built it (`version_line`); an oracle without the
# pinned line in its stamp is stale, removed with the stamp, so only a current oracle exists
stamp="$tree/chibicc.clang-version"
[ "$(cat "$stamp" 2>/dev/null || true)" = "$want" ] || rm -f "${tree:?}/chibicc" "${stamp:?}"
# it is compiled as the converter names the sources in `__FILE__`, by their paths under the
# program root (the tree), and with plain `char` unsigned, the converter's dialect
# built once per checkout and patch set: a fresh clone or a patch applied now rebuilds it
[ "${changed:-0}" = 0 ] && [ -x "$tree/chibicc" ] && exit 0
rm -f "${stamp:?}"
(cd "$tree" && "$clang" -std=c11 -O2 -fno-common -funsigned-char -w -fmacro-prefix-map=./= -o chibicc ./*.c)
printf '%s\n' "$got" >"$stamp"
