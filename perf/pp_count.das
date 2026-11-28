options gen2
options indenting = 4

module pp_count public

require math
require daslib/fio
require daslib/md_boost
require daslib/json_boost
require boxes
require ../frontend/pp_expand.das
require ../frontend/c_defines.das
require samples
require ../doom/doom_sources.das
require ../converter/sidecar.das

//! The preprocessor's speed probe (`ARCHITECTURE_PP_SPEED.md`): units preprocessed with macro
//! expansion as the token oracle's `doom` corpus preprocesses them, the tokens handed out and the
//! bytes read counted, a pass timed, and the passes summed up through `samples.das`.

//! The file system's provider that counts the bytes it reads, a file read twice counted twice.
[arch(at="ARCHITECTURE_PP_SPEED.md#pp-speed-count")]
class PpCountingProvider : PpFioProvider {
    bytes_read : int64
    def override read(path : string; var bytes : array<uint8>) : bool {
        let ok = pp_read_file(path, bytes)
        bytes_read += ok ? long_length(bytes) : 0l
        return ok
    }
}

//! What one unit gave: the tokens `pp_next_token` handed out, the bytes its provider read, and its
//! errors, each `<unit>:<line>:<col>: <what>`.
struct PpCount {
    tokens : int64
    bytes : int64
    errors : array<string>
}

//! The predefined macros, the feature table, the search path and the time builtins' clock every
//! unit takes: Dumper C's `linux` table with the sidecar's defines after it, the own headers'
//! folder, and the clock read once, so no pass reads it.
struct PpSetup {
    entries : array<string>
    search : array<string>
    features : PpFeatures
    epoch : int64
}

//! The setup of `defines` (a sidecar's, after the `linux` table); `error` names a table that
//! cannot be read.
def pp_setup(defines : array<string>; var error : string&) : PpSetup {
    var setup : PpSetup
    setup.entries <- read_predefined(predefined_path("linux"), error)
    setup.entries |> push_from(defines)
    setup.search |> push(get_full_file_name(own_include_dir()))
    setup.epoch = int64(get_clock())
    if (empty(error)) {
        setup.features <- read_features(features_path("linux"), error)
    }
    return <- setup
}

//! The setup of PureDOOM's units: `pp_setup` of its sidecar's defines, as the converter dumps them.
def pp_doom_setup(var error : string&) : PpSetup {
    let side = read_sidecar(SIDECAR, error)
    return <- empty(error) ? pp_setup(side.defines, error) : PpSetup()
}

//! `unit` preprocessed with macro expansion under `setup`, every token counted; an error the
//! preprocessor or its lexer raises outside a skipped group or a directive's line is the unit's.
[arch(at="ARCHITECTURE_PP_SPEED.md#pp-speed-count")]
def pp_count_unit(unit : string; setup : PpSetup) : PpCount {
    var count : PpCount
    var pp : Preprocessor
    var provider = new PpCountingProvider()
    if (!pp_expand_start(pp, provider, unit, setup.entries, setup.search, setup.epoch)) {
        count.errors |> push("{unit}: cannot be read")
    }
    pp.eval.features := setup.features
    while (pp_next_token(pp)) {
        count.tokens++
    }
    count.bytes = provider.bytes_read
    for (d in pp.diags) {
        if (d.severity == PpSeverity.error) {
            count.errors |> push("{unit}:{d.line}:{d.col}: {d.what}")
        }
    }
    for (d in pp.lx.diags) {
        if (!d.skipped && !d.directive) {
            count.errors |> push("{unit}:{d.line}:{d.col}: {d.what}")
        }
    }
    unsafe {
        delete pp.provider
        delete pp.expansion
        delete pp
    }
    return <- count
}

//! One pass over the units: their tokens and bytes summed, its wall time in seconds, and every
//! unit's errors.
struct PpPass {
    tokens : int64
    bytes : int64
    seconds : double
    errors : array<string>
}

//! One timed pass of `units` under `setup`.
def pp_pass(units : array<string>; setup : PpSetup) : PpPass {
    var result : PpPass
    let t0 = ref_time_ticks()
    for (unit in units) {
        var inscope c <- pp_count_unit(unit, setup)
        result.tokens += c.tokens
        result.bytes += c.bytes
        result.errors |> push_from(c.errors)
    }
    result.seconds = double(get_time_nsec(t0)) * 1e-9lf
    return <- result
}

//! A pass's tokens per second.
def tokens_per_second(p : PpPass) : double => p.seconds > 0.0lf ? double(p.tokens) / p.seconds : 0.0lf

//! A pass's megabytes (10^6 bytes) per second.
def megabytes_per_second(p : PpPass) : double => p.seconds > 0.0lf ? double(p.bytes) * 1e-6lf / p.seconds : 0.0lf

//! A rate over the passes: the median, the spread `spread_of` gives, the lowest and the highest,
//! the passes it was taken over and the left-out pass's distance `outlier_of` gives.
struct PpRate {
    median : double
    spread : double
    lo : double
    hi : double
    samples : int
    outlier : double
}

//! The rate of `values`, one a pass.
[arch(at="ARCHITECTURE_PP_SPEED.md#pp-speed-report")]
def pp_rate(values : array<double>) : PpRate {
    var r : PpRate
    return r if (empty(values))
    r.median = median_of(values)
    r.spread = spread_of(values, r.median)
    r.samples = length(values)
    r.outlier = outlier_of(values, r.median)
    r.lo = values[0]
    r.hi = values[0]
    for (v in values) {
        r.lo = min(r.lo, v)
        r.hi = max(r.hi, v)
    }
    return r
}

//! `median [min-max] ±spread%` of `r`, each value scaled by `scale`, then the left-out pass's
//! signed distance from the median when the spread left one out.
def rate_text(r : PpRate; scale : double) : string {
    let text = "{r.median * scale:.3f} [{r.lo * scale:.3f}-{r.hi * scale:.3f}] ±{r.spread * 100.0lf:.1f}%"
    return text if (spread_rule_of(r.samples) != TRIMMED_SPREAD)
    return "{text} outlier {r.outlier >= 0.0lf ? "+" : ""}{r.outlier * 100.0lf:.1f}%"
}

//! The units in link order: every `.c` of `src/DOOM/` under `doom`, then the host.
def doom_units(doom : string) : array<string> {
    let folder = path_join(doom, "src/DOOM")
    var units <- [for (unit in UNITS); path_join(folder, "{unit}.c")]
    units |> push(HOST)
    return <- units
}

//! The table of `passes`, one row a pass, then the rates' rows.
[arch(at="ARCHITECTURE_PP_SPEED.md#pp-speed-report")]
def pp_speed_table(passes : array<PpPass>) : string {
    var rows : array<array<string>>
    var tps, mbs : array<double>
    for (p, i in passes, count(1)) {
        let t = tokens_per_second(p)
        let m = megabytes_per_second(p)
        tps |> push(t)
        mbs |> push(m)
        rows |> emplace([ "{i}", "{p.seconds:.3f}", "{t * 1e-3lf:.1f}", "{m:.3f}" ])
    }
    var text = render_md_table([ "pass", "seconds", "k tokens/s", "MB/s" ], [ ColAlign.right, ColAlign.right, ColAlign.right, ColAlign.right ], rows)
    text += "\n\nk tokens/s: {rate_text(pp_rate(tps), 1e-3lf)}\nMB/s: {rate_text(pp_rate(mbs), 1.0lf)}\n"
    return text
}

//! The stages of a browser load (`pp_speed_browser.js`), each a field of a load's record and its row title.
let LOAD_STAGES <- [("runtime", "runtime: page, js and wasm fetched, compiled, instantiated"), ("files", "files written"), ("arguments", "das arguments"), ("builtins", "das builtin modules"), ("scan", "das module scan"), ("init", "das initialize"), ("compile", "das compile"), ("simulate", "das simulate"), ("start", "time to start: up to main's first line"), ("run", "run"), ("teardown", "das teardown"), ("shutdown", "das shutdown"), ("total", "total")]

// the seconds of stage `stage` of every load of `loads`, a JSON array
def private stage_values(loads : JsonValue?; stage : string) : array<double> =>
    <- [for (l in loads != null && loads is _array ? loads as _array : array<JsonValue?>()); l?[stage] ?? 0.0lf]

//! The tables of a browser capture `js` (`pp_speed_browser.js --out`): per program a row a stage,
//! its cold and its warm loads each `median [min-max] ±spread%` in seconds, under the capture's label,
//! the spread rule of its load count and the pin it ran under.
[arch(at="ARCHITECTURE_PP_SPEED.md#pp-speed-report")]
def pp_load_tables(js : JsonValue?) : string {
    let loads = int(js?["loads"] ?? 0.0lf)
    let text = "browser loads: {js?["browser"] ?? "unknown browser"}, {loads} cold and warm loads each, spread rule {spread_rule_of(loads)}, pinned core {int(js?["pinned_core"] ?? -1.0lf)}, {capture_label(js)}\n"
    let programs = js?["programs"]
    return text if (programs == null || !(programs is _object))
    var names <- [for (key in keys(programs as _object)); key]
    sort(names)
    return text + build_string() $(var w) {
        for (name in names) {
            let p = programs?[name]
            var inscope rows <- [for (stage in LOAD_STAGES); [stage._1, rate_text(pp_rate(stage_values(p?["cold"], stage._0)), 1.0lf), rate_text(pp_rate(stage_values(p?["warm"], stage._0)), 1.0lf)]]
            w |> write("\n{render_md_table([ name, "cold, s", "warm, s" ], [ ColAlign.left, ColAlign.right, ColAlign.right ], rows)}\n")
        }
    }
}
