#!/usr/bin/env bash
# Build the wasm host the browser builds need (web/ARCHITECTURE.md section 2) into a new folder: a
# daScript checkout at VERSIONS.md's pin with its libc++ + C++-exceptions host daslang, the wasm64
# archives (web/output64/lib) and liblibDaScript.a + liblibUriParser.a, which the translator page links.
# usage: scripts/build_wasm_host.sh <folder> [--jobs N] [--emsdk <dir>]
#   <folder>  the new checkout; a folder that already holds one at the pin resumes it; never inside
#             this repository or a daScript checkout
#   --jobs    parallel compile jobs (default 6)
#   --emsdk   the emsdk folder holding emsdk_env.sh with emscripten 5.0.7 active (default $EMSDK)
#   WASM_HOST_MIN_FREE_GB  the free disk the folder's file system needs before the build (default 9:
#             the finished folder holds about 2 GB, the rest is headroom for the box)
# It downloads by itself, from the network:
#   - daScript, cloned from https://github.com/GaijinEntertainment/daScript (blobs on demand)
#   - daScript's CMake configure fetches: the LLVM prebuilt from daScript's GitHub releases
#     (modules/dasLLVM), glfw, meshoptimizer, libhv and miniaudio, at the versions the pin names
# Everything it writes stays in <folder>: the build folders, emscripten's cache (EM_CACHE) and the
# temporary files (TMPDIR). Needs clang-18 + libc++ (HOST_CC / HOST_CXX override), cmake and ninja.
set -euo pipefail
repo_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
WEB_SCRIPT=build_wasm_host
. "$repo_root/scripts/web_common.sh"

folder="" jobs=6 emsdk="${EMSDK:-}"
while [ $# -gt 0 ]; do
    case "$1" in
        --jobs) jobs="$2"; shift 2 ;;
        --emsdk) emsdk="$2"; shift 2 ;;
        -h|--help) sed -n '2,17p' "$0"; exit 0 ;;
        -*) sed -n '2,17p' "$0" >&2; exit 2 ;;
        *) [ -z "$folder" ] || die "one <folder> only: $folder and $1"; folder="$1"; shift ;;
    esac
done

# every refusal comes before the first write
[ -n "$folder" ] || die "<folder> is required: the new daScript checkout to build the wasm host in"
case "$jobs" in ''|*[!0-9]*|0) die "--jobs takes a positive number, not $jobs" ;; esac
folder="$(realpath -m -- "$folder")"
cd "$repo_root"
read_pin
case "$folder/" in "$repo_root"/*) die "$folder is inside this repository" ;; esac
# the nearest folder that exists above <folder>: its checkout, and the disk the build fills
above="$(dirname -- "$folder")"
while [ ! -d "$above" ]; do above="$(dirname -- "$above")"; done
top=$(git -C "$above" rev-parse --show-toplevel 2>/dev/null) || top=""
[ -z "$top" ] || [ ! -f "$top/include/daScript/daScript.h" ] || die "$folder is inside the daScript checkout $top"
if [ -d "$folder/.git" ]; then
    have=$(git -C "$folder" rev-parse HEAD 2>/dev/null) || have="no commit"
    [ "$have" = "$pin" ] || die "$folder holds a checkout at $have, VERSIONS.md pins $pin; give a new folder"
elif [ -d "$folder" ] && [ -n "$(ls -A "$folder")" ]; then
    die "$folder holds files and no daScript checkout; give a new folder"
fi
floor="${WASM_HOST_MIN_FREE_GB:-9}"
free=$(df -BG --output=avail "$above" | tail -1 | tr -dc 0-9)
[ "$free" -ge "$floor" ] || die "$above has $free GB free, the build needs $floor GB (WASM_HOST_MIN_FREE_GB)"
[ -n "$emsdk" ] || die "no emsdk: pass --emsdk <dir> or set EMSDK"
[ -f "$emsdk/emsdk_env.sh" ] || die "$emsdk holds no emsdk_env.sh: not an emsdk folder"
# shellcheck disable=SC1091
. "$emsdk/emsdk_env.sh" >/dev/null 2>&1
check_emcc
host_cc="${HOST_CC:-clang-18}" host_cxx="${HOST_CXX:-clang++-18}"
command -v "$host_cxx" >/dev/null || die "$host_cxx is not on PATH (HOST_CXX names the host's clang++)"

if [ ! -d "$folder/.git" ]; then
    git clone -q --filter=blob:none --no-checkout https://github.com/GaijinEntertainment/daScript.git "$folder"
fi
git -C "$folder" checkout -q --detach "$pin"
mkdir -p "$folder/tmp"
export TMPDIR="$folder/tmp" EM_CACHE="$folder/em_cache" CMAKE_BUILD_PARALLEL_LEVEL="$jobs"
cd "$folder"
# the host daslang: daScript's own script, the flags its pages workflow builds the host with
HOST_CC="$host_cc" HOST_CXX="$host_cxx" JOBS="$jobs" sh web/build_wasm_host.sh build-wasm-host
# the wasm64 archives, as daScript's web/build_site_wasm.cmake configures web/build64, and the two
# libraries `daspkg build --wasm` does not build
emcmake cmake -S web -B web/build64 -G Ninja -DCMAKE_BUILD_TYPE=Release \
    "-DDAS_WEB_OUTPUT_DIR=$folder/web/output64" -DDAS_WASM_MEMORY64=ON -DDAS_WASM_PTHREADS=ON \
    -DCMAKE_CXX_FLAGS=-sMEMORY64=1 -DCMAKE_C_FLAGS=-sMEMORY64=1 "-DDAS_HOST_DASLANG_OVERRIDE=$folder/bin/daslang"
bin/daslang utils/daspkg/main.das -- build --wasm
cmake --build web/build64 --target libDaScript libUriParser
cd "$repo_root"
check_host "$folder"
for lib in liblibDaScript.a liblibUriParser.a; do
    [ -f "$folder/web/output64/lib/$lib" ] || die "the build wrote no web/output64/lib/$lib"
done
echo "build_wasm_host: the wasm host at $pin is $folder"
