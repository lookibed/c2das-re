#!/usr/bin/env bash
# Fetch dasBison, the LALR(1) parser generator, at the commit the `dasBison:` line of VERSIONS.md
# pins into fetch/dasBison/ (gitignored); `das` of scripts/env.sh loads it as a module folder beside
# fetch/dasFlex, the one dasFlex its parser runtime requires. The pin may sit on a branch other than
# the default one: a commit the clone lacks is fetched from every origin branch, then by its sha.
# Idempotent: a clean checkout at the pin is left alone, a clean checkout at another commit moves
# to the pin, and a checkout with local changes is refused, never overwritten.
set -euo pipefail
repo_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
. "$repo_root/suites/fetch_common.sh"
pin=$(pin_of dasBison)
[ -n "$pin" ] || { echo "fetch: VERSIONS.md names no dasBison pin" >&2; exit 1; }
dest="$repo_root/fetch/dasBison"
if [ ! -d "$dest/.git" ]; then
    mkdir -p "$repo_root/fetch"
    git clone -q https://github.com/lookibed/dasBison "$dest"
fi
if [ -n "$(git -C "$dest" status --porcelain)" ]; then
    echo "fetch: $dest has local changes; refusing it as the pin $pin" >&2
    exit 1
fi
case "$(git -C "$dest" rev-parse HEAD)" in "$pin"*) exit 0 ;; esac
git -C "$dest" cat-file -e "$pin^{commit}" 2>/dev/null || git -C "$dest" fetch -q origin
git -C "$dest" cat-file -e "$pin^{commit}" 2>/dev/null || git -C "$dest" fetch -q origin "$pin" || true
git -C "$dest" checkout -q "$pin"
case "$(git -C "$dest" rev-parse HEAD)" in "$pin"*) echo "fetch: dasBison at $pin" ;; *) echo "fetch: $dest is not at $pin" >&2; exit 1 ;; esac
