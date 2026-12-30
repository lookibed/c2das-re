options gen2
require daslib/fio
require strings
require daslib/strings_boost
require ../frontend/c_thin_grammar.das  // nolint:STYLE030 - its compile is what the program measures

//! A program that only compiles the thin LR mode's grammar (`frontend/c_thin_grammar.das` and what it requires) and
//! prints the peak resident memory of its own process - `VmHWM` of `/proc/self/status`, in kB - which
//! the compile reached: test_frontend_grammar_peak.das runs it as a child with no module cache.

[export]
def main {
    for (line in split(fread("/proc/self/status"), "\n")) {
        if (line |> starts_with("VmHWM:")) {
            print("{line}\n")
        }
    }
}
