#!/usr/bin/env bash
# Build the translator page's interpreter (web/ARCHITECTURE.md section 9): daScript's playground
# interpreter daslang_static at VERSIONS.md's pin, as daScript's web build makes it, memory64 and
# threaded, with this tree's crt linked in as an in-tree module. A one-time build; the site build takes
# its outputs with --interp.
# usage: web/translator/interp/build_interp.sh <work dir> [--emsdk <dir>] [--daScript-from <repo>] [--deps <dir>] [--jobs N]
#   <work dir>/emsdk (5.0.7) and <work dir>/daScript (the pin) are fetched from the network when missing;
#   the outputs land in <work dir>/out: daslang_static.js, daslang_static.wasm and interp.json naming
#   the commits. Local sources instead of the network, each only read:
#   --emsdk          an emsdk folder with emscripten 5.0.7 installed, sourced only (no install or
#                    activate); the emscripten config and cache are made in <work dir>
#   --daScript-from  a git repository whose HEAD is the pin, cloned into <work dir>/daScript by a
#                    local `git clone`; a host whose git asks a reason for a clone takes it from the
#                    environment the caller sets (SPACE_REASON on the build box)
#   --deps           the sources of the build's five downloads, copied into <work dir>/deps:
#                    miniaudio/, freetype/, md4c/ and imgui/ (the configure's, modules/dasAudio and
#                    dasImgui name them) and meshoptimizer/<commit>.tar.gz (dasMeshOptimizer's, at build)
#   --jobs           parallel build jobs (default: ninja's)
set -euo pipefail
repo_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../.." && pwd)"
die() { echo "build_interp: $*" >&2; exit 1; }
usage() { sed -n '2,18p' "$0" >&2; exit 2; }

work="" emsdk="" from="" deps="" jobs=""
while [ $# -gt 0 ]; do
    case "$1" in
        --emsdk|--daScript-from|--deps|--jobs) [ $# -ge 2 ] || usage ;;&
        --emsdk) emsdk="$2"; shift 2 ;;
        --daScript-from) from="$2"; shift 2 ;;
        --deps) deps="$2"; shift 2 ;;
        --jobs) jobs="$2"; shift 2 ;;
        -*) usage ;;
        *) [ -z "$work" ] || usage; work="$1"; shift ;;
    esac
done
[ -n "$work" ] || usage

# every refusal comes before the first write
pin=$(sed -n 's/^daScript commit: \([0-9a-f]\{40\}\).*/\1/p' "$repo_root/VERSIONS.md")
[ -n "$pin" ] || die "VERSIONS.md names no daScript commit"
case "$jobs" in ''|*[!0-9]*|0) [ -z "$jobs" ] || die "--jobs takes a positive number, not $jobs" ;; esac
if [ -n "$emsdk" ]; then
    emsdk="$(cd "$emsdk" 2>/dev/null && pwd)" || die "--emsdk names no folder"
    [ -f "$emsdk/emsdk_env.sh" ] || die "$emsdk holds no emsdk_env.sh: not an emsdk folder"
    [ "$(cat "$emsdk/upstream/emscripten/emscripten-version.txt" 2>/dev/null)" = '"5.0.7"' ] \
        || die "$emsdk has no emscripten 5.0.7 installed"
    node=$(ls -d "$emsdk"/node/*/bin/node 2>/dev/null | head -1)
    [ -n "$node" ] || die "$emsdk has no node installed"
fi
if [ -n "$from" ]; then
    [ "$(git -C "$from" rev-parse HEAD 2>/dev/null)" = "$pin" ] || die "--daScript-from $from is not at the pin $pin"
fi
if [ -n "$deps" ]; then
    deps="$(cd "$deps" 2>/dev/null && pwd)" || die "--deps names no folder"
    for d in miniaudio freetype md4c imgui; do
        [ -n "$(ls -A "$deps/$d" 2>/dev/null)" ] || die "--deps $deps holds no $d/"
    done
    compgen -G "$deps/meshoptimizer/*.tar.gz" >/dev/null || die "--deps $deps holds no meshoptimizer/*.tar.gz"
fi
if [ -d "$work/daScript" ]; then
    # a re-run builds in the checkout it finds, which must be the pin with nothing changed
    [ "$(git -C "$work/daScript" rev-parse HEAD 2>/dev/null)" = "$pin" ] || die "$work/daScript is not at the pin $pin"
    [ -z "$(git -C "$work/daScript" status --porcelain --untracked-files=no)" ] || die "$work/daScript has changes"
    ! git -C "$work/daScript" submodule status --recursive | grep -q '^[-+U]' || die "$work/daScript's submodules are not at their commits"
fi
[ -z "$(git -C "$repo_root" status --porcelain -- dasCRuntime web/translator/interp VERSIONS.md)" ] \
    || die "dasCRuntime/, web/translator/interp/ or VERSIONS.md has changes: interp.json names a commit"
crt=$(git -C "$repo_root" rev-parse --short=10 HEAD)

mkdir -p "$work"
work="$(cd "$work" && pwd)"
cd "$work"
if [ -n "$emsdk" ]; then
    . "$emsdk/emsdk_env.sh" >/dev/null 2>&1
    # emsdk's own .emscripten resolves its paths from its folder; this one names them, and the cache
    # (seeded from emsdk's) is written here, never in the emsdk folder
    printf "NODE_JS = '%s'\nLLVM_ROOT = '%s'\nBINARYEN_ROOT = '%s'\nEMSCRIPTEN_ROOT = '%s'\n" "$node" \
        "$emsdk/upstream/bin" "$emsdk/upstream" "$emsdk/upstream/emscripten" > emscripten_config
    [ -d em_cache ] || [ ! -d "$emsdk/upstream/emscripten/cache" ] || cp -a "$emsdk/upstream/emscripten/cache" em_cache
    mkdir -p tmp
    export EM_CONFIG="$work/emscripten_config" EM_CACHE="$work/em_cache" TMPDIR="$work/tmp"
else
    [ -d emsdk ] || { rm -rf emsdk.tmp && git clone -q https://github.com/emscripten-core/emsdk.git emsdk.tmp && mv emsdk.tmp emsdk; }
    (cd emsdk && ./emsdk install 5.0.7 >/dev/null && ./emsdk activate 5.0.7 >/dev/null)
    . emsdk/emsdk_env.sh >/dev/null 2>&1
fi
if [ ! -d daScript ]; then
    # cloned aside and moved in whole: an interrupted clone leaves no daScript/ to mistake for the pin
    rm -rf daScript.tmp
    if [ -n "$from" ]; then
        git clone -q --no-hardlinks --no-checkout "$from" daScript.tmp
        git -C daScript.tmp checkout -q --detach "$pin"
    else
        git init -q daScript.tmp
        git -C daScript.tmp remote add origin https://github.com/GaijinEntertainment/daScript.git
        git -C daScript.tmp fetch -q --depth 1 origin "$pin"
        git -C daScript.tmp checkout -q FETCH_HEAD
        git -C daScript.tmp submodule update -q --init --recursive --depth 1
    fi
    mv daScript.tmp daScript
fi
rm -rf daScript/modules/dasCRuntime && mkdir -p daScript/modules/dasCRuntime
cp -r "$repo_root/dasCRuntime/src" daScript/modules/dasCRuntime/
cp "$repo_root/web/translator/interp/crt_module.cmake" daScript/modules/dasCRuntime/CMakeLists.txt
fetched=()
if [ -n "$deps" ]; then
    # copies: the configure patches miniaudio in place; imgui's FetchContent folder is dasImgui's own (ignored by git)
    [ -d deps ] || { rm -rf deps.tmp && mkdir deps.tmp && cp -a "$deps"/{miniaudio,freetype,md4c,imgui,meshoptimizer} deps.tmp/ && mv deps.tmp deps; }
    [ -d daScript/modules/dasImgui/imgui ] || cp -a deps/imgui daScript/modules/dasImgui/imgui
    fetched=("-DFETCHCONTENT_SOURCE_DIR_MINIAUDIO=$work/deps/miniaudio" "-DFETCHCONTENT_SOURCE_DIR_FREETYPE_SRC=$work/deps/freetype"
        "-DFETCHCONTENT_SOURCE_DIR_MD4C_SRC=$work/deps/md4c" "-DFETCHCONTENT_SOURCE_DIR_IMGUI_SRC=$work/daScript/modules/dasImgui/imgui")
fi
# daScript's web/build_site_wasm.cmake configures web/build64 so; no host daslang: nothing cross-compiles here
emcmake cmake -S daScript/web -B daScript/web/build64 -G Ninja -DCMAKE_BUILD_TYPE=Release \
    "-DDAS_WEB_OUTPUT_DIR=$work/daScript/web/output64" -DDAS_WASM_MEMORY64=ON -DDAS_WASM_PTHREADS=ON \
    -DCMAKE_CXX_FLAGS=-sMEMORY64=1 -DCMAKE_C_FLAGS=-sMEMORY64=1 -DDAS_HOST_DASLANG_OVERRIDE=/bin/true "${fetched[@]}" >/dev/null
# the download step of an ExternalProject skips a tarball already in place with the declared hash;
# copied over: a failed download leaves an empty file there
[ -z "$deps" ] || { mkdir -p daScript/web/build64/daslang_src/meshoptimizer/src && cp deps/meshoptimizer/*.tar.gz daScript/web/build64/daslang_src/meshoptimizer/src/; }
ninja -C daScript/web/build64 ${jobs:+-j "$jobs"} daslang_static
mkdir -p out
cp daScript/web/output64/daslang_static.js daScript/web/output64/daslang_static.wasm out/
printf '{"daslang": "%s", "crt": "%s", "emscripten": "5.0.7"}\n' "${pin:0:10}" "$crt" > out/interp.json
echo "build_interp: $work/out (daScript ${pin:0:10}, crt of c2das-re $crt)"
