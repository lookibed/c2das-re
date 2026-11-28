options gen2
options indenting = 4
options stack = 1048576

require daslib/fio
require daslib/clargs
require daslib/json_boost
require pp_count
require machine
require samples
require boxes

//! The preprocessor's speed probe on PureDOOM (`ARCHITECTURE_PP_SPEED.md`), from the repository
//! root: `das perf/pp_speed.das -- [--doom <PureDOOM checkout>] [--passes K] [--lane <name>]
//! [--cpu <model>]`. Every unit of the program, its 62 units and the host, preprocessed K times;
//! a table of the passes and the median of each rate. Exit 1 when a unit has an error.

[CommandLineArgs]
struct PpSpeedArgs {
    @clarg_doc = "the PureDOOM checkout whose src/DOOM/ holds the units"
    doom : string = "doom/fetch/PureDOOM"
    @clarg_doc = "the timed passes over every unit; 0 takes samples.das's count for a workload that allocates heavily"
    passes : int
    @clarg_doc = "the lane the table is headed with: where this process runs"
    lane : string = "interp"
    @clarg_doc = "the CPU model the table names, where /proc/cpuinfo cannot be read (the wasm lanes pass the host's)"
    cpu : string
}

[export]
def main : int {
    var args = PpSpeedArgs()
    let rc = parse_args_with_help(args, "pp_speed")
    return rc if (rc >= 0)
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
    var passes : array<PpPass>
    passes |> reserve(count)
    for (_ in range(count)) {
        passes |> emplace(pp_pass(units, setup))
        let errors & = unsafe(passes[length(passes) - 1].errors)
        if (!empty(errors)) {
            to_log(LOG_ERROR, "pp_speed: {length(errors)} errors, the first {errors[0]}\n")
            return 1
        }
    }
    let p & = unsafe(passes[0])
    print("pp_speed: PureDOOM, {length(units)} units, {p.tokens} tokens and {p.bytes} bytes a pass, {count} passes, lane {args.lane}, {machine_label}\n\n")
    print(pp_speed_table(passes))
    return 0
}
