options gen2

require strings
require daslib/strings_boost
require daslib/fio
require daslib/json_boost
require daslib/sha_256
require variants
require ../perf/boxes.das

//! The speed cells of the variant files read from a sealed bench-ab record
//! (`ARCHITECTURE_VARIANTS.md` section 6): `results.speed` of every variant file the record has
//! arms for is rewritten from the record's `summary.json`, `plan.json` and `env.json`, every other
//! byte of the file kept. Run from the repository root:
//! `daslang ports/speed_from_record.das -- --speed-from <record> [--variants <dir>]`.

//! the record's arm prefix of a program published under another name
let RECORD_PROGRAMS <- {"doom" => "puredoom"}

//! the file of a sealed record listing the sha256 of every other file
let MANIFEST = "MANIFEST.sha256"

// the sha256 of the file `path`, the empty input's for an empty file
def private file_sha256(path : string) : string {
    let hex = sha256_file_hex(path)
    return empty(hex) ? sha256_hex("") : hex
}

// every file under `dir`, as paths relative to it, into `files`
def private record_files(dir, rel : string; var files : array<string>) {
    var names : array<string>
    dir(path_join(dir, rel)) $(name) {
        if (name != "." && name != "..") {
            names |> push(name)
        }
    }
    for (name in names) {
        let sub = empty(rel) ? name : "{rel}/{name}"
        if (stat(path_join(dir, sub)).is_dir) {
            record_files(dir, sub, files)
        } else {
            files |> push(sub)
        }
    }
}

//! Whether the record `dir` is sealed and unchanged: its `MANIFEST.sha256` lists every other file
//! of the record with the sha256 the file has now. `error` names the first file that differs.
def verify_manifest(dir : string; var hashes : table<string; string>; var error : string&) {
    let manifest = path_join(dir, MANIFEST)
    if (!stat(manifest).is_reg) {
        error = "{base_name(dir)}: no {MANIFEST}, the record is not sealed"
        return
    }
    for (line in split(fread(manifest), "\n")) {
        if (empty(line)) {
            continue
        }
        let at = find(line, "  ")
        let rel = at > 0 ? slice(line, at + 2) : ""
        if (at != 64 || empty(rel) || starts_with(rel, "/") || find(rel, "..") >= 0) {
            error = "{base_name(dir)}: {MANIFEST} has a line that is no `<sha256>  <file>`: {line}"
            return
        }
        hashes[rel] = slice(line, 0, at)
    }
    var files : array<string>
    record_files(dir, "", files)
    for (rel in files) {
        if (rel != MANIFEST && !key_exists(hashes, rel)) {
            error = "{base_name(dir)}: MISMATCH, {rel} is not in {MANIFEST}"
            return
        }
    }
    for (rel, hex in keys(hashes), values(hashes)) {
        if (!stat(path_join(dir, rel)).is_reg || file_sha256(path_join(dir, rel)) != hex) {
            error = "{base_name(dir)}: MISMATCH, {rel} is not the file {MANIFEST} lists"
            return
        }
    }
}

// the JSON file `name` of the record `dir`; null with `error` set when it does not parse
def private record_json(dir, name : string; var error : string&) : JsonValue? {
    if (!empty(error)) {
        return null
    }
    var parse_error : string
    var js = read_json(fread(path_join(dir, name)), parse_error)
    if (js == null || !empty(parse_error)) {
        error = "{base_name(dir)}: {name} is no JSON: {parse_error}"
    }
    return js
}

//! the line the plans' native-compiler check prints in a native arm's build log when the arm's
//! binary is the pinned clang's, the compiler's first `--version` line after it
let NATIVE_CHECK_PASS = "native-clang: OK "

// every line of the build logs of the arm `arm` of the record `dir` (`prep/build-<arm>-<i>.log`, from 1 on),
// without the white space it ends in (a CRLF log's carriage return)
def private arm_log_lines(dir, arm : string) : array<string> {
    var lines : array<string>
    var i = 1
    var log = path_join(dir, "prep/build-{arm}-{i}.log")
    while (fexist(log)) {
        lines |> push_from([for (line in split(fread(log), "\n")); strip_right(line)])
        i++
        log = path_join(dir, "prep/build-{arm}-{i}.log")
    }
    return <- lines
}

// the compiler the native-compiler check passed in a build log of the arm `arm` of the record `dir`,
// "" when no log of the arm holds the check's line
def private checked_compiler(dir, arm : string) : string {
    for (line in arm_log_lines(dir, arm)) {
        if (starts_with(line, NATIVE_CHECK_PASS)) {
            return slice(line, length(NATIVE_CHECK_PASS))
        }
    }
    return ""
}

//! the starts of a clang `--version` first line: the pinned clang's and the Ubuntu package's
let CLANG_VERSION_STARTS <- ["clang version ", "Ubuntu clang version "]

// the version a clang `--version` first line names (`clang version 22.1.8 (...)` gives `22.1.8`), ""
// for a line that does not start as one (`CLANG_VERSION_STARTS`)
def private clang_version_of(line : string) : string {
    for (start in CLANG_VERSION_STARTS) {
        if (starts_with(line, start)) {
            let rest = slice(line, length(start))
            let space = find(rest, " ")
            return space < 0 ? rest : slice(rest, 0, space)
        }
    }
    return ""
}

//! The compiler the build logs of the arm `arm` of the record `dir` (`prep/build-<arm>-<i>.log`)
//! prove built it: the one `--version` first line of a clang those logs hold (the native-compiler
//! check's `native-clang: OK` line, or the line a build printed itself, as the old plans' Lua native
//! build did with `clang --version | head -1`); "" when they hold none, or two that differ.
def proven_compiler(dir, arm : string) : string {
    var found : string
    for (line in arm_log_lines(dir, arm)) {
        let text = starts_with(line, NATIVE_CHECK_PASS) ? slice(line, length(NATIVE_CHECK_PASS)) : line
        if (empty(clang_version_of(text))) {
            continue
        }
        if (!empty(found) && found != text) {
            return ""
        }
        found = text
    }
    return found
}

// a string member of `js` at `keys`, "" when one is missing
def private text_at(js : JsonValue const?; keys : array<string>; depth : int = 0) : string {
    if (depth == length(keys)) {
        return js is _string ? js ?? "" : ""
    }
    return text_at(js?[keys[depth]], keys, depth + 1)
}

// a number member of `js`, 0 when missing or no number
def private number_of(js : JsonValue const?) : double => js is _longint ? double(js.value as _longint) : js is _number ? js.value as _number : 0.0lf

// the workloads, metric and reference of the arm `arm` of `plan`, as the sentence `over` states them
def private over_sentence(plan, arm : JsonValue const?) : string {
    let names <- [for (w in arm?["workloads"] as _array); w ?? ""]
    var kind = text_at(plan, ["metric", "kind"])
    var reference = text_at(plan, ["reference_arm"])
    for (w in plan?["workloads"] as _array) {
        if (text_at(w, ["name"]) == names[0]) {
            kind = key_exists(w, "metric") ? text_at(w, ["metric", "kind"]) : kind
            reference = key_exists(w, "reference_arm") ? text_at(w, ["reference_arm"]) : reference
        }
    }
    let what = kind == "wall" ? "the wall time of each run" : "the work time each run measured inside its process"
    var lanes <- [for (lane, n in keys(plan?["samples_by_lane"] as _object), values(plan?["samples_by_lane"] as _object)); "{lane} {int(number_of(n))}"]
    sort(lanes)
    let samples = "median of {int(number_of(plan?["samples"]))} runs" + (empty(lanes) ? "" : " ({join(lanes, ", ")})")
    let over = length(names) == 1 ? "on the workload {names[0]}" : "geometric mean over the workloads {and_list(names)}"
    return "{what} over the native build's (arm `{reference}`), {samples}, {over}"
}

// the geometric mean of x reference the summary gives the arm `name`, 0 with `error` set when any
// of the arm's cells has an invalid run, was unfit, or has no number
def private arm_ratio(summary, arm : JsonValue const?; name : string; var error : string&) : double {
    for (w in arm?["workloads"] as _array) {
        let cell = summary?["cells"]?[w ?? ""]?[name]
        if (empty(error) && (cell == null || number_of(cell?["invalid"]) != 0.0lf || !(cell?["fit"] ?? false) || number_of(cell?["x_ref"]) <= 0.0lf)) {
            error = "the cell {w ?? ""} x {name} has invalid runs, was unfit at prep or has no number"
        }
    }
    let mean = summary?["geomean"]?[name]
    if (empty(error) && (number_of(mean?["k"]) != number_of(mean?["n"]) || number_of(mean?["geomean_x_ref"]) <= 0.0lf)) {
        error = "the arm {name} has no geometric mean over all of its workloads"
    }
    return empty(error) ? number_of(mean?["geomean_x_ref"]) : 0.0lf
}

// the record's run checks: not rough, quiet under an exclusive heavy job, the plan the summary's
def private run_refusal(name : string; plan, env, summary : JsonValue const?; hashes : table<string; string>) : string {
    let plan_sha = text_at(summary, ["plan_sha256"])
    if (plan_sha != (hashes?["plan.json"] ?? "") || name != "{text_at(plan, ["id"])}-{slice(plan_sha, 0, 8)}") {
        return "{name}: the record's folder, plan.json and summary.json's plan_sha256 name different plans"
    }
    let rough = env?["run"]?["rough"]
    if (!(rough is _bool) || (rough ?? true)) {
        return "{name}: a ROUGH record, not an exclusive run"
    }
    if (!starts_with(text_at(summary, ["quiet"]), "quiet: ") || empty(text_at(env, ["run", "heavy", "exclusive_log_line"]))) {
        return "{name}: not a quiet exclusive run: {text_at(summary, ["quiet"])}"
    }
    return ""
}

// the command that ran the record `name`, without a path of the machine
def private run_command(name : string; env : JsonValue const?) : string {
    let job = text_at(env, ["run", "heavy", "label"])
    let reason = text_at(env, ["run", "heavy", "env", "HEAVY_EXCL_REASON"])
    let prefix = empty(reason) ? "" : "HEAVY_EXCL_REASON={reason} "
    return "{prefix}heavy --exclusive --label {job} -- bench-ab run --heavy-label {job} {name}/plan.json"
}

//! Reads the record `dir` into the speed section of each variant it has arms for, keyed
//! `<program>.<variant>`; `error` names the first refusal: a record not sealed or whose manifest does
//! not verify, a ROUGH record, a run not quiet or not exclusive, a cell it would publish with an
//! invalid run.
[arch(at="ARCHITECTURE_VARIANTS.md#speed-from-record")]
def read_record(dir : string; var error : string&; earlier : string = "") : table<string; SpeedResult> {
    var speeds : table<string; SpeedResult>
    var hashes : table<string; string>
    verify_manifest(dir, hashes, error)
    let name = base_name(dir)
    var plan = record_json(dir, "plan.json", error)
    let env = record_json(dir, "env.json", error)
    var summary = record_json(dir, "summary.json", error)
    if (empty(error)) {
        error = run_refusal(name, plan, env, summary, hashes)
    }
    if (empty(error) && !empty(earlier)) {
        var earlier_hashes : table<string; string>
        verify_manifest(earlier, earlier_hashes, error)
    }
    if (!empty(error)) {
        return <- speeds
    }
    for (arm in plan?["arms"] as _array) {
        let arm_name = text_at(arm, ["name"])
        if (text_at(arm, ["lane"]) != "native" || !ends_with(arm_name, "-native")) {
            continue
        }
        let prefix = slice(arm_name, 0, length(arm_name) - length("-native"))
        let program = RECORD_PROGRAMS?[prefix] ?? prefix
        let twin = summary?["geomean"]?["{prefix}-native-twin"]
        for (vname in VARIANT_NAMES) {
            var s : SpeedResult
            for (other in plan?["arms"] as _array) {
                let other_name = text_at(other, ["name"])
                for (tier in SPEED_TIERS) {
                    if (other_name == "{prefix}-{vname}-{tier}") {
                        s.x_native[tier] = arm_ratio(summary, other, other_name, error)
                    } elif (starts_with(other_name, "{prefix}-{vname}-{tier}-placed")) {
                        s.placement[tier] |> push(arm_ratio(summary, other, other_name, error))
                    }
                }
            }
            if (empty(s.x_native)) {
                continue
            }
            s.over = over_sentence(plan, arm)
            s.commit = text_at(env, ["prep", "tree_commit"])
            s.date = slice(text_at(env, ["run", "start_date"]), 0, 10)
            s.box = box_of(text_at(env, ["prep", "cpu"]))
            s.command = run_command(name, env)
            s.quiet = true
            s.record = name
            s.noise = number_of(twin?["geomean_x_ref"])
            s.native_compiler = checked_compiler(dir, arm_name)
            let before = empty(earlier) || empty(s.native_compiler) ? "" : proven_compiler(earlier, arm_name)
            if (!empty(before) && clang_version_of(before) != clang_version_of(s.native_compiler)) {
                s.native_compiler_before = before
                s.native_record_before = base_name(earlier)
            }
            speeds["{program}.{vname}"] <- s
        }
    }
    return <- speeds
}

// a number as the variant files write it: every digit the double needs
def private number_text(x : double) : string => fmt(":.17g", x)

//! The `results.speed` object `s` as one line of JSON, its members in `SPEED_RESULT_KEYS` order.
def speed_json(s : SpeedResult) : string {
    let tiers = [for (t in SPEED_TIERS); "\"{t}\": {number_text(s.x_native?[t] ?? 0.0lf)}"; where key_exists(s.x_native, t)]
    var members <- ["\"x_native\": \{{join(tiers, ", ")}\}"]
    members |> push_from([for (key, value in ["over", "commit", "date", "box", "command"], [s.over, s.commit, s.date, s.box, s.command]); "\"{key}\": {write_json(JV(value))}"])
    members |> push("\"quiet\": true")
    members |> push("\"record\": {write_json(JV(s.record))}")
    if (s.noise > 0.0lf) {
        members |> push("\"noise\": {number_text(s.noise)}")
    }
    var placed : array<string>
    placed |> reserve(length(SPEED_TIERS))
    for (t in SPEED_TIERS) {
        get(s.placement, t) $(ratios) {
            placed |> push("\"{t}\": [{join([for (x in ratios); number_text(x)], ", ")}]")
        }
    }
    if (!empty(placed)) {
        members |> push("\"placement\": \{{join(placed, ", ")}\}")
    }
    for (key, value in ["native_compiler", "native_compiler_before", "native_record_before"], [s.native_compiler, s.native_compiler_before, s.native_record_before]) {
        if (!empty(value)) {
            members |> push("\"{key}\": {write_json(JV(value))}")
        }
    }
    return "\{{join(members, ", ")}\}"
}

// the index after the JSON value of `codes` starting at `at` (a string, an object, an array or a scalar)
def private value_end(codes : array<int>; at : int) : int {
    let first = codes[at]
    var i = at + 1
    if (first == '"') {
        while (i < length(codes) && codes[i] != '"') {
            i += codes[i] == '\\' ? 2 : 1
        }
        return i + 1
    }
    if (first == '{' || first == '[') {
        var depth = 1
        while (i < length(codes) && depth > 0) {
            let c = codes[i]
            if (c == '"') {
                i = value_end(codes, i)
                continue
            }
            depth += c == '{' || c == '[' ? 1 : c == '}' || c == ']' ? -1 : 0
            i++
        }
        return i
    }
    while (i < length(codes) && codes[i] != ',' && codes[i] != '}' && codes[i] != ']' && !is_white_space(codes[i])) {
        i++
    }
    return i
}

// the index of the first code at or after `at` that is no white space
def private skip_space(codes : array<int>; at : int) : int {
    var i = at
    while (i < length(codes) && is_white_space(codes[i])) {
        i++
    }
    return i
}

// whether the codes from `at` to `end` are the codes of `key`
def private codes_are(codes : array<int>; at, end : int; key : array<int>) : bool {
    if (end - at != length(key)) {
        return false
    }
    for (c, i in key, count()) {
        if (codes[at + i] != c) {
            return false
        }
    }
    return true
}

// the start and end of the value of member `key` of the object whose `{` is at `open`; -1 when none
def private member_span(codes : array<int>; open : int; key : string) : int2 {
    let key_codes <- [for (c in key); c]
    var i = skip_space(codes, open + 1)
    while (i < length(codes) && codes[i] == '"') {
        let key_end = value_end(codes, i)
        let value_at = skip_space(codes, skip_space(codes, key_end) + 1)
        let after = value_end(codes, value_at)
        if (codes_are(codes, i + 1, key_end - 1, key_codes)) {
            return int2(value_at, after)
        }
        i = skip_space(codes, after)
        i = i < length(codes) && codes[i] == ',' ? skip_space(codes, i + 1) : length(codes)
    }
    return int2(-1, -1)
}

//! `text`, a variant file, with its `results.speed` replaced by (or, without one, put first in
//! `results` as) `speed`; every other byte kept. "" when the file has no `results` object.
def with_speed(text, speed : string) : string {
    let codes <- [for (c in text); c]
    let results = member_span(codes, skip_space(codes, 0), "results")
    if (results.x < 0 || codes[results.x] != '{') {
        return ""
    }
    let span = member_span(codes, results.x, "speed")
    if (span.x >= 0) {
        return slice(text, 0, span.x) + speed + slice(text, span.y)
    }
    let empty_results = codes[skip_space(codes, results.x + 1)] == '}'
    return slice(text, 0, results.x + 1) + "\"speed\": {speed}" + (empty_results ? "" : ", ") + slice(text, results.x + 1)
}

// the tiers of `old` with a number, as `tier old -> new` against `fresh`; a tier `fresh` has no
// number for, a stale cell, into `error`
def private tier_changes(file : string; old, fresh : SpeedResult; var error : string&) : array<string> {
    var lines : array<string>
    for (tier in SPEED_TIERS) {
        let was = old.x_native?[tier] ?? 0.0lf
        let now = fresh.x_native?[tier] ?? 0.0lf
        if (was > 0.0lf && now <= 0.0lf && empty(error)) {
            error = "{file}: `results.speed.x_native.{tier}` has a number the record has no cell for"
        }
        if (now > 0.0lf) {
            lines |> push("{tier}: " + (was > 0.0lf ? fmt(":.6g", was) : "none") + " -> {fmt(":.6g", now)}")
        }
    }
    return <- lines
}

//! Rewrites `results.speed` of every variant file in `variants_dir` the record `record_dir` has
//! arms for, from the record (`read_record`); writes nothing when anything is refused: the record, a
//! file it would make invalid, or a file with a speed number the record has no cell for (a variant
//! without a speed section and without arms in the record is left as it is). The earlier record's
//! compiler (`earlier`) goes only into a file whose replaced section names that record. `report`
//! gets a line per file and tier, `tier: old -> new`.
[arch(at="ARCHITECTURE_VARIANTS.md#speed-from-record")]
def speed_from_record(record_dir, variants_dir : string; var report : array<string>; var error : string&; earlier : string = "") {
    var speeds <- read_record(record_dir, error, earlier)
    var names : array<string>
    dir(variants_dir) $(name) {
        if (ends_with(name, ".json")) {
            names |> push(name)
        }
    }
    sort(names)
    var writes : array<tuple<string; string>>
    for (name in names) {
        let path = path_join(variants_dir, name)
        var read_error : string
        let old <- read_variant(path, read_error)
        if (!empty(error) || !empty(read_error)) {
            error = empty(error) ? read_error : error
            continue
        }
        let key = "{old.program}.{old.name}"
        if (!key_exists(speeds, key)) {
            if (old.results.has_speed) {
                error = "{name}: a speed section the record {base_name(record_dir)} has no arms for"
            }
            continue
        }
        get(speeds, key) $(var fresh) {
            // the earlier record's compiler is said of the cells replaced only when they are that record's
            if (empty(fresh.native_record_before) || fresh.native_record_before != old.results.speed.record) {
                fresh.native_compiler_before = ""
                fresh.native_record_before = ""
            }
            var inscope changes <- tier_changes(name, old.results.speed, fresh, error)
            let text = fread(path)
            let now = with_speed(text, speed_json(fresh))
            var parse_error : string
            var js = read_json(now, parse_error)
            var check : VariantResults
            if (empty(parse_error)) {
                read_results(js?["results"], name, check, parse_error)
            }
            if ((empty(now) || !empty(parse_error)) && empty(error)) {
                error = "{name}: the rewritten file does not read: {parse_error}"
            }
            report |> push("{name}: " + (now == text ? "unchanged" : join(changes, "; ")))
            if (now != text) {
                writes |> push((path, now))
            }
        }
    }
    if (empty(error)) {
        for (w in writes) {
            fwrite(w._0, w._1)
        }
    }
}

[export]
def main : int {
    let args <- get_command_line_arguments()
    let at = find_index(args, "--speed-from")
    let variants_at = find_index(args, "--variants")
    let earlier_at = find_index(args, "--earlier-record")
    if (at < 0 || at + 1 >= length(args) || (variants_at >= 0 && variants_at + 1 >= length(args)) || (earlier_at >= 0 && earlier_at + 1 >= length(args))) {
        print("usage: daslang ports/speed_from_record.das -- --speed-from <record> [--variants <dir>] [--earlier-record <record>]\n")
        return 2
    }
    var report : array<string>
    var error : string
    speed_from_record(args[at + 1], variants_at >= 0 ? args[variants_at + 1] : VARIANTS_DIR, report, error, earlier_at >= 0 ? args[earlier_at + 1] : "")
    for (line in report) {
        print("{line}\n")
    }
    if (!empty(error)) {
        print("refused, no file written: {error}\n")
        return 1
    }
    return 0
}
