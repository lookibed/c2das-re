options gen2

module native_reference public

require strings
require daslib/strings_boost
require daslib/fio
require math
require daslib/rtti

//! The native reference compiler: the clang `default_clang` finds (the libclang archive's
//! `bin/clang` under `PATH_TO_LIBCLANG`, else `clang` on PATH), trusted only when the first line
//! of its `--version` is the whole `clang --version:` line of `VERSIONS.md` (`pinned_clang_line`),
//! the llvm-project commit included; a caller hands the path in, so this module needs no converter
//! module folder and the ports renderer requires it as it is. A dump needs
//! the pin's major version alone (`pinned_clang_refusal`); a native build that a converted
//! program's output is judged against needs the pinned build itself.

//! A clang `--version` first line as a short name: `clang 22.1.8`.
def clang_short(line : string) : string {
    let at = find(line, "clang version ")
    return replace(split(slice(line, max(at, 0)), " (")[0], "clang version ", "clang ")
}

//! Whether the clang `--version` first line `line` names the version `pinned` ("" pins nothing):
//! how the ports renderer marks a recorded compiler; a native reference compares the whole line.
def is_pinned_clang(line, pinned : string) : bool => !empty(pinned) && clang_short(line) == "clang {pinned}"

//! The `--version` first line of the pinned clang: the text between the backticks of
//! `VERSIONS.md`'s `clang --version:` line in `versions`, "" when there is none.
def pinned_clang_line(versions : string) : string {
    for (line in split(versions, "\n")) {
        if (line |> starts_with("clang --version: `")) {
            let rest = slice(line, length("clang --version: `"))
            let close = find(rest, "`")
            return close < 0 ? "" : slice(rest, 0, close)
        }
    }
    return ""
}

//! `pinned_clang_line` of the repository's `VERSIONS.md`, found beside this module's folder.
def pinned_clang_line : string {
    let at = get_line_info()
    let versions = path_join(dir_name(dir_name(get_full_file_name(string(at.fileInfo.name)))), "VERSIONS.md")
    return pinned_clang_line(stat(versions).is_reg ? fread(versions) : "")
}

//! Why the clang at `clang`, whose `--version` first line is `line` ("" when it did not run),
//! cannot be the native reference under the pinned first line `pinned`: "" when the two lines are
//! the same.
def native_reference_refusal(clang, line, pinned : string) : string {
    if (!empty(pinned) && line == pinned) {
        return ""
    }
    let pin = empty(pinned) ? "no clang (VERSIONS.md has no `clang --version:` line)" : "`{pinned}`"
    let clang_is = empty(line) ? "failed to run `--version`" : "is `{line}`"
    return "the native reference `{clang}` {clang_is}, and VERSIONS.md pins {pin}: a native reference is the pinned clang build itself; set PATH_TO_LIBCLANG to the pinned archive (`. scripts/env.sh`)"
}

//! The native reference of this process: its path, its `--version` first line ("" when it did
//! not run) and `native_reference_refusal` of the two.
struct NativeReference {
    path : string
    version : string
    refusal : string
}

//! The first line of a `--version` output `out`, the white space (space, tab, CR, LF, FF, VT)
//! at both of its ends stripped: the one rule a compiler's version line is read by, here and in
//! `version_line` of `fetch_common.sh`, which `chibicc/fetch.sh` reads the oracle's clang with.
def version_first_line(out : string) : string => strip(split(out, "\n")[0])

//! The native reference at `clang` (`default_clang`) under the pinned first line `pinned`
//! (`pinned_clang_line`), asked its version once per call.
def native_reference(clang, pinned : string) : NativeReference {
    var out : string
    let rc = run_and_capture([clang, "--version"], out, 30.0)
    let line = rc == 0 ? version_first_line(out) : ""
    return NativeReference(path = clang, version = line, refusal = native_reference_refusal(clang, line, pinned))
}
