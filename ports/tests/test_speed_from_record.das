options gen2
require dastest/testing_boost public
require strings
require math
require daslib/fio
require daslib/strings_boost
require daslib/sha_256
require ../variants.das
require ../ports_render.das
require ../speed_from_record.das

//! The speed cells read from a sealed bench-ab record: the fixture record (two programs, a native
//! twin, placement relinks) rewriting `results.speed` of scratch variant files and nothing else, a
//! second run changing nothing, the records it refuses, and the README line the cells render.

//! the fixture record, a sealed record of two programs: `lua` and `doom`, published as `puredoom`
let FIXTURE = "fixture-51b8e38e"
let FIXTURE_DIR = "ports/tests/fixtures/fixture-51b8e38e"
//! an earlier sealed record's native build logs, cut from ports-2026-12-pia-db6cc23f's: Lua's names
//! its compiler (the plan's `clang --version | head -1`), PureDOOM's and binjgb's do not
let EARLIER_DIR = "ports/tests/fixtures/earlier-db6cc23f"
let OLD_CLANG = "Ubuntu clang version 18.1.8 (++20240731024944+3b5b5c1ec4a3-1~exp1~20240731145000.144)"
let RECORD_FILES <- ["plan.json", "env.json", "summary.json", "raw/samples.jsonl", "prep/build-lua-native-1.log", "prep/build-doom-native-1.log", "MANIFEST.sha256"]

let KNOBS = "\{\n    \"knobs\": \{\n        \"loops\": \{\"value\": \"range\", \"reason\": \"the JIT\", \"numbers\": \"\"\}\n    \},\n"
let OLD_SPEED = "\"over\": \"old\", \"commit\": \"abc\", \"date\": \"2026-11-18\", \"box\": \"PC\", \"command\": \"old run\", \"quiet\": true"

// a scratch folder holding a copy of the fixture record, `edit` run on each file's text, resealed
// when `reseal`; the record's path
def private record_copy(t : T?; reseal : bool; edit : block<(file : string; var text : string&) : void>) : string {
    var error : string
    let root = create_temp_directory("c2das_speed_record", error)
    t |> equal(error, "")
    let dir = path_join(root, FIXTURE)
    mkdir_rec(path_join(dir, "raw"))
    mkdir_rec(path_join(dir, "prep"))
    for (file in RECORD_FILES) {
        var text = fread(path_join(FIXTURE_DIR, file))
        invoke(edit, file, text)
        fwrite(path_join(dir, file), text)
    }
    if (reseal) {
        let lines = [for (f in RECORD_FILES); "{sha256_file_hex(path_join(dir, f))}  {f}"; where f != "MANIFEST.sha256"]
        fwrite(path_join(dir, "MANIFEST.sha256"), join(lines, "\n") + "\n")
    }
    return dir
}

// a scratch folder of variant files: lua's two with old cells, puredoom's fast with one and its
// readable without a speed section, and quakegeneric's with none; `extra_tier` adds a tier to lua.fast
def private variants_copy(t : T?; extra_tier : string) : string {
    var error : string
    let dir = create_temp_directory("c2das_speed_variants", error)
    t |> equal(error, "")
    let extra = empty(extra_tier) ? "" : ", \"" + extra_tier + "\": 2.0"
    let lua_fast = "\{\"jit\": 1.3, \"aot\": 1.2{extra}\}"
    fwrite(path_join(dir, "lua.fast.json"), KNOBS + "    \"results\": \{\"speed\": \{\"x_native\": {lua_fast}, {OLD_SPEED}\}, \"notes\": \"kept\"\}\n\}\n")
    fwrite(path_join(dir, "lua.readable.json"), KNOBS + "    \"results\": \{\"criteria\": \{\"total\": 80, \"commit\": \"abc\", \"date\": \"2026-11-18\"\}, \"speed\": \{\"x_native\": \{\"interp\": 150, \"jit\": null\}, {OLD_SPEED}\}\}\n\}\n")
    fwrite(path_join(dir, "puredoom.fast.json"), KNOBS + "    \"results\": \{\"speed\": \{\"x_native\": \{\"jit\": 0.9\}, {OLD_SPEED}\}\}\n\}\n")
    fwrite(path_join(dir, "puredoom.readable.json"), KNOBS + "    \"results\": \{\}\n\}\n")
    fwrite(path_join(dir, "quakegeneric.fast.json"), KNOBS + "    \"results\": \{\"notes\": \"no speed\"\}\n\}\n")
    return dir
}

// the texts of every file in `dir`, by name
def private texts_of(dir : string) : table<string; string> {
    var texts : table<string; string>
    dir(dir) $(name) {
        if (ends_with(name, ".json")) {
            texts[name] = fread(path_join(dir, name))
        }
    }
    return <- texts
}

// the speed section of the variant file `dir/name`, read as the publisher reads it
def private speed_of(t : T?; dir, name : string) : SpeedResult {
    var error : string
    var v <- read_variant(path_join(dir, name), error)
    t |> equal(error, "", name)
    return <- v.results.speed
}

// the refusal `speed_from_record` gives the record `record`, every variant file left as it was
def private refusal_of(t : T?; record : string; extra_tier : string) : string {
    let variants = variants_copy(t, extra_tier)
    let before <- texts_of(variants)
    var report : array<string>
    var error : string
    speed_from_record(record, variants, report, error)
    let after <- texts_of(variants)
    for (name, text in keys(before), values(before)) {
        t |> equal(after?[name] ?? "", text, "{name} written by a refused run")
    }
    return error
}

def private near(t : T?; value, expected : double; what : string) {
    t |> success(abs(value - expected) < 1e-12lf, "{what}: {value} is not {expected}")
}

[test]
def test_rewrites_speed(t : T?) {
    t |> run("the fixture record rewrites results.speed of each variant it has arms for, every other byte kept") @(t : T?) {
        let record = record_copy(t, false) $(file; var text) {
            pass
        }
        let variants = variants_copy(t, "")
        let before <- texts_of(variants)
        var report : array<string>
        var error : string
        speed_from_record(record, variants, report, error)
        t |> equal(error, "")
        let fast = speed_of(t, variants, "lua.fast.json")
        near(t, fast.x_native?["jit"] ?? 0.0lf, sqrt(1.2lf * 1.25lf), "lua fast jit")
        near(t, fast.x_native?["aot"] ?? 0.0lf, sqrt(1.1lf * 1.2lf), "lua fast aot")
        t |> equal(length(fast.x_native), 2)
        near(t, fast.noise, sqrt(1.01lf * 0.99lf), "lua noise")
        var placed : array<double>
        get(fast.placement, "aot") $(ratios) {
            placed := ratios
        }
        t |> equal(length(placed), 2)
        near(t, placed[0], sqrt(1.0lf * 1.1lf), "placed1")
        near(t, placed[1], sqrt(1.2lf * 1.3lf), "placed2")
        t |> equal(fast.over, "the work time each run measured inside its process over the native build's (arm `lua-native`), median of 5 runs (interp 3), geometric mean over the workloads lua-fib and lua-nbody")
        t |> equal(fast.commit, "0123456789abcdef0123456789abcdef01234567")
        t |> equal(fast.date, "2026-12-08")
        t |> equal(fast.box, "PC")
        t |> equal(fast.record, FIXTURE)
        t |> equal(fast.command, "HEAVY_EXCL_REASON=deliverable:fixture heavy --exclusive --label ab-fixture -- bench-ab run --heavy-label ab-fixture {FIXTURE}/plan.json")
        let readable = speed_of(t, variants, "lua.readable.json")
        near(t, readable.x_native?["interp"] ?? 0.0lf, sqrt(160.0lf * 150.0lf), "lua readable interp")
        t |> equal(length(readable.placement), 0)
        let doom = speed_of(t, variants, "puredoom.readable.json")
        near(t, doom.x_native?["jit"] ?? 0.0lf, 1.25lf, "puredoom readable jit, a section put in")
        t |> equal(doom.over, "the wall time of each run over the native build's (arm `doom-native`), median of 5 runs (interp 3), on the workload doom-demo1")
        t |> equal(doom.noise, 0.0lf)
        // lua's native build log holds the native-compiler check's line, doom's (an older record's) does not
        t |> equal(fast.native_compiler, "clang version 22.1.8 (https://github.com/llvm/llvm-project ca7933e47d3a3451d81e72ac174dcb5aa28b59d1)")
        t |> equal(readable.native_compiler, fast.native_compiler)
        t |> equal(doom.native_compiler, "")
        let after <- texts_of(variants)
        t |> success(find(after?["lua.fast.json"] ?? "", "\"native_compiler\": \"clang version 22.1.8 ") >= 0, after?["lua.fast.json"] ?? "")
        t |> success(find(after?["puredoom.fast.json"] ?? "", "native_compiler") < 0, after?["puredoom.fast.json"] ?? "")
        t |> equal(after?["quakegeneric.fast.json"] ?? "", before?["quakegeneric.fast.json"] ?? "")
        for (name in ["lua.fast.json", "lua.readable.json", "puredoom.fast.json"]) {
            t |> success(starts_with(after?[name] ?? "", KNOBS), "{name} keeps its knobs")
        }
        t |> success(ends_with(after?["lua.fast.json"] ?? "", ", \"notes\": \"kept\"\}\n\}\n"), "lua.fast keeps its notes")
        t |> success(find(after?["lua.readable.json"] ?? "", "\"criteria\": \{\"total\": 80, \"commit\": \"abc\", \"date\": \"2026-11-18\"\}, \"speed\"") >= 0, "lua.readable keeps its criteria")
        t |> success(has_value(report, "puredoom.fast.json: jit: 0.9 -> 0.75"), join(report, "\n"))
    }
    t |> run("a second run over the same record changes nothing") @(t : T?) {
        let record = record_copy(t, false) $(file; var text) {
            pass
        }
        let variants = variants_copy(t, "")
        var report, again : array<string>
        var error : string
        speed_from_record(record, variants, report, error)
        let first <- texts_of(variants)
        speed_from_record(record, variants, again, error)
        t |> equal(error, "")
        let second <- texts_of(variants)
        for (name, text in keys(first), values(first)) {
            t |> equal(second?[name] ?? "", text, name)
        }
        t |> equal(join(again, "\n"), "lua.fast.json: unchanged\nlua.readable.json: unchanged\npuredoom.fast.json: unchanged\npuredoom.readable.json: unchanged")
    }
}

[test]
def test_record_refusals(t : T?) {
    t |> run("an unsealed record, a changed file, a file outside the manifest") @(t : T?) {
        let unsealed = record_copy(t, false) $(file; var text) {
            pass
        }
        remove(path_join(unsealed, "MANIFEST.sha256"))
        t |> success(find(refusal_of(t, unsealed, ""), "not sealed") >= 0)
        let changed = record_copy(t, false) $(file; var text) {
            if (file == "summary.json") {
                text = replace(text, "1.25", "1.15")
            }
        }
        t |> equal(refusal_of(t, changed, ""), "{FIXTURE}: MISMATCH, summary.json is not the file MANIFEST.sha256 lists")
        let extra = record_copy(t, false) $(file; var text) {
            pass
        }
        fwrite(path_join(extra, "raw/late.txt"), "x")
        t |> equal(refusal_of(t, extra, ""), "{FIXTURE}: MISMATCH, raw/late.txt is not in MANIFEST.sha256")
    }
    t |> run("a rough record, a run not quiet, a published cell with an invalid run") @(t : T?) {
        let rough = record_copy(t, true) $(file; var text) {
            if (file == "env.json") {
                text = replace(text, "\"rough\": false", "\"rough\": true")
            }
        }
        t |> equal(refusal_of(t, rough, ""), "{FIXTURE}: a ROUGH record, not an exclusive run")
        let loud = record_copy(t, true) $(file; var text) {
            if (file == "summary.json") {
                text = replace(text, "\"quiet: heavy", "\"NOT quiet: heavy")
            }
        }
        t |> success(starts_with(refusal_of(t, loud, ""), "{FIXTURE}: not a quiet exclusive run"))
        let invalid = record_copy(t, true) $(file; var text) {
            if (file == "summary.json") {
                let at = find(text, "\"lua-fast-jit\"")
                let zero = at + find(slice(text, at), "\"invalid\": 0")
                text = slice(text, 0, zero) + "\"invalid\": 1" + slice(text, zero + length("\"invalid\": 0"))
            }
        }
        t |> equal(refusal_of(t, invalid, ""), "the cell lua-fib x lua-fast-jit has invalid runs, was unfit at prep or has no number")
    }
    t |> run("a variant file with a speed number the record has no cell for") @(t : T?) {
        let record = record_copy(t, false) $(file; var text) {
            pass
        }
        t |> equal(refusal_of(t, record, "exe"), "lua.fast.json: `results.speed.x_native.exe` has a number the record has no cell for")
    }
}

[test]
def test_record_source_line(t : T?) {
    t |> run("a speed section from a record names the record, the native twin and the placement relinks") @(t : T?) {
        var s = SpeedResult(over = "the work time", commit = "0123456789abcdef", date = "2026-12-08", box = "PC", command = "bench-ab run x", record = FIXTURE, noise = 1.003lf)
        s.placement["aot"] <- [1.113lf, 1.194lf]
        t |> equal(speed_source("fast", s, s.commit), "- `fast/` speed: bench-ab record `{FIXTURE}`, the work time, at c2das-re `0123456789ab` (2026-12-08) on PC, `bench-ab run x`, an exclusive run on a quiet machine. In the same run the native build against itself measured 1.003 x native. AOT: the same compiled code, relinked with only the placement of its code changed, ran at 1.11 and 1.19 x native in the same run.")
        s.record = ""
        t |> equal(speed_source("fast", s, s.commit), "- `fast/` speed: its search, the work time, at c2das-re `0123456789ab` (2026-12-08) on PC, `bench-ab run x`, an exclusive run on a quiet machine.")
    }
}

[test]
def test_earlier_record(t : T?) {
    t |> run("an old-style build log proves the compiler it printed; a log that prints none proves nothing") @(t : T?) {
        t |> equal(proven_compiler(EARLIER_DIR, "lua-native"), OLD_CLANG)
        t |> equal(proven_compiler(EARLIER_DIR, "binjgb-native"), "")
        t |> equal(proven_compiler(EARLIER_DIR, "doom-native"), "")
        t |> equal(proven_compiler(FIXTURE_DIR, "lua-native"), "clang version 22.1.8 (https://github.com/llvm/llvm-project ca7933e47d3a3451d81e72ac174dcb5aa28b59d1)")
    }
    t |> run("--earlier-record writes the earlier compiler only where it is proven, differs and the replaced cells are that record's") @(t : T?) {
        let record = record_copy(t, false) $(file; var text) {
            pass
        }
        for (earlier in [EARLIER_DIR, EARLIER_DIR + "/"]) {
            let variants = variants_copy(t, "")
            with_old_record(variants, "lua.fast.json", "earlier-db6cc23f")
            with_old_record(variants, "lua.readable.json", "ports-2026-11-other-0123abcd")
            var inscope report : array<string>
            var error : string
            speed_from_record(record, variants, report, error, earlier)
            t |> equal(error, "")
            let fast = speed_of(t, variants, "lua.fast.json")
            t |> equal(fast.native_compiler_before, OLD_CLANG, earlier)
            t |> equal(fast.native_record_before, "earlier-db6cc23f", earlier)
            // lua.readable's replaced cells came from another record: no clause about them
            let readable = speed_of(t, variants, "lua.readable.json")
            t |> equal(readable.native_compiler_before, "")
            t |> equal(readable.native_record_before, "")
            t |> success(find(fread(path_join(variants, "lua.readable.json")), "_before") < 0, "lua.readable.json")
            let doom = speed_of(t, variants, "puredoom.readable.json")
            t |> equal(doom.native_compiler_before, "")
            t |> equal(doom.native_record_before, "")
        }
        // replaced cells from no record at all (a search's): no clause
        let unnamed = variants_copy(t, "")
        var report : array<string>
        var error : string
        speed_from_record(record, unnamed, report, error, EARLIER_DIR)
        t |> equal(error, "")
        t |> equal(speed_of(t, unnamed, "lua.fast.json").native_compiler_before, "")
        // the record as its own earlier record: the same compiler, nothing written
        let again = variants_copy(t, "")
        with_old_record(again, "lua.fast.json", FIXTURE)
        speed_from_record(record, again, report, error, FIXTURE_DIR)
        t |> equal(error, "")
        t |> equal(speed_of(t, again, "lua.fast.json").native_compiler_before, "")
    }
    t |> run("an earlier record whose clang line ends in a carriage return names the same compiler: nothing written") @(t : T?) {
        let record = record_copy(t, false) $(file; var text) {
            pass
        }
        let earlier = sealed_log_record(t, "earlier-crlf", "lua-native", "clang version 22.1.8\r\nbuilt\r\n")
        let variants = variants_copy(t, "")
        with_old_record(variants, "lua.fast.json", "earlier-crlf")
        var report : array<string>
        var error : string
        speed_from_record(record, variants, report, error, earlier)
        t |> equal(error, "")
        t |> equal(speed_of(t, variants, "lua.fast.json").native_compiler_before, "")
    }
}

// `name` in `dir` with its old speed section naming the bench-ab record `old_record`
def private with_old_record(dir, name, old_record : string) {
    let path = path_join(dir, name)
    fwrite(path, replace(fread(path), "\"quiet\": true", "\"quiet\": true, \"record\": \"{old_record}\""))
}

// a scratch sealed record `name` holding only the build log `prep/build-<arm>-1.log` of text `log`; its path
def private sealed_log_record(t : T?; name, arm, log : string) : string {
    var error : string
    let root = create_temp_directory("c2das_speed_earlier", error)
    t |> equal(error, "")
    let dir = path_join(root, name)
    mkdir_rec(path_join(dir, "prep"))
    let rel = "prep/build-{arm}-1.log"
    fwrite(path_join(dir, rel), log)
    fwrite(path_join(dir, "MANIFEST.sha256"), "{sha256_file_hex(path_join(dir, rel))}  {rel}\n")
    return dir
}

[test]
def test_proof_lines(t : T?) {
    t |> run("only a clang --version first line proves a compiler: `clang version`, `Ubuntu clang version`, alone or after the check's OK") @(t : T?) {
        for (line in ["clang version 22.1.8 (https://github.com/llvm/llvm-project ca7933e47d3a)", "Ubuntu clang version 18.1.8 (++20240731024944)"]) {
            t |> equal(proven_compiler(sealed_log_record(t, "r", "a-native", "{line}\n"), "a-native"), line)
            t |> equal(proven_compiler(sealed_log_record(t, "r", "a-native", "native-clang: OK {line}\n"), "a-native"), line)
        }
        t |> equal(proven_compiler(sealed_log_record(t, "r", "a-native", "clang version 22.1.8\r\n"), "a-native"), "clang version 22.1.8")
    }
    t |> run("a line that only mentions a clang version proves nothing") @(t : T?) {
        for (line in ["warning: clang version 22.1.8 required", "ccache: clang version 22.1.8", "FAIL: clang version 18.1.8 (x)", "native-clang: FAIL /w/x: built by clang version 18.1.8", "native-clang: FAIL clang version 18.1.8 (x)", "Apple clang version 15.0.0 (clang-1500)"]) {
            t |> equal(proven_compiler(sealed_log_record(t, "r", "a-native", "{line}\n"), "a-native"), "", line)
        }
    }
}
