options gen2
options indenting = 4
options stack = 1048576

require strings
require daslib/strings_boost
require daslib/fio
require daslib/clargs
require daslib/json_boost
require pp_count
require machine
require samples
require boxes
require flex/flex_tier

//! The preprocessor's speed probe on PureDOOM (`ARCHITECTURE_PP_SPEED.md`), from the repository
//! root: `das perf/pp_speed.das -- [--doom <PureDOOM checkout>] [--passes K] [--host <host>]
//! [--cpu <model>] [--pinned-core N]`. Every unit of the program, its 62 units and the host,
//! preprocessed once untimed, then K timed times; a table of the passes and the median of each
//! rate. Exit 1 when a unit has an error.

//! The hosts the probe runs in: the native interpreter, the wasm interpreter under node and in a browser.
let HOSTS <- ["native", "wasm-node", "wasm-browser"]

[CommandLineArgs]
struct PpSpeedArgs {
    @clarg_doc = "the PureDOOM checkout whose src/DOOM/ holds the units"
    doom : string = "doom/fetch/PureDOOM"
    @clarg_doc = "the timed passes over every unit; 0 takes samples.das's count for a workload that allocates heavily"
    passes : int
    @clarg_doc = "where this process runs: native, wasm-node or wasm-browser"
    host : string = "native"
    @clarg_doc = "the CPU model the table names, where /proc/cpuinfo cannot be read (the wasm lanes pass the host's)"
    cpu : string
    @clarg_doc = "the core the caller pinned this process to (taskset), -1 for none; checked against /proc/self/status where it can be read"
    pinned_core : int = -1
}

// the `Cpus_allowed_list` of /proc/self/status, "" where it cannot be read
def private allowed_list : string {
    for (line in split(fread("/proc/self/status"), "\n")) {
        if (line |> starts_with("Cpus_allowed_list:")) {
            return strip(slice(line, length("Cpus_allowed_list:")))
        }
    }
    return ""
}

// false, with the first error logged, when a unit of `p` has one
def private pass_clean(p : PpPass) : bool {
    if (!empty(p.errors)) {
        to_log(LOG_ERROR, "pp_speed: {length(p.errors)} errors, the first {p.errors[0]}\n")
        return false
    }
    return true
}

[export]
def main : int {
    var args = PpSpeedArgs()
    let rc = parse_args_with_help(args, "pp_speed")
    return rc if (rc >= 0)
    if (!has_value(HOSTS, args.host)) {
        to_log(LOG_ERROR, "pp_speed: --host {args.host} is none of {HOSTS}\n")
        return 1
    }
    static_if (flex_jit_tier()) {
        to_log(LOG_ERROR, "pp_speed: the probe measures the interpreter; run it without -jit\n")
        return 1
    }
    let allowed = allowed_list()
    if (args.pinned_core >= 0 && !empty(allowed) && allowed != "{args.pinned_core}") {
        to_log(LOG_ERROR, "pp_speed: --pinned-core {args.pinned_core}, but this process may run on {allowed}\n")
        return 1
    }
    var error : string
    let setup <- pp_doom_setup(error)
    if (!empty(error)) {
        to_log(LOG_ERROR, "pp_speed: {error}\n")
        return 1
    }
    let units <- doom_units(args.doom)
    for (unit in units) {
        if (!fexist(unit)) {
            to_log(LOG_ERROR, "pp_speed: {unit} is missing (doom/fetch.sh fetches PureDOOM)\n")
            return 1
        }
    }
    let count = samples_for(args.passes, 0.0lf, true)
    let cpu = empty(args.cpu) ? cpu_name() : args.cpu
    let machine_label = capture_label(JV((cpu = cpu)))
    var inscope warm_up <- pp_pass(units, setup)
    return 1 if (!pass_clean(warm_up))
    var passes : array<PpPass>
    passes |> reserve(count)
    for (_ in range(count)) {
        passes |> emplace(pp_pass(units, setup))
        return 1 if (!pass_clean(passes[length(passes) - 1]))
    }
    let p & = unsafe(passes[0])
    print("pp_speed: PureDOOM, {length(units)} units, {p.tokens} tokens and {p.bytes} bytes a pass, 1 untimed warm-up pass, {count} timed passes, lane {args.host} interp, pinned core {args.pinned_core}, spread rule {spread_rule_of(count)}, {machine_label}\n\n")
    print(pp_speed_table(passes))
    return 0
}
