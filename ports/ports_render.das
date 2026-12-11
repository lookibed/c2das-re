options gen2

module ports_render public

require math
require strings
require daslib/strings_boost
require daslib/md_boost
require ../perf/boxes.das
require ../perf/samples.das
require ../metrics/criteria_file.das
require variants
require upstream_cells

//! The text of the ports repository: a program's perf tables rendered from its capture, the
//! projects table of the top-level README from every program's latest capture, the license block
//! of an upstream header, and the `VERSIONS.md` pin of a program. It measures nothing and reads
//! no file, so the tests feed it fixed captures.

//! One lane of a capture: the command it runs (its flags), and its error when the lane as a whole
//! does not work yet, which every workload's cell then shares.
struct Lane {
    name : string
    command : string
    error : string
}

//! One workload: its name, the program arguments as a reader types them, and whether it is the
//! startup row, which times the program's load and no work.
struct Workload {
    name : string
    args : string
    startup : bool
}

//! One workload under one lane: the median of the samples (whole runs) and their spread with the
//! left-out sample's `outlier` (`perf/samples.das`), the in-process work seconds each sample
//! reported (`work_samples`, empty for the startup row and in a capture made before the wrapper)
//! with their median, spread and outlier, or the error that kept the
//! cell from standing; a failed cell keeps the samples it took, the failing one last.
struct LaneCell {
    workload : string
    lane : string
    time : double
    spread : double
    outlier : double
    samples : array<double>
    work_samples : array<double>
    work_time : double
    work_time_spread : double
    work_outlier : double
    error : string
}

//! The machine of a capture: `uname -m`, the CPU model, the box (`perf/boxes.das`), the clang
//! version line with the path of the clang the native lane ran (the lane's command names that
//! path), and daslang's version line.
struct Machine {
    arch : string
    cpu : string
    box : string
    clang : string
    clang_path : string
    daslang : string
}

//! Every number one publish measured, with the c2das-re commit of the conversion it timed, the
//! command that reproduces it (its `--samples`, 0 for `samples_for`'s, `--timeout` and `--lanes`),
//! the end of the run as its timestamp, its `spread_rule` (`perf/samples.das`) and the core its
//! samples ran pinned to (`pinned_core`, -1 for none); the cells are
//! flat, one per workload and lane.
struct Capture {
    program : string
    commit : string
    command : string
    timestamp : string
    samples : int
    spread_rule : string
    pinned_core : int = -1
    timeout : int
    machine : Machine
    lanes : array<Lane>
    workloads : array<Workload>
    cells : array<LaneCell>
}

//! The upstream release a program converts: its version and each tarball with its sha256.
struct Release {
    version : string
    tarballs : array<tuple<url : string; sha256 : string>>
}

let LANE_TITLES <- {"native" => "clang -O3", "interp" => "interpreter", "jit" => "JIT", "exe" => "exe", "jit-goto" => "JIT, goto dispatch", "aot" => "AOT", "interp-fast" => "interpreter, fast", "jit-fast" => "JIT, fast", "exe-fast" => "exe, fast", "aot-fast" => "AOT, fast", "interp-source-cut" => "interpreter, source-cut layout", "jit-source-cut" => "JIT, source-cut layout", "interp-single" => "interpreter, single module", "jit-single" => "JIT, single module"}
//! the das lanes, each a column of every table, with a ratio to native and a column of the
//! projects table; `not measured` where a capture left one out
let DAS_LANES <- ["interp", "jit", "exe"]
//! the lane-to-lane ratios of the ratio table, slower lane first
let LANE_PAIRS <- [("interp", "jit"), ("interp", "exe")]
//! the lanes a column of the ratio table and of the projects table only where a capture measured
//! them: the goto lane and the layout lanes, which captures made before the variants measured, and
//! the lanes over the `fast` variant's tree, where the others run the `readable` variant's (the
//! default conversion's in a capture made before the variants)
let MEASURED_LANES <- ["jit-goto", "interp-fast", "jit-fast", "exe-fast", "interp-source-cut", "jit-source-cut", "interp-single", "jit-single"]
//! the AOT lanes, asked for only by name: a column only where a capture measured one and its build
//! stood, so a lane that does not build is a not-yet line, never a column of `not yet`
let AOT_LANES <- ["aot", "aot-fast"]
//! the pairs of the lanes a table shows only when a capture has them: the goto and AOT lanes under
//! the interpreter and the JIT, each fast lane over its readable twin, each layout lane over its
//! source-layout twin; a ratio-table column where both lanes are shown
let OPTIONAL_PAIRS <- [("interp", "jit-goto"), ("jit", "jit-goto"), ("interp", "aot"), ("jit", "aot"), ("interp-fast", "interp"), ("jit-fast", "jit"), ("exe-fast", "exe"), ("aot-fast", "aot"), ("interp-source-cut", "interp"), ("jit-source-cut", "jit"), ("interp-single", "interp"), ("jit-single", "jit")]
//! the line above which the top-level README is the charter's; the publisher owns the rest
let README_MARKER = "<!-- generated below: c2das-re's scripts/publish_ports.sh renders everything under this line from each program's latest capture -->"
//! the perf section of a program without a capture, and the projects table when no program has one
let PERF_NOT_YET = "not yet: the publisher measures only under `--perf`, off by default because a capture takes hours and runs only on an idle machine"
let MISSING = "n/a"
let NOT_YET = "not yet"
//! a das lane the capture's `--lanes` left out
let NOT_MEASURED = "not measured"
//! a work time not above 0: the cell's median at or below the startup cell's
let WITHIN_START = "within the start"
//! why a lane whose startup cell does not stand has no work times by subtraction
let NO_STARTUP = "no startup cell"
//! the marker of a work time, a ratio or a mean that subtracts the startup cell from a cell with
//! no in-process seconds, so it never looks like one timed inside the process
let BY_SUBTRACTION = "(by subtraction)"

def lane_title(lane : string) : string => LANE_TITLES?[lane] ?? lane

//! The cell of `workload` under `lane`, null when the capture has none.
def find_cell(c : Capture; workload, lane : string) : LaneCell const? {
    for (cell in c.cells) {
        if (cell.workload == workload && cell.lane == lane) {
            return unsafe(addr(cell))
        }
    }
    return null
}

//! The median seconds of a cell that stands, 0 for a missing or failed one.
def time_of(c : Capture; workload, lane : string) : double {
    let cell = find_cell(c, workload, lane)
    return cell != null && empty(cell.error) ? cell.time : 0.0lf
}

//! The name of the capture's startup row, "" when it has none.
def startup_of(c : Capture) : string {
    for (w in c.workloads) {
        if (w.startup) {
            return w.name
        }
    }
    return ""
}

// the cell of `workload` under `lane` when it stands, null for a missing or failed one
def private standing(c : Capture; workload, lane : string) : LaneCell const? {
    let cell = find_cell(c, workload, lane)
    return cell != null && empty(cell.error) ? cell : null
}

//! Whether the cell of `workload` under `lane` carries in-process work seconds.
def timed_inside(c : Capture; workload, lane : string) : bool {
    let cell = find_cell(c, workload, lane)
    return cell != null && !empty(cell.work_samples)
}

//! Whether the work time of `workload` under `lane` is by subtraction: its cell stands without
//! in-process work seconds.
def by_subtraction(c : Capture; workload, lane : string) : bool => standing(c, workload, lane) != null && !timed_inside(c, workload, lane)

//! The work seconds of `workload` under `lane`: the median of its cell's in-process seconds, else
//! its cell's median less the median of the same lane's startup cell; 0 when a cell it needs does
//! not stand.
def work_of(c : Capture; workload, lane : string) : double {
    let cell = standing(c, workload, lane)
    if (cell == null) {
        return 0.0lf
    }
    if (!empty(cell.work_samples)) {
        return cell.work_time
    }
    let start = standing(c, startup_of(c), lane)
    return start != null ? cell.time - start.time : 0.0lf
}

//! The spread of the work time of `workload` under `lane`: its in-process seconds' own, else the
//! half ranges (spread times median) of its cell and of the lane's startup cell over the work
//! time; 0 when it has no work time above 0.
def work_spread(c : Capture; workload, lane : string) : double {
    let cell = standing(c, workload, lane)
    let work = work_of(c, workload, lane)
    if (work <= 0.0lf) {
        return 0.0lf
    }
    if (!empty(cell.work_samples)) {
        return cell.work_time_spread
    }
    let start = standing(c, startup_of(c), lane)
    return (cell.spread * cell.time + start.spread * start.time) / work
}

//! Whether the work time of `workload` under `lane` is suspect: its spread above `SUSPECT_SPREAD`,
//! or, for a cell without in-process seconds, the lane's startup cell suspect, whose noise every
//! work time by subtraction inherits.
def work_suspect(c : Capture; workload, lane : string) : bool => is_suspect(work_spread(c, workload, lane)) || (!timed_inside(c, workload, lane) && cell_suspect(c, startup_of(c), lane))

//! `lane`'s work time over `base`'s, 0 when either is not above 0 or is suspect.
def ratio_of(c : Capture; workload, lane, base : string) : double {
    let t = work_of(c, workload, lane)
    let b = work_of(c, workload, base)
    let suspect = work_suspect(c, workload, lane) || work_suspect(c, workload, base)
    return t > 0.0lf && b > 0.0lf && !suspect ? t / b : 0.0lf
}

// seconds with their spread, or `suspect` with the spread alone, to a tenth of a percent, when it
// is above `SUSPECT_SPREAD`
def private seconds_text(time, spread : double) : string => is_suspect(spread) ? suspect_text(spread) : "{time:.3f} s ±{int(round(spread * 100.0lf))}%"

def private time_text(c : Capture; workload, lane : string) : string {
    if (!has_lane(c, lane)) {
        return NOT_MEASURED
    }
    let cell = find_cell(c, workload, lane)
    if (cell == null) {
        return MISSING
    }
    if (!empty(cell.error)) {
        return NOT_YET
    }
    return seconds_text(cell.time, cell.spread)
}

// the work time of a cell: `not measured` when the capture left its lane out, n/a without the
// cell, `not yet` when it does not stand; its in-process seconds when it has them, else, marked,
// its median less the lane's startup cell (`not yet` when that does not stand), its spread the two
// cells' half ranges (spread times median) over it
def private work_text(c : Capture; workload, lane : string) : string {
    if (!has_lane(c, lane)) {
        return NOT_MEASURED
    }
    let cell = find_cell(c, workload, lane)
    if (cell == null) {
        return MISSING
    }
    if (!empty(cell.error)) {
        return NOT_YET
    }
    if (!empty(cell.work_samples)) {
        return seconds_text(cell.work_time, cell.work_time_spread)
    }
    let start = standing(c, startup_of(c), lane)
    if (start == null) {
        return NOT_YET
    }
    let work = cell.time - start.time
    if (work <= 0.0lf) {
        return "{WITHIN_START} {BY_SUBTRACTION}"
    }
    // a work time over a suspect startup cell is suspect whatever its own spread
    let text = cell_suspect(c, startup_of(c), lane) ? "{SUSPECT} (startup)" : seconds_text(work, work_spread(c, workload, lane))
    return "{text} {BY_SUBTRACTION}"
}

def private ratio_text(r : double) : string => r > 0.0lf ? "{r:.2f}" : MISSING

//! Whether the capture measured `lane`.
def has_lane(c : Capture; lane : string) : bool {
    for (l in c.lanes) {
        if (l.name == lane) {
            return true
        }
    }
    return false
}

// whether the capture measured `lane` and its build stood
def private lane_stood(c : Capture; lane : string) : bool {
    for (l in c.lanes) {
        if (l.name == lane) {
            return empty(l.error)
        }
    }
    return false
}

// `lane` over `base` for `workload`, `not measured` when the capture left either lane out,
// `suspect` when either work time is, marked when either is by subtraction
def private pair_text(c : Capture; workload, lane, base : string) : string {
    if (!has_lane(c, lane) || !has_lane(c, base)) {
        return NOT_MEASURED
    }
    let text = work_suspect(c, workload, lane) || work_suspect(c, workload, base) ? SUSPECT : ratio_text(ratio_of(c, workload, lane, base))
    return text != MISSING && (by_subtraction(c, workload, lane) || by_subtraction(c, workload, base)) ? "{text} {BY_SUBTRACTION}" : text
}

// whether the cell of `workload` under `lane` stands with a spread above `SUSPECT_SPREAD`
def private cell_suspect(c : Capture; workload, lane : string) : bool {
    let cell = standing(c, workload, lane)
    return cell != null && is_suspect(cell.spread)
}

//! A markdown table whose first `text_columns` columns are text, aligned left, the rest numbers.
def table_of(headers : array<string>; rows : array<array<string>>; text_columns : int) : string {
    let aligns <- [for (idx in range(length(headers))); idx < text_columns ? ColAlign.left : ColAlign.right]
    return render_md_table(headers, aligns, rows) + "\n"
}

//! The times table: the raw medians, the start included, one row per workload (the startup row
//! too), one column per lane of `table_lanes`.
def render_times(c : Capture) : string {
    let lanes <- table_lanes(c)
    var headers <- ["Workload", "Arguments"]
    headers |> push_from([for (lane in lanes); lane_title(lane)])
    var rows : array<array<string>>
    rows |> reserve(length(c.workloads))
    for (w in c.workloads) {
        var inscope row <- [w.name, "`{w.args}`"]
        row |> push_from([for (lane in lanes); time_text(c, w.name, lane)])
        rows |> emplace(row)
    }
    return table_of(headers, rows, 2)
}

//! The startup table: one row per lane of `table_lanes`, its startup cell and that over native's.
def render_startup(c : Capture) : string {
    let start = startup_of(c)
    let native = time_of(c, start, "native")
    let lanes <- table_lanes(c)
    var rows : array<array<string>>
    rows |> reserve(length(lanes))
    for (lane in lanes) {
        let t = time_of(c, start, lane)
        let ratio = !has_lane(c, lane) ? NOT_MEASURED : cell_suspect(c, start, lane) || cell_suspect(c, start, "native") ? SUSPECT : ratio_text(native > 0.0lf ? t / native : 0.0lf)
        rows |> emplace([lane_title(lane), time_text(c, start, lane), ratio])
    }
    return table_of(["Lane", "Startup", "Over native"], rows, 1)
}

//! The work table: one row per workload but the startup row, one column per lane of
//! `table_lanes`, each cell its work time.
def render_work(c : Capture) : string {
    let lanes <- table_lanes(c)
    var headers <- ["Workload", "Arguments"]
    headers |> push_from([for (lane in lanes); lane_title(lane)])
    var rows : array<array<string>>
    rows |> reserve(length(c.workloads))
    for (w in c.workloads) {
        if (w.startup) {
            continue
        }
        var inscope row <- [w.name, "`{w.args}`"]
        row |> push_from([for (lane in lanes); work_text(c, w.name, lane)])
        rows |> emplace(row)
    }
    return table_of(headers, rows, 2)
}

// the das lanes a table shows for `captures`: every one of `DAS_LANES`, each AOT lane one of them
// measured whose build stood, then each of `MEASURED_LANES` one of them measured
def private shown_lanes(captures : array<Capture>) : array<string> {
    var lanes <- clone_to_move(DAS_LANES)
    for (lane in AOT_LANES) {
        if (has_value([for (c in captures); lane_stood(c, lane)], true)) {
            lanes |> push(lane)
        }
    }
    for (lane in MEASURED_LANES) {
        if (has_value([for (c in captures); has_lane(c, lane)], true)) {
            lanes |> push(lane)
        }
    }
    return <- lanes
}

//! The lanes of a capture's startup, work and times tables: native, then `shown_lanes`.
def table_lanes(c : Capture) : array<string> {
    var one : array<Capture>
    one |> push_clone(c)
    var lanes <- ["native"]
    lanes |> push_from(shown_lanes(one))
    return <- lanes
}

// the lane-to-lane pairs of the ratio table over the das lanes `lanes` it shows: `LANE_PAIRS`,
// then each of `OPTIONAL_PAIRS` whose two lanes are shown
def private ratio_pairs(lanes : array<string>) : array<tuple<string; string>> {
    var pairs <- clone_to_move(LANE_PAIRS)
    for (pair in OPTIONAL_PAIRS) {
        if (has_value(lanes, pair._0) && has_value(lanes, pair._1)) {
            pairs |> push(pair)
        }
    }
    return <- pairs
}

//! The ratio table of the work times, the startup row aside: each das lane over native, then the
//! lane-to-lane pairs; an AOT lane that stood or a layout lane the capture measured adds its column
//! and its pairs.
def render_ratios(c : Capture) : string {
    var one : array<Capture>
    one |> push_clone(c)
    let lanes <- shown_lanes(one)
    let pairs <- ratio_pairs(lanes)
    var headers <- ["Workload", "Arguments"]
    headers |> push_from([for (lane in lanes); "{lane_title(lane)} / native"], [for (pair in pairs); "{lane_title(pair._0)} / {lane_title(pair._1)}"])
    var rows : array<array<string>>
    rows |> reserve(length(c.workloads))
    for (w in c.workloads) {
        if (w.startup) {
            continue
        }
        var inscope row <- [w.name, "`{w.args}`"]
        row |> push_from([for (lane in lanes); pair_text(c, w.name, lane, "native")], [for (pair in pairs); pair_text(c, w.name, pair._0, pair._1)])
        rows |> emplace(row)
    }
    return table_of(headers, rows, 2)
}

//! The box label of machine `m`, a capture written before captures recorded a box showing its CPU's.
def machine_label(m : Machine) : string => box_label(capture_box(m.box, m.cpu), m.cpu)

//! The command that reproduces capture `c`, with `--box` when the capture recorded a box, so a
//! rerun records the same label.
def reproduce_command(c : Capture) : string => empty(c.machine.box) ? c.command : "{c.command} --box {c.machine.box}"

//! One line per lane that does not work yet, then one per failed cell of a lane that does, then
//! one for such a lane whose startup cell does not stand while a cell of it stands without
//! in-process seconds, so that cell has no work time.
def render_not_yet(c : Capture) : array<string> {
    var lines : array<string>
    for (lane in c.lanes) {
        if (!empty(lane.error)) {
            lines |> push("- {lane_title(lane.name)}, every workload: not yet: {lane.error}")
            continue
        }
        for (cell in c.cells) {
            if (cell.lane == lane.name && !empty(cell.error)) {
                lines |> push("- {cell.workload}, {lane_title(lane.name)}: not yet: {cell.error}")
            }
        }
        if (standing(c, startup_of(c), lane.name) == null && has_value([for (w in c.workloads); !w.startup && by_subtraction(c, w.name, lane.name)], true)) {
            lines |> push("- {lane_title(lane.name)}, every work time: not yet: {NO_STARTUP}")
        }
    }
    return <- lines
}

//! The perf section of a program's README: the machine, the method, the startup, work, ratio and
//! times tables, the lanes' commands and what does not work yet.
def render_perf(c : Capture) : string {
    return build_string() $(var w) {
        w |> write("Captured {c.timestamp} on {c.machine.arch}, {machine_label(c.machine)}; {c.machine.clang} at `{c.machine.clang_path}`, ")
        w |> write("the native lane's compiler; daslang {c.machine.daslang}; c2das-re `{c.commit}`. Reproduced by `{reproduce_command(c)}`. ")
        w |> write("A sample is one run of the whole program, its own process spawned by the publisher (the spawn included); ")
        w |> write("a cell is the median of {samples_text(c.samples)}, ± half their range as a share of the median{spread_note(c.spread_rule)}; a run past ")
        w |> write("{c.timeout} s fails its cell. A das lane's cell stands only when every run prints what the native ")
        w |> write("build prints and exits as it does (the test-suite row compares the exit code and requires the line the ")
        w |> write("suite prints after its last test passes, not the output: it prints its random seeds and timings). ")
        w |> write("A lane the run left out is `{NOT_MEASURED}`. ")
        if (has_lane(c, "jit-goto")) {
            w |> write("The {lane_title("jit-goto")} lane runs the JIT over the source layout ")
            w |> write("converted with c2das-re's `--switch-dispatch goto`, a dense switch (the interpreter's dispatch among them) as a jump ")
            w |> write("table; the lane's command below names the conversion that regenerates its tree. ")
        }
        if (has_value([for (l in c.lanes); l.name |> ends_with("-fast")], true)) {
            w |> write("A lane `, fast` runs the `fast/` variant's modules, the others the `readable/` variant's. ")
        }
        w |> write("An AOT lane has a column only where its build stood.\n\n")
        w |> write("Every speed number is the work alone, timed inside the process: a workload runs under `bench/timed.lua`, ")
        w |> write("which reads `os.clock()` (C `clock()`, the process's CPU time, under every lane) before and after the ")
        w |> write("script and reports the seconds between, and its work time is the median of those, ± half their range as a ")
        w |> write("share of it{spread_note(c.spread_rule)}. The work seconds are process CPU time (`clock()`, user plus system), not dasProfile's steady wall clock, ")
        w |> write("since stock Lua has no in-process wall clock finer than `os.time()`'s whole seconds. A cell without them (a capture made before the wrapper) is `{BY_SUBTRACTION}`, its work time ")
        w |> write("the cell less the same lane's `startup` cell, the run that loads the program and does no work, ± the two ")
        w |> write("cells' half ranges as a share of the work time, and the mark follows it into every ratio and mean; one not ")
        w |> write("above 0 is `{WITHIN_START}`, and a lane whose startup cell does not stand has none. ")
        w |> write("The startup cells stand alone in the startup table, their ratio to native's with them, in no other ratio or mean; ")
        w |> write("the times table holds the raw medians, the start included. ")
        w |> write("A cell or a work time whose spread is above {int(SUSPECT_SPREAD * 100.0lf)}% is `{SUSPECT}`: its spread alone, no ratio, ")
        w |> write("and out of the projects table's means; a suspect startup cell makes every work time of its lane by subtraction `{SUSPECT} (startup)`.\n\n")
        w |> write("Startup:\n\n{render_startup(c)}\n")
        w |> write("Work:\n\n{render_work(c)}\n")
        // the pairs named as the table renders them, `;` apart since a lane title holds a comma
        var one : array<Capture>
        one |> push_clone(c)
        let pairs <- ratio_pairs(shown_lanes(one))
        let named = join([for (pair in pairs); "{lane_title(pair._0)} over {lane_title(pair._1)}"], "; ")
        w |> write("Ratios, a lane's work time over another's (each das lane over native, then {named}):\n\n{render_ratios(c)}\n")
        w |> write("Times, the raw medians of whole runs, the start included:\n\n{render_times(c)}\n")
        w |> write("Lanes:\n\n")
        for (lane in c.lanes) {
            w |> write("- {lane_title(lane.name)}: `{lane.command}`\n")
        }
        let not_yet <- render_not_yet(c)
        if (!empty(not_yet)) {
            w |> write("\nNot yet:\n\n" + join(not_yet, "\n") + "\n")
        }
    }
}

//! The geometric mean over the capture's workloads, the startup row aside, of `lane`'s work time
//! over native's; `count` the workloads it covers, 0 with a result of 0 when none has the lane.
def geomean_ratio(c : Capture; lane : string; var count : int&) : double {
    var log_sum = 0.0lf
    count = 0
    for (w in c.workloads) {
        let r = w.startup ? 0.0lf : ratio_of(c, w.name, lane, "native")
        if (r > 0.0lf) {
            log_sum += log(r)
            count++
        }
    }
    return count == 0 ? 0.0lf : exp(log_sum / double(count))
}

def private lane_mean_text(c : Capture; lane : string; total : int) : string {
    if (!has_lane(c, lane)) {
        return NOT_MEASURED
    }
    var count = 0
    let g = geomean_ratio(c, lane, count)
    if (count == 0) {
        return NOT_YET
    }
    let text = count < total ? "{g:.2f} ({count} of {total})" : "{g:.2f}"
    // a mean over a ratio by subtraction carries its mark
    let subtracted = has_value([for (w in c.workloads); !w.startup && ratio_of(c, w.name, lane, "native") > 0.0lf && (by_subtraction(c, w.name, lane) || by_subtraction(c, w.name, "native"))], true)
    return subtracted ? "{text} {BY_SUBTRACTION}" : text
}

//! The projects table: one row per program, the geometric mean of each lane's work-time ratio to
//! native; a layout lane a capture measured adds its column.
def render_projects(captures : array<Capture>) : string {
    let lanes <- shown_lanes(captures)
    var headers <- ["Program", "Captured", "Machine", "Workloads"]
    headers |> push_from([for (lane in lanes); lane_title(lane)])
    var rows : array<array<string>>
    rows |> reserve(length(captures))
    for (c in captures) {
        let total = length([for (w in c.workloads); w; where !w.startup])
        var inscope row <- ["[{c.program}]({c.program}/README.md)", c.timestamp, "{c.machine.arch}, {machine_label(c.machine)}", "{total}"]
        row |> push_from([for (lane in lanes); lane_mean_text(c, lane, total)])
        rows |> emplace(row)
    }
    return table_of(headers, rows, 3)
}

//! The top-level README: the charter above the marker kept, the projects table of `captures`
//! below it, or the `PERF_NOT_YET` line when no program has a capture, then the line naming the
//! `raw` captures copied beside it when there are any.
def render_top_readme(old_text : string; captures : array<Capture>; raw : array<string>) : string {
    let at = find(old_text, README_MARKER)
    let charter = strip_right(at < 0 ? old_text : slice(old_text, 0, at))
    return build_string() $(var w) {
        w |> write("{charter}\n\n{README_MARKER}\n\n## Programs\n\n")
        if (empty(captures)) {
            w |> write("{PERF_NOT_YET}\n")
        } else {
            w |> write("Each cell is the geometric mean, over the program's workloads (its startup row aside), of the lane's ")
            w |> write("work time over the native build's, a work time being the seconds the workload's run measured inside its ")
            w |> write("process; a mean `{BY_SUBTRACTION}` takes a capture made before that clock, its work times the workload's ")
            w |> write("median less the same lane's startup median. A lane covering only some workloads names how many. A program's README holds its tables, ")
            w |> write("its startup times, its machine and its raw captures.\n\n")
            w |> write(render_projects(captures))
        }
        if (!empty(raw)) {
            w |> write("\nRaw captures beside this README, each copied whole from c2das-re when its tree holds it: " + join([for (rel in raw); "`{rel}`"], ", ") + ".\n")
        }
    }
}

//! The license block of an upstream C header: the lines from the last `* Copyright (C)` line
//! before the line ending `DEALINGS IN THE SOFTWARE.` inside the same comment (no `*/` between)
//! to that line, each without its leading `* `; "" when the header holds none.
def license_block(header : string) : string {
    var lines : array<string>
    var inside = false
    for (line in split(header, "\n")) {
        let body = line |> starts_with("* ") ? slice(line, 2) : line == "*" ? "" : line
        if (body |> starts_with("Copyright (C)")) {
            lines |> clear()
            inside = true
        } elif (inside && line |> contains("*/")) {
            lines |> clear()
            inside = false
        }
        if (inside) {
            lines |> push(body)
            if (body |> ends_with("DEALINGS IN THE SOFTWARE.")) {
                return join(lines, "\n") + "\n"
            }
        }
    }
    return ""
}

//! The `<program>:` line of `VERSIONS.md` read: the version after the colon and every tarball
//! named as `<url> (sha256 <hash>)`; false when the file has no such line.
def release_of(versions, program : string; var release : Release) : bool {
    let head = "{program}: "
    for (line in split(versions, "\n")) {
        if (!(line |> starts_with(head))) {
            continue
        }
        let rest = slice(line, length(head))
        let space = find(rest, " ")
        release.version = space < 0 ? rest : slice(rest, 0, space)
        // each tarball is `https://<rest of url> (sha256 <hash>)`
        let tag = " (sha256 "
        for (part in split(rest, "https://")) {
            let tag_at = find(part, tag)
            if (tag_at > 0 && part != rest) {
                let hash_at = tag_at + length(tag)
                release.tarballs |> push((url = "https://" + slice(part, 0, tag_at), sha256 = slice(part, hash_at, hash_at + 64)))
            }
        }
        return true
    }
    return false
}

//! The line a table measured at another commit than the published conversion's carries: the
//! commit it was measured at, and when the converter changed between that commit and the
//! published one, that the output changed since, so the numbers are not read as this output's.
def measured_at_line(sha, date : string; changed : bool) : string {
    let at = "Measured at c2das-re `{slice(sha, 0, 12)}`" + (empty(date) ? "" : " ({date})")
    return changed ? "{at}, output changed since: the converter changed between that commit and the one this directory was converted at; no new timing yet.\n\n" : "{at}.\n\n"
}

//! The line a compare project's table carries: the date its entry was measured, the commit that
//! committed the capture holding it (the entries of one capture are measured on different dates),
//! and that the output changed since when the converter changed after that date.
def measured_on_line(date, capture_sha : string; changed : bool) : string {
    let at = "Measured {date} (capture committed at c2das-re `{slice(capture_sha, 0, 12)}`)"
    return changed ? "{at}, output changed since: the converter changed after that date; no new timing yet.\n\n" : "{at}.\n\n"
}

//! The notice of an upstream file that names its license by an SPDX line alone: the file's lines
//! from the first through the first non-empty one after the `SPDX-License-Identifier` line (the
//! author); "" when the file has no such line.
def spdx_notice(text : string) : string {
    let lines <- split(text, "\n")
    var spdx = -1
    for (line, i in lines, count()) {
        if (spdx < 0 && line |> contains("SPDX-License-Identifier")) {
            spdx = i
        } elif (spdx >= 0 && !empty(strip(line))) {
            return join([for (l, j in lines, count()); l; where j <= i], "\n") + "\n"
        }
    }
    return spdx < 0 ? "" : join(lines, "\n")
}

//! The license an SPDX notice names (`spdx_notice`): for `MIT` the license's full text under the
//! copyright of the notice's last line (the author, before ` - `), else the notice itself.
def spdx_license(notice : string) : string {
    if (!(notice |> contains("SPDX-License-Identifier: MIT"))) {
        return notice
    }
    let lines <- [for (l in split(notice, "\n")); strip(l); where !empty(strip(l))]
    let author = lines[length(lines) - 1]
    let dash = find(author, " - ")
    let holder = dash < 0 ? author : slice(author, 0, dash)
    return "Copyright (c) {holder}\n\n{MIT_BODY}"
}

//! The MIT license's permission and warranty text, below its copyright line.
let MIT_BODY = "Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the \"Software\"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:\n\nThe above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.\n\nTHE SOFTWARE IS PROVIDED \"AS IS\", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.\n"

//! The criteria section of a compare project's README from the criteria capture `cap` (`error` when
//! it does not read, `present` false when c2das-re holds none): its row `project/<name>`, what the
//! row measured, the commit `recorded_sha` that recorded the capture and, when `changed`, that the
//! converter changed since ("" for a capture not committed yet, which names no commit and no
//! change); a not-yet line without the row.
def project_criteria_text(name : string; cap : CriteriaCapture; present : bool; error, recorded_sha : string; changed : bool) : string {
    let row = "{PROJECT_PREFIX}{name}"
    if (!present) {
        return "not yet: c2das-re holds no `metrics/criteria_linux.json`, the readability criteria capture.\n"
    } elif (!empty(error)) {
        return "not yet: {error}\n"
    } elif (!key_exists(cap.rows, row)) {
        return "not yet: c2das-re's `metrics/criteria_linux.json` holds no row `{row}`; `scripts/run_criteria.sh` records it.\n"
    }
    return build_string() $(var w) {
        let at = empty(recorded_sha) ? "not committed yet" : changed ? "recorded at c2das-re `{slice(recorded_sha, 0, 12)}`, output changed since: the converter changed after that commit; not re-measured yet" : "recorded at c2das-re `{slice(recorded_sha, 0, 12)}`"
        w |> write("From c2das-re's `metrics/criteria_linux.json` (`scripts/run_criteria.sh`), its row `{row}`, {at}. ")
        w |> write("Measured on {coverage_text(cap, row)}, converted as this directory's conversion is. ")
        w |> write("The compliance in percent per criterion, 100 being what a human port would have (c2das-re's `metrics/ARCHITECTURE_CRITERIA.md` defines each); it counts lines and reads no clock.\n\n")
        w |> write(render_row_criteria(cap, row))
        w |> write("\nThe readability counters of the converted modules (`goto`, `label`, `reinterpret`, `unsafe`, `literal_named`, raw `while`) are the code table of the Performance section, from the head-to-head; a program that converts only file by file has none there, since its modules do not compile alone.\n")
    }
}

//! The top-level README's programs section: a link per program directory of the clone, then each
//! failure of the publish that wrote it (`<program>: <why>`), whose directory keeps what an earlier
//! publish left.
def render_programs(programs : array<string>; failures : array<string>) : string {
    return build_string() $(var w) {
        w |> write("\n## Directories\n\n")
        for (name in programs) {
            w |> write("- [{name}]({name}/)\n")
        }
        if (!empty(failures)) {
            w |> write("\nNot republished by the last publish, each directory as an earlier publish left it:\n\n")
            for (f in failures) {
                w |> write("- {f}\n")
            }
        }
    }
}

//! what each variant is for, the line a program's README gives its directory
let VARIANT_USES <- {"readable" => "for reading and changing the code: Boris, and the weak-model add-a-feature check", "fast" => "for running"}

//! what a variant converted with `checks: off` gives up, the line its README carries
let CHECKS_OFF_WARNING = "no null or bounds checks on any tier, AOT included, so C bugs are not caught (a null access is a SIGSEGV; an out-of-bounds index reads neighbour memory); use `readable/` to debug."

//! One variant's column of a program's variants table: the variant file read (its knobs and the
//! search's `results`), the das lines of the tree published for it and of Lua's `luaV_execute` there
//! (0 for a program without it), and the numbers shown where `results` has none, each with the label
//! of the capture it comes from: the criteria total (0 for none) and the per-tier x native (a tier
//! absent for none).
struct VariantColumn {
    file : Variant
    das_lines : int
    execute_lines : int
    criteria_fallback : double
    criteria_from : string
    speed_fallback : table<string; double>
    speed_from : string
}

// a knob's JSON value as the table shows it: a string without its quotes, a list `[]` when empty
def private knob_text(value : string) : string => value |> starts_with("\"") ? "`{slice(value, 1, length(value) - 1)}`" : "`{value}`"

// the value of knob `key` in `v`, `-` when the variant does not set it
def private knob_of(v : Variant; key : string) : string {
    for (k in v.knobs) {
        if (k.key == key) {
            return knob_text(k.value)
        }
    }
    return "-"
}

// `text` with the mark of the capture `source` names, `source` numbered in `labels` at its first use
def private marked(text, source : string; var labels : array<string>) : string {
    if (empty(source)) {
        return text
    }
    var at = find_index(labels, source)
    if (at < 0) {
        labels |> push(source)
        at = length(labels) - 1
    }
    return "{text} ({at + 1})"
}

// the cell of a number: `value` when the search recorded its section (not yet for a tier it left
// out), else `fallback` marked with the capture it is from, else not yet
def private number_cell(searched : bool; value, fallback : double; from, format : string; var labels : array<string>) : string {
    if (searched) {
        return value > 0.0lf ? fmt(format, value) : NOT_YET
    }
    return fallback > 0.0lf ? marked(fmt(format, fallback), from, labels) : NOT_YET
}

// two commits, either abbreviated, are one when one is a prefix of the other; an unknown (empty)
// generation is taken as the speed's own
def private same_commit(a, b : string) : bool => empty(b) || (!empty(a) && (a |> starts_with(b) || b |> starts_with(a)))

//! The line under the variants table naming where the speed of variant `name` comes from: the
//! search, or the bench-ab record (`ARCHITECTURE_VARIANTS.md` section 6) with the native build
//! against itself in the same run and, per tier, the relinks of the same code with only its
//! placement changed. A speed measured at another commit than `generation`, the one the published
//! tree is converted at, says the output may have changed since: the renderer compares the commits,
//! it does not diff the trees.
def speed_source(name : string; s : SpeedResult; generation : string) : string {
    let since = same_commit(s.commit, generation) ? "" : "; output may have changed since (the tree is converted at `{slice(generation, 0, 12)}`)"
    let at = "{s.over}, at c2das-re `{slice(s.commit, 0, 12)}` ({s.date}) on {box_label(s.box, "")}, `{s.command}`, an exclusive run on a quiet machine{since}."
    if (empty(s.record)) {
        return "- `{name}/` speed: its search, {at}"
    }
    return build_string() $(var w) {
        w |> write("- `{name}/` speed: bench-ab record `{s.record}`, {at}")
        if (s.noise > 0.0lf) {
            w |> write(" In the same run the native build against itself measured {s.noise:.3f} x native.")
        }
        for (tier in SPEED_TIERS) {
            get(s.placement, tier) $(placed) {
                let ratios = and_list([for (x in placed); fmt(":.2f", x)])
                w |> write(" {lane_title(tier)}: the same compiled code, relinked with only the placement of its code changed, ran at {ratios} x native in the same run.")
            }
        }
    }
}

// a clang `--version` first line as the README names the compiler: `clang 22.1.8`
def private compiler_short(line : string) : string {
    let at = find(line, "clang version ")
    return replace(split(slice(line, max(at, 0)), " (")[0], "clang version ", "clang ")
}

// whether the clang `--version` first line `line` names the version `pinned` ("" pins nothing)
def private is_pinned(line, pinned : string) : bool => !empty(pinned) && compiler_short(line) == "clang {pinned}"

//! The comment a project README writes above its shown native build (`shown_native_build`, the
//! pinned clang's command) in `folder`: the compiler the capture recorded (`native_compiler`, its
//! `--version` first line), called the pinned clang only when its version is `pinned`; when it is
//! another, that the tables' native build was made by that one; when the capture records none, so.
def native_build_comment(folder, native_compiler, pinned : string) : string {
    let env = "(c2das-re scripts/env.sh sets PATH_TO_LIBCLANG):"
    if (empty(native_compiler)) {
        return "# the native build, in {folder}; the capture records no compiler for the native build the tables compare with; the build by the pinned clang {env}"
    }
    let compiler = compiler_short(native_compiler)
    if (is_pinned(native_compiler, pinned)) {
        return "# the native build the tables compare with, in {folder}, by the pinned clang, {compiler} as the capture records {env}"
    }
    return "# the native build the tables compare with, in {folder}, was made by {compiler} as the capture records, not by the pinned clang; the same build by the pinned clang {env}"
}

//! The line a program's README carries once when the native build of every column's speed section
//! was checked in its build log and every column names the same compiler: the compiler's name and
//! version, `(pinned)` only when that version is `pinned` (the LLVM version `VERSIONS.md` pins), and
//! the earliest of the columns' run dates; and, when every column names the same compiler an earlier
//! record's build log proves built the native build, that the earlier cells divided by that one and
//! are not comparable. None when a column has no speed section, names no checked compiler or another
//! compiler than the first column's: one line would then speak for cells it does not hold.
def native_reference_lines(columns : array<VariantColumn>; pinned : string) : array<string> {
    if (empty(columns)) {
        return <- array<string>()
    }
    let native = columns[0].file.results.speed.native_compiler
    let before = columns[0].file.results.speed.native_compiler_before
    let record_before = columns[0].file.results.speed.native_record_before
    var since = columns[0].file.results.speed.date
    var same_before = !empty(before)
    for (c in columns) {
        let s & = c.file.results.speed
        if (!c.file.results.has_speed || empty(s.native_compiler) || s.native_compiler != native) {
            return <- array<string>()
        }
        if (s.date < since) {
            since = s.date
        }
        same_before = same_before && s.native_compiler_before == before && s.native_record_before == record_before
    }
    let mark = is_pinned(native, pinned) ? " (pinned)" : ""
    let line = "- native reference: {compiler_short(native)}{mark}, checked in the build log, since {since}."
    return <- [same_before ? "{line} Earlier cells (bench-ab record `{record_before}`) used {compiler_short(before)} - not comparable." : line]
}

//! The variants section of a program's README: what each variant's directory is for, the table of
//! the variants side by side (each knob, the criteria total, the das time over native per tier, the
//! das lines of the published tree and with `execute_row` Lua's `luaV_execute`), then where every
//! number comes from: the search's commit, date and command, and each capture a number falls back to
//! where the search recorded none, numbered; `generation` is the commit the published tree is
//! converted at (`speed_source`), `pinned` the pinned LLVM version (`native_reference_lines`).
[arch(at="ARCHITECTURE_VARIANTS.md#variant-tables")]
def render_variants(columns : array<VariantColumn>; execute_row : bool; generation, pinned : string) : string {
    var labels : array<string>
    var headers <- [""]
    headers |> push_from([for (c in columns); "`{c.file.name}/`"])
    var rows : array<array<string>>
    rows |> reserve(length(VARIANT_KNOBS) + length(SPEED_TIERS) + 3)
    for (key in VARIANT_KNOBS) {
        var inscope row <- ["`{key}`"]
        row |> push_from([for (c in columns); knob_of(c.file, key)])
        rows |> emplace(row)
    }
    var inscope criteria <- ["Criteria total, %"]
    criteria |> reserve(1 + length(columns))
    for (c in columns) {
        let r & = c.file.results
        criteria |> push(number_cell(r.has_criteria, r.criteria.total, c.criteria_fallback, c.criteria_from, ":.1f", labels))
    }
    rows |> emplace(criteria)
    var slowed : array<string>
    for (tier in SPEED_TIERS) {
        var inscope row <- ["x native, {lane_title(tier)}"]
        row |> reserve(1 + length(columns))
        for (c in columns) {
            let r & = c.file.results
            let cell = number_cell(r.has_speed, r.speed.x_native?[tier] ?? 0.0lf, c.speed_fallback?[tier] ?? 0.0lf, c.speed_from, ":.2f", labels)
            let shown = upstream_marked(cell, c.file.program, tier)
            if (shown != cell && !has_value(slowed, tier)) {
                slowed |> push(tier)
            }
            row |> push(shown)
        }
        rows |> emplace(row)
    }
    var inscope das <- ["das lines"]
    das |> push_from([for (c in columns); "{c.das_lines}"])
    rows |> emplace(das)
    if (execute_row) {
        var inscope execute <- ["`luaV_execute` lines"]
        execute |> push_from([for (c in columns); c.execute_lines > 0 ? "{c.execute_lines}" : NOT_YET])
        rows |> emplace(execute)
    }
    return build_string() $(var w) {
        for (c in columns) {
            w |> write("- `{c.file.name}/` - {VARIANT_USES?[c.file.name] ?? c.file.name}.\n")
        }
        for (c in columns) {
            if (knob_of(c.file, "checks") == "`off`") {
                w |> write("\n`{c.file.name}/` is converted with `checks: off`: {CHECKS_OFF_WARNING}\n")
            }
        }
        w |> write("\nEach variant converts the same program under its own knobs (c2das-re's `ports/variants/`, copied as its `variant.json` with the reason and the numbers behind each knob). ")
        w |> write("x native is the das time over the native build's, above 1 when slower; the lines are the published tree's.\n\n")
        w |> write(table_of(headers, rows, 1))
        var sources : array<string>
        for (c in columns) {
            let r & = c.file.results
            if (r.has_criteria) {
                let row = empty(r.criteria.row) ? "" : ", row `{r.criteria.row}`"
                sources |> push("- `{c.file.name}/` criteria: its search{row}, at c2das-re `{slice(r.criteria.commit, 0, 12)}` ({r.criteria.date})" + (empty(r.criteria.command) ? "." : ", `{r.criteria.command}`."))
            }
            if (r.has_speed) {
                sources |> push(speed_source(c.file.name, r.speed, generation))
            }
            if (!empty(r.notes)) {
                sources |> push("- `{c.file.name}/`: {r.notes}")
            }
        }
        sources |> push_from(native_reference_lines(columns, pinned))
        for (source, idx in labels, count()) {
            sources |> push("- ({idx + 1}) not from a search of the variant: {source}")
        }
        if (!empty(columns)) {
            sources |> push_from(upstream_footnotes([columns[0].file.program], slowed))
        }
        if (!empty(sources)) {
            w |> write("\n" + join(sources, "\n") + "\n")
        }
    }
}

//! The folders a path of the build machine starts under: a text the publish writes into the clone
//! names none (`ARCHITECTURE_RUN.md` section 3). A `/tmp/` name is one but for a `mkstemp`
//! template (`mkstemp_template`), which upstream sources hold (`/tmp/chibicc-XXXXXX`).
let LOCAL_ROOTS <- ["/root/", "/mnt/", "/home/", "~root/", "/tmp/"]

//! The HTML elements: a `<td>` or `<code>` right before a root is markup, no `<placeholder>`
//! (`after_placeholder`); the element set is closed, the placeholders the texts write are not.
let HTML_ELEMENTS <- [
    "a", "abbr", "acronym", "address", "area", "article", "aside", "audio", "b", "base", "bdi", "bdo", "big",
    "blockquote", "body", "br", "button", "canvas", "caption", "center", "cite", "code", "col", "colgroup",
    "data", "datalist", "dd", "del", "details", "dfn", "dialog", "dir", "div", "dl", "dt", "em", "embed",
    "fieldset", "figcaption", "figure", "font", "footer", "form", "frame", "frameset", "h1", "h2", "h3", "h4",
    "h5", "h6", "head", "header", "hgroup", "hr", "html", "i", "iframe", "img", "input", "ins", "kbd", "label",
    "legend", "li", "link", "main", "map", "mark", "menu", "meta", "meter", "nav", "nobr", "noscript", "object",
    "ol", "optgroup", "option", "output", "p", "param", "picture", "pre", "progress", "q", "rp", "rt", "ruby", "s",
    "samp", "script", "search", "section", "select", "slot", "small", "source", "span", "strike", "strong",
    "style", "sub", "summary", "sup", "table", "tbody", "td", "template", "textarea", "tfoot", "th", "thead",
    "time", "title", "tr", "track", "tt", "u", "ul", "var", "video", "wbr"]

// whether byte `c` before a root continues a path or word the root is a folder of (`/usr/root/x`)
def private path_byte(c : int) : bool => c >= 0x80 || is_alpha(c) || is_number(c) || c == '_' || c == '-' || c == '.' || c == '/' || c == '+' || c == '~'

// whether byte `c` continues a path past its root: every byte a file name holds but a space or
// control byte and the bytes that end a path in the texts the publish writes - a quote or backtick,
// `<`, `>`, `|`, `[`, `]`, `\`, the `:` of a `PATH` list or a `file:line` and the `;` of a shell
// line; a `)` the path opened no `(` for ends it too (`name_end`)
def private name_byte(c : int) : bool => c > ' ' && c != 0x7f && c != '"' && c != '\'' && c != '`' && c != '<' && c != '>' && c != '|' && c != '[' && c != ']' && c != '\\' && c != ':' && c != ';'

// the end of the path whose name bytes start at byte `at` of `text`: past every `name_byte`, a
// `\` too in a Windows path, and a `)` closing a `(` of the path (`/root/(1)/a.c`), not the `)`
// of a parenthesis or markdown link around it (`(see /root/x/a.c)`)
def private name_end(text : string; at : int; windows : bool) : int {
    var end = at
    peek_data(text) $(d) {
        var open = 0
        while (end < length(d)) {
            let c = int(d[end])
            if (c == ')') {
                if (open == 0) {
                    break
                }
                open--
            } elif (c == '(') {
                open++
            } elif (!name_byte(c) && !(windows && c == '\\')) {
                break
            }
            end++
        }
    }
    return end
}

// whether `name`, the name after `/tmp/`, is a `mkstemp` template: one file name ending in six `X`
// (`chibicc-XXXXXX`, `.tccrunXXXXXX`), no temporary file of the build machine
def private mkstemp_template(name : string) : bool => find(name, "/") < 0 && ends_with(name, "XXXXXX")

// whether the bytes of `text` before `start` end in a `<placeholder>` (`<root>/root/a` names a
// folder `root` under the placeholder, no path of the build machine): a word of letters, digits,
// `-` and `_` in `<>` that names no HTML element (`<td>/root/a` is a path in a table cell)
def private after_placeholder(text : string; start : int) : bool {
    if (start < 3 || slice(text, start - 1, start) != ">") {
        return false
    }
    let open = rfind(slice(text, 0, start - 1), "<")
    if (open < 0) {
        return false
    }
    let word = slice(text, open + 1, start - 1)
    var named = !empty(word)
    peek_data(word) $(d) {
        for (c in d) {
            named = named && (is_alpha(int(c)) || is_number(int(c)) || int(c) == '-' || int(c) == '_')
        }
    }
    return named && !has_value(HTML_ELEMENTS, to_lower(word))
}

// the path of the build machine at byte `at` of `text`, where `root` starts, as its start and
// length: the root after no path byte, after an option (`-I`, the `-` of `${D:-...}`) or after
// `file://` (the start then at `file:`), and a name after it (`/home/` a user's folder and a name
// in it, `/tmp/` a name no `mkstemp` template); length 0 when it is none, as `/root/` alone in
// prose, a folder `root` inside another path (`/usr/root/x`, `src/root/a.c`) or under a
// `<placeholder>`
def private local_path_at(text, root : string; at : int) : tuple<at : int; size : int> {
    var start = at
    peek_data(text) $(d) {
        while (start > 0 && path_byte(int(d[start - 1]))) {
            start--
        }
    }
    let n = name_end(text, at + length(root), false) - at
    let before = slice(text, start, at)
    let url = before == "//" && slice(text, start - 5, start) == "file:"
    let starts = empty(before) ? !after_placeholder(text, start) : url || (starts_with(before, "-") && find(before, "/") < 0)
    let name = slice(text, at + length(root), at + n)
    var named = !empty(name) && name != "/"
    if (root == "/home/") {
        named = find(trim_suffix(name, "/"), "/") > 0
    } elif (root == "/tmp/") {
        named = named && !mkstemp_template(name)
    }
    if (!starts || !named) {
        return (at = at, size = 0)
    }
    return url ? (at = start - 5, size = n + 7) : (at = at, size = n)
}

// the folders of the Windows path in `span`, its separators `\`, `\\` (as JSON escapes it) and `/`
def private windows_folders(span : string) : array<string> => <- [for (part in split(replace(span, "\\", "/"), "/")); part; where !empty(part)]

// the Windows path of the build machine at byte `at` of `text`, as its start and length, length 0
// when it is none: a drive's `Users` folder, a user's folder in it and a name in that (`C:\Users\
// <user>\a.c`, any drive letter, any case, `/` or a JSON-escaped `\\` as the separator, after
// `file:///` too), or a WSL share's distribution and a name in it (`\\wsl$\<distro>\...`,
// `\\wsl.localhost\...`); `at` is the drive letter or the first `\` of the share
def private windows_path_at(text : string; at : int) : tuple<at : int; size : int> {
    let drive = slice(text, at + 1, at + 2) == ":"
    let from = drive ? at + 2 : at
    let end = name_end(text, from, true)
    var inscope folders <- windows_folders(slice(text, from, end))
    let top = empty(folders) ? "" : to_lower(folders[0])
    let path = length(folders) >= 3 && (drive ? top == "users" : top == "wsl$" || top == "wsl.localhost")
    if (!path) {
        return (at = at, size = 0)
    }
    let start = drive && slice(text, at - 8, at) == "file:///" ? at - 8 : at
    return (at = start, size = end - start)
}

// the start and length of the first Windows path of the build machine (`windows_path_at`) in
// `text` at or past byte `from`, `(-1, 0)` when there is none: a drive letter after no letter,
// digit or `_` (the `p` of `http://` is no drive) with `:` and a separator after it, or a run of
// `\` starting a share
def private next_windows_path(text : string; from : int) : tuple<at : int; size : int> {
    var found = (at = -1, size = 0)
    peek_data(text) $(d) {
        let size = length(d)
        for (i in range(from, size)) {
            let c = int(d[i])
            let word = i > 0 && (is_alpha(int(d[i - 1])) || is_number(int(d[i - 1])) || int(d[i - 1]) == '_')
            let drive = is_alpha(c) && !word && i + 2 < size && int(d[i + 1]) == ':' && (int(d[i + 2]) == '\\' || int(d[i + 2]) == '/')
            let share = c == '\\' && (i == 0 || int(d[i - 1]) != '\\') && i + 1 < size && int(d[i + 1]) == '\\'
            if (drive || share) {
                let p = windows_path_at(text, i)
                if (p.size > 0) {
                    found = p
                    break
                }
            }
        }
    }
    return found
}

// the start and length of the first path of the build machine in `text` at or past byte `from`, a
// Windows one (`next_windows_path`) included, `(-1, 0)` when there is none
def private next_local_path(text : string; from : int) : tuple<at : int; size : int> {
    var first = next_windows_path(text, from)
    for (root in LOCAL_ROOTS) {
        var at = find(text, root, from)
        while (at >= 0 && (first.at < 0 || at < first.at)) {
            let p = local_path_at(text, root, at)
            if (p.size > 0) {
                first = p
                break
            }
            at = find(text, root, at + 1)
        }
    }
    return first
}

// whether the path at `p` of `text` starts a quoted or backticked span and a space then a word
// holding a `/` follows it before the span closes: the path may hold that space (`/root/a b/c`),
// so no base name is sound
def private spaced_path(text : string; p : tuple<at : int; size : int>) : bool {
    if (p.at == 0) {
        return false
    }
    let quote = slice(text, p.at - 1, p.at)
    if (quote != "`" && quote != "\"" && quote != "'") {
        return false
    }
    let rest = slice(text, p.at + p.size)
    let close = find(rest, quote)
    if (close < 1 || !starts_with(rest, " ")) {
        return false
    }
    let span = slice(rest, 1, close)
    let word = slice(span, 0, find(span, " ") < 0 ? length(span) : find(span, " "))
    return find(word, "/") >= 0 && !starts_with(word, "-") && find(slice(rest, 0, close), "\n") < 0
}

// `text` past byte `from` with every path of the build machine written as its base name, a
// spaced one (`spaced_path`) kept for the gate to refuse
def private base_named(text : string; from : int) : string {
    let p = next_local_path(text, from)
    if (p.at < 0) {
        return slice(text, from)
    }
    if (spaced_path(text, p)) {
        return slice(text, from, p.at + p.size) + base_named(text, p.at + p.size)
    }
    var inscope parts <- windows_folders(slice(text, p.at, p.at + p.size))
    return slice(text, from, p.at) + parts[length(parts) - 1] + base_named(text, p.at + p.size)
}

// `text` with a JSON-escaped `\/` read as `/` when that unescaped text names a path of the build
// machine (a hand-written variant file may escape its slashes; JSON reads both the same)
def private unescaped_paths(text : string) : string {
    if (find(text, "\\/") < 0) {
        return text
    }
    let plain = replace(text, "\\/", "/")
    return next_local_path(plain, 0).at >= 0 ? plain : text
}

//! `text` with every path of the build machine written as its base name (`/root/libclang/bin/clang`
//! as `clang`, a capture script as its file name), the rule every README and copied variant file
//! is staged under (`stage_rendered` of `publish.das`).
[arch(at="ARCHITECTURE_RUN.md#no-local-paths")]
def published_paths(text : string) : string => base_named(unescaped_paths(text), 0)

//! Every line of the file `path` whose `text` names a path of the build machine, a JSON-escaped one
//! included, `path:line: text` each (the line clipped), none for a verbatim record
//! (`verbatim_record`): the publish writes no file into the clone that `local_path_lines` names a
//! line of.
[arch(at="ARCHITECTURE_RUN.md#no-local-paths")]
def local_path_lines(path, text : string; raw : array<string>) : array<string> {
    var lines : array<string>
    if (verbatim_record(path, raw) || next_local_path(unescaped_paths(text), 0).at < 0) {
        return <- lines
    }
    var inscope all <- split(text, "\n")
    for (line, idx in all, count()) {
        if (next_local_path(unescaped_paths(line), 0).at >= 0) {
            lines |> push("{path}:{idx + 1}: {length(line) > 160 ? slice(line, 0, 157) + "..." : line}")
        }
    }
    return <- lines
}

//! Whether the file `path` of the clone is a verbatim record, copied as measured with the paths
//! of the machine that ran it: one of the raw captures `raw` (the clone's top-level records, each
//! as the path the stage writes) or a program's `perf/capture_*.json`.
def verbatim_record(path : string; raw : array<string>) : bool {
    let parts <- split(path, "/")
    let n = length(parts)
    let in_perf = n >= 2 && parts[n - 2] == "perf" && starts_with(parts[n - 1], "capture_") && ends_with(parts[n - 1], ".json")
    return in_perf || has_value(raw, path)
}
