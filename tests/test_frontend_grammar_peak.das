options gen2
require dastest/testing_boost public
require strings
require daslib/fio
require daslib/strings_boost

//! The compile peak of the LR grammar `frontend/c_grammar.das`, measured in a child daslang. The test
//! lives here because nothing under `frontend/` starts a process.

// the peak a process compiling the grammar may reach, in kB (about 20% over the 319,260 kB measured
// at the dasBison pin 57f1e70): `_grammar_peak.das`, which only
// compiles `c_grammar.das` and what it requires, run with no module cache
let private GRAMMAR_PEAK_BOUND_KB = 383000

// the peak resident memory, in kB, program `script` reports of its own process; -1 with the child's
// output in `out` when it reports none
def private grammar_peak_kb(script : string; var out : string&) : int {
    let argv <- [get_das_root() + "/bin/daslang", "-no-module-cache", "-load_module", "dasCRuntime", "-load_module", "c_runtime",
        "-load_module", "fetch/dasFlex", "-load_module", "fetch/dasBison", script]
    return -1 if (run_and_capture(argv, out, 600.0) != 0)
    for (line in split(out, "\n")) {
        if (line |> starts_with("VmHWM:")) {
            return to_int(trim(replace(slice(line, length("VmHWM:")), "kB", "")))
        }
    }
    return -1
}

// the compile peak of `script`, logged as `tag`, within the bound
def private peak_bounded(t : T?; script, tag : string) {
    if (!fexist("/proc/self/status")) {
        t |> skip("no /proc/self/status: the peak is VmHWM, which only Linux reports")
        return
    }
    var out = ""
    let kb = grammar_peak_kb(script, out)
    to_log(LOG_INFO, "{tag} {kb} kB\n")
    t |> success(kb > 0, "the grammar's compile reported no peak: {out}")
    t |> success(kb <= GRAMMAR_PEAK_BOUND_KB, "the grammar's compile peaked at {kb} kB, past the bound of {GRAMMAR_PEAK_BOUND_KB} kB")
}

[test(description = "a process that only compiles the LR grammar (_grammar_peak.das, run as a child with no module cache) peaks at no more than 383,000 kB resident (VmHWM), so a grammar or dasBison change whose compile grows shows here; the peak is logged; skipped on a host with no /proc/self/status")]
def test_c_lr_grammar_peak(t : T?) {
    peak_bounded(t, "tests/_grammar_peak.das", "LR-GRAMMAR-PEAK")
}

[test(description = "a process that only compiles the thin LR mode's grammar (_thin_grammar_peak.das) keeps the old grammar's bound, 383,000 kB; the peak is logged")]
def test_c_thin_grammar_peak(t : T?) {
    peak_bounded(t, "tests/_thin_grammar_peak.das", "THIN-GRAMMAR-PEAK")
}
