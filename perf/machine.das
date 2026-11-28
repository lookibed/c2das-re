options gen2
options indenting = 4

module machine public

require strings
require daslib/strings_boost
require daslib/fio

//! The machine a timing runs on, read from the machine itself (`ARCHITECTURE_PP_SPEED.md`):
//! `perf_lanes.das` re-exports it, and the preprocessor's probe, which runs where `perf_lanes.das`
//! cannot compile, takes it alone.

//! The CPU model `/proc/cpuinfo` names, "unknown cpu" without one; `$C2DAS_CPU_NAME` when set, a
//! test's stand-in for a machine no box names, with a warning, since it changes a capture's stamps.
def cpu_name : string {
    let forced = get_env_variable("C2DAS_CPU_NAME")
    if (!empty(forced)) {
        to_log(LOG_WARNING, "C2DAS_CPU_NAME is set: the CPU is `{forced}`, not this machine's\n")
        return forced
    }
    for (line in split(fread("/proc/cpuinfo"), "\n")) {
        if (line |> starts_with("model name")) {
            let colon = find(line, ":")
            return colon < 0 ? line : strip(slice(line, colon + 1))
        }
    }
    return "unknown cpu"
}
