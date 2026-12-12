options gen2

module native_reference public

require strings
require daslib/strings_boost
require daslib/fio
require math

//! The native reference compiler: the clang `default_clang` finds (the libclang archive's
//! `bin/clang` under `PATH_TO_LIBCLANG`, else `clang` on PATH), trusted only when the first line
//! of its `--version` names the full version of `VERSIONS.md`'s `libclang:` line
//! (`pinned_llvm_version`); a caller hands both in, so this module needs no converter module
//! folder and the ports renderer requires it as it is. A dump needs
//! the pin's major version alone (`pinned_clang_refusal`); a native build that a converted
//! program's output is judged against needs the pinned build itself.

//! A clang `--version` first line as a short name: `clang 22.1.8`.
def clang_short(line : string) : string {
    let at = find(line, "clang version ")
    return replace(split(slice(line, max(at, 0)), " (")[0], "clang version ", "clang ")
}

//! Whether the clang `--version` first line `line` names the full version `pinned` ("" pins
//! nothing).
def is_pinned_clang(line, pinned : string) : bool => !empty(pinned) && clang_short(line) == "clang {pinned}"

//! Why the clang at `clang`, whose `--version` first line is `line` ("" when it did not run),
//! cannot be the native reference under the pinned version `pinned`: "" when it is the pin.
def native_reference_refusal(clang, line, pinned : string) : string {
    if (is_pinned_clang(line, pinned)) {
        return ""
    }
    let pin = empty(pinned) ? "no version (VERSIONS.md names no `libclang: LLVM` line)" : "clang {pinned}"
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

//! The native reference at `clang` (`default_clang`) under the pin `pinned`
//! (`pinned_llvm_version`), asked its version once per call.
def native_reference(clang, pinned : string) : NativeReference {
    var out : string
    let rc = run_and_capture([clang, "--version"], out, 30.0)
    let line = rc == 0 ? strip(split(out, "\n")[0]) : ""
    return NativeReference(path = clang, version = line, refusal = native_reference_refusal(clang, line, pinned))
}
