#!/usr/bin/env bash
# Fetch Lua at the release VERSIONS.md pins, with the test suite of the same release, into
# lua/fetch/ (gitignored): each tarball is downloaded unless present, checked against its sha256
# in VERSIONS.md before it takes its name, and extracted into lua/fetch/<name>/. Idempotent; a hash
# mismatch stops it, leaving nothing of a mismatched download.
set -euo pipefail
here="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(cd -- "$here/.." && pwd)"
line=$(grep -m1 '^lua: ' "$repo_root/VERSIONS.md" || true)
[ -n "$line" ] || { echo "fetch: VERSIONS.md names no lua pin" >&2; exit 1; }
# the `lua:` line names each tarball as `<url> (sha256 <hash>)`
pairs=$(printf '%s\n' "$line" | grep -o 'https://[^ ]*\.tar\.gz (sha256 [0-9a-f]\{64\})' || true)
[ "$(printf '%s\n' "$pairs" | grep -c .)" = 2 ] || { echo "fetch: the lua line of VERSIONS.md names two tarballs, each \`<url> (sha256 <hash>)\`" >&2; exit 1; }
mkdir -p "$here/fetch"
# 0 when `file` has the sha256 `want`, else 1 with the mismatch on stderr
pinned() {
    local have
    have=$(sha256sum "$1" | cut -d' ' -f1)
    [ "$have" = "$2" ] || { echo "fetch: $1 has sha256 $have, VERSIONS.md pins $2" >&2; return 1; }
}
while read -r url _ hash; do
    hash="${hash%)}"
    tarball="$here/fetch/$(basename "$url")"
    name="$(basename "$url" .tar.gz)"
    if [ ! -f "$tarball" ]; then
        curl -fsSL -o "$tarball.part" "$url"
        pinned "$tarball.part" "$hash" || { rm -f -- "${tarball:?}.part"; exit 1; }
        mv "$tarball.part" "$tarball"
    fi
    pinned "$tarball" "$hash" || exit 1
    if [ ! -d "$here/fetch/$name" ]; then
        tar -xzf "$tarball" -C "$here/fetch"
        [ -d "$here/fetch/$name" ] || { echo "fetch: $tarball holds no $name/" >&2; exit 1; }
        echo "fetch: $name"
    fi
done <<< "$pairs"
