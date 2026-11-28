options gen2
require dastest/testing_boost public
require math
require strings
require daslib/fio
require ../pp_count.das
require ../../converter/tiers.das
require ../../converter/sidecar.das

//! The preprocessor's speed probe (`pp_count.das`, `pp_speed.das`): the tokens and bytes a unit of
//! known contents gives, the errors it reports, the rates over passes, and the driver's refusal of
//! a missing checkout.

def near(a, b : double) : bool => abs(a - b) < 1e-9lf

// `text` written to `name` in `dir`, its path returned
def write_in(dir, name, text : string) : string {
    let at = path_join(dir, name)
    fwrite(at, text)
    return at
}

// the `linux` table, the own headers and no define of a sidecar
def plain_setup(t : T?) : PpSetup {
    var error : string
    var setup <- pp_setup(array<string>(), error)
    t |> equal(error, "")
    return <- setup
}

[test(description = "a unit of known contents: its tokens after expansion, a header read twice counted twice in bytes and tokens")]
def test_count_unit(t : T?) {
    var error : string
    let dir = create_temp_directory("c2das_pp_speed", error)
    t |> equal(error, "")
    let header = "int b;\n"
    write_in(dir, "inc.h", header)
    let main_text = "#include \"inc.h\"\n#include \"inc.h\"\n#define TWICE(x) x + x\nint a = TWICE(1);\n"
    let unit = write_in(dir, "main.c", main_text)
    t |> run("each include of an unguarded header read and handed out again; the macro's expansion counted, not its call") @(t : T?) {
        let setup <- plain_setup(t)
        let c <- pp_count_unit(unit, setup)
        t |> equal(c.tokens, 13l, "int b ; twice, then int a = 1 + 1 ;")
        t |> equal(c.bytes, int64(length(main_text) + 2 * length(header)))
        t |> equal(length(c.errors), 0)
    }
    t |> run("a pass sums its units and times itself") @(t : T?) {
        let setup <- plain_setup(t)
        let p <- pp_pass([unit, unit], setup)
        t |> equal(p.tokens, 26l)
        t |> equal(p.bytes, int64(2 * (length(main_text) + 2 * length(header))))
        t |> success(p.seconds > 0.0lf)
        t |> success(tokens_per_second(p) > 0.0lf && megabytes_per_second(p) > 0.0lf)
    }
    t |> run("an #error is the unit's error, placed at its line; a missing unit cannot be read") @(t : T?) {
        let setup <- plain_setup(t)
        let bad = write_in(dir, "bad.c", "int x;\n#error stop here\n")
        let c <- pp_count_unit(bad, setup)
        t |> equal(length(c.errors), 1)
        t |> success(length(c.errors) == 1 && starts_with(c.errors[0], "{bad}:2:"), "{c.errors}")
        let gone <- pp_count_unit(path_join(dir, "none.c"), setup)
        t |> success(!empty(gone.errors) && find(gone.errors[0], "cannot be read") >= 0, "{gone.errors}")
    }
    t |> run("a lexer error outside a skipped group is the unit's; one in a skipped group or on a directive's line is not") @(t : T?) {
        let setup <- plain_setup(t)
        let skipped <- pp_count_unit(write_in(dir, "skipped.c", "#if 0\n\xff\n#endif\nint y;\n"), setup)
        t |> equal(length(skipped.errors), 0, "{skipped.errors}")
        t |> equal(skipped.tokens, 3l)
        let directive <- pp_count_unit(write_in(dir, "directive.c", "#pragma \xff\nint y;\n"), setup)
        t |> equal(length(directive.errors), 0, "a bad byte on a directive's line is none: {directive.errors}")
        let read <- pp_count_unit(write_in(dir, "read.c", "int y = \xff;\n"), setup)
        t |> success(!empty(read.errors), "a byte that is no UTF-8, read, is an error: {read.errors}")
    }
    rmdir_rec(dir)
}

[test(description = "the rate over passes: median, the trimmed spread, the lowest and the highest; the text scales all four")]
def test_rate(t : T?) {
    let r = pp_rate([4.0lf, 2.0lf, 3.0lf])
    t |> success(near(r.median, 3.0lf) && near(r.lo, 2.0lf) && near(r.hi, 4.0lf), "{r}")
    t |> success(near(r.spread, 1.0lf / 3.0lf), "under five samples the spread is half the whole range: {r.spread}")
    t |> equal(rate_text(r, 0.5lf), "1.500 [1.000-2.000] ±33.3%")
    let none = pp_rate(array<double>())
    t |> success(near(none.median, 0.0lf) && near(none.lo, 0.0lf) && near(none.hi, 0.0lf))
    t |> success(near(tokens_per_second(PpPass()), 0.0lf) && near(megabytes_per_second(PpPass()), 0.0lf), "a pass of no time has no rate")
}

[test(description = "the table: a row a pass, the rates under it; PureDOOM's units are its 62 and the host, in link order")]
def test_table_and_units(t : T?) {
    let passes <- [PpPass(tokens = 2000l, bytes = 1000000l, seconds = 1.0lf), PpPass(tokens = 2000l, bytes = 1000000l, seconds = 2.0lf)]
    let text = pp_speed_table(passes)
    t |> success(find(text, "|    1 |   1.000 |        2.0 | 1.000 |") >= 0, text)
    t |> success(find(text, "|    2 |   2.000 |        1.0 | 0.500 |") >= 0, text)
    t |> success(find(text, "k tokens/s: 1.500 [1.000-2.000]") >= 0, text)
    t |> success(find(text, "MB/s: 0.750 [0.500-1.000]") >= 0, text)
    let units <- doom_units("x")
    t |> equal(length(units), 63)
    t |> equal(units[0], "x/src/DOOM/DOOM.c")
    t |> equal(units[62], "doom/host/doom_main.c")
}

[test(description = "the driver refuses a PureDOOM checkout that is missing, naming the unit and the fetch", timeout = 300)]
def test_driver_refusal(t : T?) {
    var out : string
    var argv <- daslang_cmd([get_full_file_name("fetch/dasFlex")])
    argv |> push_from([get_full_file_name("perf/pp_speed.das"), "--", "--doom", "no/such/doom", "--passes", "1"])
    let rc = run_and_capture(argv, out, 300.0)
    t |> equal(rc, 1, out)
    t |> success(find(out, "no/such/doom/src/DOOM/DOOM.c is missing (doom/fetch.sh fetches PureDOOM)") >= 0, out)
}

[test(description = "the browser capture's tables: a row a stage, cold and warm loads summed up, the capture labelled with its box")]
def test_load_tables(t : T?) {
    var error : string
    let dir = create_temp_directory("c2das_pp_loads", error)
    let path = write_in(dir, "loads.json", "\{\"cpu\": \"AMD Ryzen 7 7435HS\", \"browser\": \"B\", \"loads\": 2, \"programs\": \{\"pp\": \{\"cold\": [\{\"runtime\": 1, \"compile\": 3, \"start\": 4, \"total\": 5\}, \{\"runtime\": 2, \"compile\": 5, \"start\": 6, \"total\": 7\}], \"warm\": [\{\"runtime\": 0.5, \"compile\": 3, \"start\": 3.5, \"total\": 4.5\}]\}\}\}")
    let js = read_json_file(path, error)
    t |> equal(error, "")
    let text = pp_load_tables(js)
    t |> success(find(text, "browser loads: B, 2 cold and warm loads each, PC (AMD Ryzen 7 7435HS)") >= 0, text)
    t |> success(find(text, "| das compile ") >= 0 && find(text, "4.000 [3.000-5.000] ±25.0% | 3.000 [3.000-3.000] ±0.0% |") >= 0, text)
    t |> success(find(text, "1.500 [1.000-2.000] ±33.3% | 0.500 [0.500-0.500] ±0.0% |") >= 0, text)
    t |> success(find(text, "| files written ") >= 0 && find(text, "0.000 [0.000-0.000] ±0.0%") >= 0, "a stage a load lacks reads 0: {text}")
    let empty_js = read_json_file(write_in(dir, "none.json", "\{\"loads\": 0\}"), error)
    t |> equal(pp_load_tables(empty_js), "browser loads: unknown browser, 0 cold and warm loads each, unlabelled box\n")
    rmdir_rec(dir)
}
