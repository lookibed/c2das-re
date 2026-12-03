#!/usr/bin/env bash
# Fetch the two Unicode Character Database files the `unicode:` line of VERSIONS.md pins into
# fetch/unicode/<version>/ (gitignored), the input of the named-UCN table generator
# (`das compare/pp/run.das -- --ucn-names`): each file is downloaded unless present and checked
# against its sha256 in VERSIONS.md - a download before it takes the file's name, so one of another
# hash is removed, never kept. Idempotent; a hash mismatch stops it.
set -euo pipefail
repo_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
line=$(grep -m1 '^unicode: ' "$repo_root/VERSIONS.md" || true)
[ -n "$line" ] || { echo "fetch: VERSIONS.md names no unicode pin" >&2; exit 1; }
version=$(printf '%s\n' "$line" | sed -n 's/^unicode: \([0-9][0-9.]*\).*/\1/p')
[ -n "$version" ] || { echo "fetch: the unicode line of VERSIONS.md names no version" >&2; exit 1; }
# the `unicode:` line names each file as `<url> (sha256 <hash>)`
pairs=$(printf '%s\n' "$line" | grep -o "https://www\.unicode\.org/Public/$version/ucd/[A-Za-z]*\.txt (sha256 [0-9a-f]\{64\})" || true)
[ "$(printf '%s\n' "$pairs" | grep -c .)" = 2 ] || { echo "fetch: the unicode line of VERSIONS.md names two files of Public/$version/ucd/, each \`<url> (sha256 <hash>)\`" >&2; exit 1; }
dest="$repo_root/fetch/unicode/$version"
mkdir -p "$dest"
# 0 when `file` has the sha256 `want`, else 1 with the mismatch on stderr
pinned() {
    local have
    have=$(sha256sum "$1" | cut -d' ' -f1)
    [ "$have" = "$2" ] || { echo "fetch: $1 has sha256 $have, VERSIONS.md pins $2" >&2; return 1; }
}
while read -r url _ hash; do
    hash="${hash%)}"
    file="$dest/$(basename "$url")"
    if [ ! -f "$file" ]; then
        curl -fsSL -o "$file.part" "$url"
        pinned "$file.part" "$hash" || { rm -f -- "${file:?}.part"; exit 1; }
        mv "$file.part" "$file"
        echo "fetch: $(basename "$url") of Unicode $version"
    fi
    pinned "$file" "$hash" || exit 1
done <<< "$pairs"
