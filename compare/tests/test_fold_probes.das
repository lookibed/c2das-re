options gen2
options stack = 1048576
require dastest/testing_boost public
require strings
require daslib/strings_boost
require daslib/fio
require ../folds/fold_probes.das
require ../../converter/tiers.das

//! `compare/folds/fold_probes.das`: the slices' counts, the emitted C through the pinned clang, the
//! regrouping of a unit by its answers, the verdict and the comparison of two tables.

let WORK = "compare/work/folds/test"

def private ids_of(probes : array<Probe>) : array<string> => [for (p in probes); probe_id(p)]

[test(description = "each family's slice holds a fixed count of distinct ids, and no integer-only site or form takes a floating kernel or leaf")]
def test_slice(t : T?) {
    for (family, want in ["a1", "a3"], [2612, 2878]) {
        var inscope probes <- slice(family)
        t |> equal(length(probes), want)
        var inscope seen <- {for (id in ids_of(probes)); id => true}
        t |> equal(length(seen), want)
    }
    let a3 <- ids_of(slice("a3"))
    t |> success(a3 |> has_value("a3.ll_to_double.double.value.external.literal.none.none"))
    t |> success(!(a3 |> has_value("a3.ll_to_double.double.case_label.external.literal.none.none")))
    t |> success(a3 |> has_value("a3.ll_to_double.double.case_label.external.literal.none.constant_p"))
    t |> success(!(a3 |> has_value("a3.in_max.int.double.if.external.enum_constant.none.none")))
    t |> success(a3 |> has_value("a3.neg_one.unsigned_short.double.case_label.external.literal.none.constant_p_inner"))
    t |> success(a3 |> has_value("a3.neg_one_half.unsigned.double.enumerator.external.literal.none.inner"))
    t |> success(a3 |> has_value("a3.in_max.int.double.static_assert.external.literal.none.constant_p_inner"))
    t |> success(!(a3 |> has_value("a3.in_max.unsigned.double.enumerator.external.literal.none.inner")))
    t |> success(!(a3 |> has_value("a3.neg_one_half.unsigned.double.value.external.literal.none.inner")))
    t |> success(a3 |> has_value("a3.int_to_float.float.case_label.external.literal.none.constant_p_inner"))
    t |> success(!(a3 |> has_value("a3.int_to_float.float.case_label.external.literal.none.inner")))
    t |> success(!(ids_of(slice("a1")) |> has_value("a1.add_in.int.if.external.literal.none.inner")))
    t |> success(ids_of(slice("a1")) |> has_value("a1.add_ovf.int.if.external.enum_constant.none.none"))
    t |> success(!(ids_of(slice("a1")) |> has_value("a1.add_in.int.if.external.enum_constant.upward_file.none")))
}

[test(description = "the selection takes every probe of the named families with no filter, and only the ids holding the filter with one")]
def test_select_probes(t : T?) {
    t |> equal(length(select_probes(["a1", "a3"], "")), 2612 + 2878)
    t |> equal(length(select_probes(["a3"], "")), 2878)
    let some <- select_probes(["a1"], "a1.add_ovf.int.if.external")
    t |> equal(length(some), 26)
    for (id in ids_of(some)) {
        t |> success(find(id, "a1.add_ovf.int.if.external") >= 0, id)
    }
}

[test(description = "a unit of probes over every site, linkage, form and mode builds with the pinned clang and answers a value for each")]
def test_native_unit(t : T?) {
    mkdir_rec(WORK)
    let probes <- [for (p in slice("a1")); p; where p.kcase.name == "add_in" && p.mode == 0]
    t |> success(length(probes) > 40)
    let path = get_full_file_name(path_join(WORK, "unit.c"))
    fopen(path, "wb") $(f) {
        fwrite(f, unit_c(probes))
    }
    let res <- native_unit(path)
    t |> success(!res.failed, res.text)
    for (id in ids_of(probes)) {
        t |> success(key_exists(res.values, id), id)
    }
    t |> equal(res.ending, "exit 0")
    fopen(path, "wb") $(f) {
        fwrite(f, "int main(void) \{ return x; \}\n")
    }
    let bad <- native_unit(path)
    t |> success(bad.failed)
    t |> equal(bad.text, "rejects: use of undeclared identifier 'x'")
    t |> equal(bad.line, 1)
}

// a stand-in run: a unit not named `.c` or holding `refused` builds to nothing, naming the line of
// `refused` when `locate`; one holding `mute` prints nothing; a run stops before `stops`
def private fake_run(refused, stops : string; mute : string = ""; locate : bool = false) : lambda<(c_path : string) : UnitRun> {
    return @(c_path : string) : UnitRun {
        var res : UnitRun
        if (!(c_path |> ends_with(".c"))) {
            res.failed = true
            res.text = "not a C file: {c_path}"
            return <- res
        }
        let text = fread(c_path)
        let refused_at = empty(refused) ? -1 : find(text, "\"{refused}\"")
        if (refused_at >= 0) {
            res.failed = true
            res.text = "refuses: {refused}"
            res.line = locate ? length(split(slice(text, 0, refused_at), "\n")) : 0
            return <- res
        }
        res.ending = "exit 7"
        if (!empty(mute) && find(text, "\"{mute}\"") >= 0) {
            return <- res
        }
        for (ln in split(text, "\n")) {
            let at = find(ln, "%lld\\n\", \"")
            if (at >= 0) {
                let id = split(slice(ln, at + 10), "\"")[0]
                if (id == stops) {
                    return <- res
                }
                res.values[id] = "v 1"
            }
        }
        return <- res
    }
}

[test(description = "a unit that builds to nothing runs the probe its diagnostic's line names alone, and with no line is halved down to the probe it refuses; so is a unit whose run prints nothing; a run that stops answers its first silent probe alone and reruns the rest")]
def test_answer_group(t : T?) {
    mkdir_rec(WORK)
    let all <- [for (p in slice("a1")); p; where p.kcase.name == "neg_in" && p.mode == 0]
    let probes <- [for (p, i in all, count()); p; where i < 6]
    let ids <- ids_of(probes)
    var answers : table<string; string>
    answer_group(probes, get_full_file_name(path_join(WORK, "g.c")), fake_run(ids[3], ""), answers)
    t |> equal(answers[ids[3]], "refuses: {ids[3]}")
    t |> equal(answers[ids[0]], "v 1")
    t |> equal(answers[ids[5]], "v 1")
    var located : table<string; string>
    let isolated = path_join(WORK, "ll.c")
    let split_half = path_join(WORK, "la.c")
    remove(isolated)
    remove(split_half)
    answer_group(probes, get_full_file_name(path_join(WORK, "l.c")), fake_run(ids[3], "", "", true), located)
    t |> equal(located[ids[3]], "refuses: {ids[3]}")
    t |> equal(located[ids[2]], "v 1")
    t |> equal(length(located), 6)
    t |> success(stat(isolated).is_reg)
    t |> success(!stat(split_half).is_reg)
    var stopped : table<string; string>
    answer_group(probes, get_full_file_name(path_join(WORK, "s.c")), fake_run("", ids[2]), stopped)
    t |> equal(stopped[ids[2]], "exit 7")
    t |> equal(stopped[ids[1]], "v 1")
    t |> equal(stopped[ids[3]], "v 1")
    t |> equal(length(stopped), 6)
    var mute : table<string; string>
    let halved = path_join(WORK, "ma.c")
    let chained = path_join(WORK, "ms.c")
    remove(halved)
    remove(chained)
    answer_group(probes, get_full_file_name(path_join(WORK, "m.c")), fake_run("", "", ids[4]), mute)
    t |> success(stat(halved).is_reg)
    t |> success(!stat(chained).is_reg)
    t |> equal(mute[ids[4]], "exit 7")
    t |> equal(mute[ids[0]], "v 1")
    t |> equal(mute[ids[5]], "v 1")
}

[test(description = "units hold one mode each, at most the group size, and a probe marked alone stands in a unit of its own")]
def test_group_units(t : T?) {
    let probes <- [for (p in slice("a1")); p; where p.kcase.name == "add_in" && (p.mode == 0 || p.mode == 1)]
    let single = probe_id(probes[1])
    let alone <- {single => true}
    let units <- group_units(probes, 5, alone)
    var total = 0
    var single_alone = false
    for (u in units) {
        t |> success(length(u) <= 5)
        for (p in u) {
            t |> equal(p.mode, u[0].mode)
        }
        total += length(u)
        single_alone ||= length(u) == 1 && probe_id(u[0]) == single
    }
    t |> equal(total, length(probes))
    t |> success(single_alone)
    t |> success(length(units) > 2)
}

[test(description = "the unit line is the number after the first `<unit>:` followed by digits, and a line belongs to the probe whose marker comes last before it")]
def test_unit_line(t : T?) {
    t |> equal(unit_line("/w/u.c.a/u.cir\n/w/u.c: x\n/w/u.c:12:3: error: e\n/w/u.c:20:1:", "/w/u.c"), 12)
    t |> equal(unit_line("nothing here", "/w/u.c"), 0)
    let text = "#include <stdio.h>\n/* probe 0 */\na\n/* probe 1 */\nb\nc\n"
    t |> equal(probe_at_line(text, 1), -1)
    t |> equal(probe_at_line(text, 3), 0)
    t |> equal(probe_at_line(text, 4), 1)
    t |> equal(probe_at_line(text, 6), 1)
}

[test(description = "a diagnostic is the first line holding its mark, past the mark, the unit's path and file name as <unit> and no `|` left")]
def test_diagnostic(t : T?) {
    t |> equal(diagnostic("x\n/w/u.c:3:1: error: bad | thing\n", "error: ", "/w/u.c"), "bad / thing")
    t |> equal(diagnostic("[E] c2das: /w/u.c:4:2: refused\n", "c2das: ", "/w/u.c"), "<unit>:4:2: refused")
    t |> equal(diagnostic("c2das: enum (unnamed at u.c:6:1)\n", "c2das: ", "/w/u.c"), "enum (unnamed at <unit>:6:1)")
    t |> equal(diagnostic("\nfirst /w/u.c\n", "nothing", "/w/u.c"), "first <unit>")
    t |> equal(diagnostic("", "nothing", "/w/u.c"), "no output")
}

[test(description = "each branch of a dumper's verdict against the native answer, and their join")]
def test_verdict(t : T?) {
    t |> equal(side_verdict("rejects: e", "refuses: r", "A"), "")
    t |> equal(side_verdict("rejects: e", "v 1", "A"), "A-ACCEPTS-WHERE-CLANG-REJECTS")
    t |> equal(side_verdict("v 1", "refuses: r", "C"), "C-REFUSES")
    t |> equal(side_verdict("exit 136", "exit 1", "A"), "")
    t |> equal(side_verdict("v 1", "v 1", "A"), "")
    t |> equal(side_verdict("v 1", "v 2", "C"), "C-DIFFERS")
    t |> equal(side_verdict("v 1", "exit 1", "C"), "C-EXITS")
    t |> equal(side_verdict("exit 1", "v 1", "C"), "C-DIFFERS")
    t |> equal(verdict("v 1", "v 1", "v 1"), "same")
    t |> equal(verdict("v 1", "v 2", "refuses: r"), "A-DIFFERS+C-REFUSES")
}

[test(description = "the comparison prints the moved lines only, marks REGRESSION where head differs from native and main does not, and names the lines one table lacks")]
def test_moved_lines(t : T?) {
    let head = "# header\nr | k | v 1 | v 2 | v 1 | A-DIFFERS\nf | k | v 1 | v 1 | v 1 | same\nu | k | v 1 | v 1 | v 1 | same\nm | k | v 1 | v 3 | v 1 | A-DIFFERS\nh | k | v 1 | v 1 | v 1 | same\n"
    let main = "# other header\nr | k | v 1 | v 1 | v 1 | same\nf | k | v 1 | v 2 | v 1 | A-DIFFERS\nu | k | v 1 | v 1 | v 1 | same\nm | k | v 1 | v 2 | v 1 | A-DIFFERS\no | k | v 1 | v 1 | v 1 | same\n"
    var regressions = -1
    let out <- moved_lines(head, main, regressions)
    t |> equal(regressions, 1)
    t |> equal(join(out, "\n"), "head: f | k | v 1 | v 1 | v 1 | same\nmain: f | k | v 1 | v 2 | v 1 | A-DIFFERS\nonly on head: h | k | v 1 | v 1 | v 1 | same\nhead: m | k | v 1 | v 3 | v 1 | A-DIFFERS\nmain: m | k | v 1 | v 2 | v 1 | A-DIFFERS\nonly on main: o | k | v 1 | v 1 | v 1 | same\nREGRESSION head: r | k | v 1 | v 2 | v 1 | A-DIFFERS\n           main: r | k | v 1 | v 1 | v 1 | same")
    var none = -1
    t |> equal(length(moved_lines(head, head, none)), 0)
    t |> equal(none, 0)
}

[test(description = "the probe's C names the witness under a pragma, 1 under none, in the leaf and in the witness site, and its linkage's text before and after the function")]
def test_probe_c(t : T?) {
    var up, plain, later : Probe
    for (p in slice("a1")) {
        let id = probe_id(p)
        if (id == "a1.add_ovf.int.if.external.literal.upward_file.none") {
            up = p
        } elif (id == "a1.add_ovf.int.if.external.literal.none.none") {
            plain = p
        } elif (id == "a1.add_ovf.int.if.c99_inline_later_extern.literal.none.none") {
            later = p
        }
    }
    t |> success(find(probe_c(up).fn, "(int)(2147483647 - 1 + (int)(1.0 / 3 * 3 != 1)) + (int)1") >= 0)
    t |> success(find(probe_c(plain).fn, "(int)(2147483647 - 1 + 1) + (int)1") >= 0)
    for (p in slice("a3")) {
        if (probe_id(p) == "a3.nan_div.int.double.if_plus_witness.external.literal.upward_file.none") {
            t |> success(find(probe_c(p).fn, "if ((((int)((double)0.0 / (double)0.0))) + (int)(1.0 / 3 * 3 != 1) > 0)") >= 0)
        } elif (probe_id(p) == "a3.nan_div.int.double.if_plus_witness.external.literal.none.none") {
            t |> success(find(probe_c(p).fn, "if ((((int)((double)0.0 / (double)0.0))) + 1 > 0)") >= 0)
        }
    }
    let inner = probe_named("a3", "a3.neg_one.unsigned.double.case_label.external.literal.none.constant_p_inner")
    t |> success(find(probe_c(inner).fn, "case ((__builtin_constant_p((unsigned)((double)-1.0 + __builtin_constant_p(fold_v))))) & 3:") >= 0, probe_c(inner).fn)
    let bare = probe_named("a3", "a3.neg_one.unsigned.double.case_label.external.literal.none.inner")
    t |> success(find(probe_c(bare).fn, "case (((unsigned)((double)-1.0 + __builtin_constant_p(fold_v)))) & 3:") >= 0, probe_c(bare).fn)
    let c = probe_c(later)
    t |> success(c.fn |> starts_with("inline void p_a1_add_ovf_int_if_c99_inline_later_extern_literal_none_none(void) \{"))
    t |> equal(c.post, "extern void p_a1_add_ovf_int_if_c99_inline_later_extern_literal_none_none(void);")
}

[test(description = "the gate fails a table where more than half of the probes with a native value are refused by both dumpers, and counts no probe native has no value for")]
def test_measured_nothing(t : T?) {
    let ids <- ["p", "q", "r", "s"]
    let native <- {"p" => "v 1", "q" => "v 2", "r" => "v 3", "s" => "rejects: e"}
    let both <- {"p" => "refuses: x", "q" => "refuses: x", "r" => "v 3", "s" => "refuses: x"}
    let one_side <- {"p" => "v 1", "q" => "refuses: x", "r" => "v 3", "s" => "refuses: x"}
    t |> equal(measured_nothing(ids, native, both, both), "measured nothing: 2 of 3 probes refused by both dumpers")
    t |> equal(measured_nothing(ids, native, both, one_side), "")
    let half <- {"p" => "refuses: x", "q" => "v 2"}
    t |> equal(measured_nothing(["p", "q"], native, half, half), "")
}

[test(description = "the work folder is absolute before it exists, so a child in another checkout reads the units")]
def test_work_folder(t : T?) {
    let w = work_folder("x/never_made_fold_table.txt")
    t |> success(w |> starts_with("/"), w)
    t |> success(w |> ends_with("compare/work/folds/never_made_fold_table"), w)
    t |> success(!stat(w).is_dir, w)
}

// a table line's native, A, C and verdict cells
def private line_cells(ln : string) : string {
    let cells <- split(ln, " | ")
    return length(cells) < 6 ? ln : join([cells[2], cells[3], cells[4], cells[5]], " | ")
}

[test(description = "one probe through the dumpers of a checkout named by its absolute path while the tool runs in another directory: both dumpers answer a value, the table passes the gate, and each child's output is kept beside its unit")]
def test_tree_from_elsewhere(t : T?) {
    let root = getcwd()
    let away = path_join(root, "{WORK}/elsewhere")
    mkdir_rec(away)
    let id = "a1.add_in.int.if.external.literal.none.none"
    let far = "far_{ref_time_ticks()}"
    var cmd <- daslang_cmd([path_join(root, "dasCRuntime"), path_join(root, "c_runtime")])
    for (f in ["dasFlex", "dasBison"]) {
        if (stat(path_join(root, "fetch/{f}")).is_dir) {
            cmd |> push_from(["-load_module", path_join(root, "fetch/{f}")])
        }
    }
    cmd |> push_from([path_join(root, "compare/folds/run.das"), "--", "--family", "a1", "--filter", id, "--tree", root, "--out", "{far}.txt"])
    var output : string
    let rc = run_and_capture(cmd, away, ["DAS_LOG_LEVEL=info"], output, 900.0)
    t |> equal(rc, 0, output)
    let line = table_lines(fread(path_join(away, "{far}.txt")))?[id] ?? ""
    t |> equal(line_cells(line), "v 1 | v 1 | v 1 | same", line)
    for (side in ["a", "c"]) {
        let log = path_join(away, "compare/work/folds/{far}/{side}/u0.c.{side}.log")
        t |> success(find(fread(log), "c2das: interp exited 0") >= 0, log)
    }
}

// the probe of the family's slice named `id` (a default probe when none is)
def private probe_named(family, id : string) : Probe {
    for (p in slice(family)) {
        return p if (probe_id(p) == id)
    }
    return Probe()
}

// whether the probe of the family's slice named `id` has no native reference, failing on an id the slice lacks
def private undefined_at(t : T?; family, id : string) : bool {
    let p = probe_named(family, id)
    t |> success(probe_id(p) == id, id)
    return no_reference(p)
}

[test(description = "the declared table: an A1 and an A3 kernel without a reference at a run-time site, with one where clang folds them, at a directed mode and at a type where the edge is defined, each beside its control")]
def test_no_reference(t : T?) {
    t |> success(undefined_at(t, "a1", "a1.shl_width.int.if.external.literal.none.none"))
    t |> success(!undefined_at(t, "a1", "a1.shl_width.int.case_label.external.literal.none.none"))
    t |> success(!undefined_at(t, "a1", "a1.shl_width.int.init_list.external.literal.none.none"))
    t |> success(undefined_at(t, "a1", "a1.div_zero.int.init_list.external.literal.none.none"))
    t |> success(!undefined_at(t, "a1", "a1.shl_width.int.array_bound.external.literal.none.none"))
    t |> success(undefined_at(t, "a1", "a1.div_min.int.array_bound.external.literal.none.none"))
    t |> success(!undefined_at(t, "a1", "a1.shl_width.int.if.external.literal.none.constant_p"))
    t |> success(undefined_at(t, "a1", "a1.div_zero.int.if.external.literal.none.constant_p"))
    t |> success(!undefined_at(t, "a1", "a1.shl_width.int.if.external.literal.upward_file.none"))
    t |> success(!undefined_at(t, "a1", "a1.div_min.short.if.external.literal.none.none"))
    t |> success(undefined_at(t, "a1", "a1.div_min.long.if.external.literal.none.none"))
    t |> success(!undefined_at(t, "a1", "a1.add_ovf.int.if.external.literal.none.none"))
    t |> success(undefined_at(t, "a3", "a3.nan_div.int.double.value.external.literal.none.none"))
    t |> success(!undefined_at(t, "a3", "a3.nan_div.int.double.static_file.external.literal.none.none"))
    t |> success(undefined_at(t, "a3", "a3.nan_div.int.double.value.external.literal.upward_file.none"))
    t |> success(undefined_at(t, "a3", "a3.near_bound.int.double.if.external.literal.upward_file.none"))
    t |> success(!undefined_at(t, "a3", "a3.near_bound.int.double.if.external.literal.downward_file.none"))
    t |> success(!undefined_at(t, "a3", "a3.nan_div._Bool.double.if.external.literal.none.none"))
    t |> success(undefined_at(t, "a3", "a3.neg_one.unsigned.double.if.external.literal.none.none"))
    t |> success(!undefined_at(t, "a3", "a3.neg_one.int.double.if.external.literal.none.none"))
    t |> success(undefined_at(t, "a3", "a3.in_max.int.float.if.external.literal.none.none"))
    t |> success(!undefined_at(t, "a3", "a3.in_max.int.double.if.external.literal.none.none"))
    t |> success(undefined_at(t, "a3", "a3.low_minus_one.int.double.if.external.literal.none.none"))
    t |> success(!undefined_at(t, "a3", "a3.low_minus_one.long.double.if.external.literal.none.none"))
    t |> success(!undefined_at(t, "a3", "a3.low_minus_one.int.float.if.external.literal.none.none"))
    t |> success(undefined_at(t, "a3", "a3.low_minus_one.unsigned.double.if.external.literal.none.none"))
    t |> success(!undefined_at(t, "a3", "a3.ll_to_double.double.value.external.literal.none.none"))
    t |> success(undefined_at(t, "a3", "a3.nan_div.int.double.if.external.literal.none.inner"))
    t |> success(!undefined_at(t, "a3", "a3.nan_div.int.double.if.external.literal.none.constant_p_inner"))
    t |> success(!undefined_at(t, "a3", "a3.nan_div.int.double.case_label.external.literal.none.inner"))
    t |> success(undefined_at(t, "a3", "a3.nan_div.int.double.array_bound.external.literal.none.inner"))
    t |> equal(length([for (p in select_probes(["a1", "a3"], "")); p; where no_reference(p)]), 1095)
}

[test(description = "a probe without a native reference is NO-REFERENCE-AGREE when the dumpers' cells are equal and NO-REFERENCE-SPLIT else, keeps its cells, and keeps the ordinary verdict where native rejects or a reference exists")]
def test_no_reference_verdict(t : T?) {
    t |> equal(verdict("v 0", "v 1", "v 1", true), "NO-REFERENCE-AGREE")
    t |> equal(verdict("v 0", "v 1", "v 1"), "A-DIFFERS+C-DIFFERS")
    t |> equal(verdict("v 1", "v 1", "exit 254", true), "NO-REFERENCE-SPLIT")
    t |> equal(verdict("v 1", "v 1", "refuses: r", true), "NO-REFERENCE-SPLIT")
    t |> equal(verdict("rejects: e", "v 1", "v 1", true), "A-ACCEPTS-WHERE-CLANG-REJECTS+C-ACCEPTS-WHERE-CLANG-REJECTS")
    let undefined = probe_named("a1", "a1.shl_width.int.value.external.literal.none.none")
    t |> success(table_line(undefined, "v 0", "v 1", "v 1") |> ends_with(" | v 0 | v 1 | v 1 | NO-REFERENCE-AGREE"))
    let defined = probe_named("a1", "a1.shl_width.int.value.external.literal.upward_file.none")
    t |> success(table_line(defined, "v 0", "v 1", "v 1") |> ends_with(" | v 0 | v 1 | v 1 | A-DIFFERS+C-DIFFERS"))
    t |> success(find(table_header(["a1"], 9, 4, 2, 1, "c", "clang", 0.0), "# probes: 9; no native reference: 4 (refused A: 2, C: 1);") >= 0)
}

[test(description = "the gate's denominator is the probes with a native reference: a table whose refusals all fall on probes without one passes, the same answers over every probe fail")]
def test_gate_denominator(t : T?) {
    let probes <- [for (id in ["a1.shl_width.int.value.external.literal.none.none", "a1.div_zero.int.value.external.literal.none.none", "a1.add_in.int.value.external.literal.none.none"]); probe_named("a1", id)]
    let ids <- [for (p in probes); probe_id(p)]
    t |> equal(reference_ids(probes), [ids[2]])
    let native <- {for (id in ids); id => "v 0"}
    let refused <- {ids[0] => "refuses: x", ids[1] => "refuses: x", ids[2] => "v 0"}
    t |> equal(measured_nothing(reference_ids(probes), native, refused, refused), "")
    t |> equal(measured_nothing(ids, native, refused, refused), "measured nothing: 2 of 3 probes refused by both dumpers")
}

[test(description = "a line moving between NO-REFERENCE verdicts or cells is UB-MOVED, one moving in its native cell only is not printed, a line that becomes NO-REFERENCE from same is no REGRESSION, and a NO-REFERENCE line moving to an ordinary verdict is neither")]
def test_moved_no_reference(t : T?) {
    let head = "s | k | v 0 | v 1 | v 2 | NO-REFERENCE-SPLIT\nc | k | v 0 | v 1 | v 3 | NO-REFERENCE-SPLIT\nn | k | v 0 | v 1 | v 1 | NO-REFERENCE-AGREE\nd | k | v 0 | v 1 | v 1 | A-DIFFERS+C-DIFFERS\ng | k | v 5 | v 1 | v 1 | NO-REFERENCE-AGREE\n"
    let main = "s | k | v 0 | v 1 | v 1 | NO-REFERENCE-AGREE\nc | k | v 0 | v 1 | v 2 | NO-REFERENCE-SPLIT\nn | k | v 1 | v 1 | v 1 | same\nd | k | v 0 | v 1 | v 1 | NO-REFERENCE-AGREE\ng | k | v 9 | v 1 | v 1 | NO-REFERENCE-AGREE\n"
    var regressions = -1
    let out <- moved_lines(head, main, regressions)
    t |> equal(regressions, 0)
    t |> equal(join(out, "\n"), "UB-MOVED head: c | k | v 0 | v 1 | v 3 | NO-REFERENCE-SPLIT\n         main: c | k | v 0 | v 1 | v 2 | NO-REFERENCE-SPLIT\nhead: d | k | v 0 | v 1 | v 1 | A-DIFFERS+C-DIFFERS\nmain: d | k | v 0 | v 1 | v 1 | NO-REFERENCE-AGREE\nhead: n | k | v 0 | v 1 | v 1 | NO-REFERENCE-AGREE\nmain: n | k | v 1 | v 1 | v 1 | same\nUB-MOVED head: s | k | v 0 | v 1 | v 2 | NO-REFERENCE-SPLIT\n         main: s | k | v 0 | v 1 | v 1 | NO-REFERENCE-AGREE")
}

[test(description = "the header's refusals count the refused lines without a native reference per dumper: a refusal of a probe with a reference or of one native rejects is not among them")]
def test_no_reference_refusals(t : T?) {
    let probes <- [for (id in ["a1.shl_width.int.value.external.literal.none.none", "a1.div_zero.int.value.external.literal.none.none", "a1.div_zero.int.if.external.literal.none.none", "a1.add_in.int.value.external.literal.none.none"]); probe_named("a1", id)]
    let ids <- ids_of(probes)
    let native <- {ids[0] => "v 0", ids[1] => "v 0", ids[2] => "rejects: e", ids[3] => "v 7"}
    let lines <- no_reference_lines(probes, native)
    t |> equal(lines, [ids[0], ids[1]])
    let a <- {ids[0] => "refuses: x", ids[1] => "v 0", ids[2] => "refuses: x", ids[3] => "refuses: x"}
    let c <- {ids[0] => "refuses: x", ids[1] => "refuses: y", ids[2] => "refuses: x", ids[3] => "v 7"}
    t |> equal(refusals(lines, a), 1)
    t |> equal(refusals(lines, c), 2)
}

[test(description = "an undefined_at word no branch names panics instead of marking the case undefined, at `_Bool` too, and a known word does not")]
def test_undefined_edge_unknown_word(t : T?) {
    var p = probe_named("a3", "a3.neg_one.unsigned.double.if.external.literal.none.none")
    var known = false
    try {
        known = undefined_edge(p)
    } recover {
        known = false
    }
    t |> success(known)
    p.kcase.undefined_at = "unsigend"
    var panicked = false
    try {
        undefined_edge(p)
    } recover {
        panicked = true
    }
    t |> success(panicked)
    var at_bool = probe_named("a3", "a3.nan_div._Bool.double.if.external.literal.none.none")
    t |> success(probe_id(at_bool) == "a3.nan_div._Bool.double.if.external.literal.none.none")
    at_bool.kcase.undefined_at = "not_boll"
    var bool_panicked = false
    try {
        undefined_edge(at_bool)
    } recover {
        bool_panicked = true
    }
    t |> success(bool_panicked)
}

[test(description = "a unit of inner-call probes builds with the pinned clang, its object declared on the line of `fold_zero` (the first probe starts at line 5, as before it), and clang answers 1 for constant_p_inner in a case label at every type")]
def test_native_inner_unit(t : T?) {
    mkdir_rec(WORK)
    let probes <- [for (p in slice("a3")); p; where p.kcase.name == "neg_one" && find(probe_id(p), ".case_label.external.literal.none.constant_p_inner") >= 0]
    t |> equal(length(probes), 12)
    t |> equal(split(unit_c(probes), "\n")[4], "/* probe 0 */")
    let path = get_full_file_name(path_join(WORK, "inner.c"))
    fopen(path, "wb") $(f) {
        fwrite(f, unit_c(probes))
    }
    let res <- native_unit(path)
    t |> success(!res.failed, res.text)
    for (id in ids_of(probes)) {
        t |> equal(res.values?[id] ?? "", "v 1", id)
    }
}

[test(description = "the witness cases take the arm forms at every condition site under upward_file and at every mode at their witness site, and the literal under upward_spliced; another case does not, and the pair cases take upward_spliced at every site")]
def test_witness_slice(t : T?) {
    let a1 <- ids_of(slice("a1"))
    let a3 <- ids_of(slice("a3"))
    t |> success(a1 |> has_value("a1.log_not.int.while.external.sizeof_later.upward_file.none"))
    t |> success(a1 |> has_value("a1.log_not.int.if.external.live_overflow.access_on_file.none"))
    t |> success(a1 |> has_value("a1.log_not.int.or_left.external.literal.upward_spliced.none"))
    t |> success(a3 |> has_value("a3.neg_half.int.double.if_plus_witness.external.dead_later.upward_file.none"))
    t |> success(a3 |> has_value("a3.neg_half.int.double.if_plus_witness.external.short_circuit.upward_spliced.none"))
    t |> success(!(a3 |> has_value("a3.neg_half.int.double.while.external.dead_later.downward_file.none")))
    t |> success(!(a1 |> has_value("a1.add_in.int.while.external.dead_later.upward_file.none")))
    t |> success(!(a1 |> has_value("a1.add_in.int.while.external.literal.upward_spliced.none")))
    t |> success(a1 |> has_value("a1.add_in.int.if.external.dead_overflow.none.none"))
    t |> success(a1 |> has_value("a1.add_ovf.int.while.external.literal.upward_spliced.none"))
}

[test(description = "a form holding an undefined operation has no reference at a run-time site and keeps one at a constant context; the masked live overflow and the dead arm keep the literal's rule")]
def test_no_reference_forms(t : T?) {
    t |> success(undefined_at(t, "a1", "a1.log_not.int.if.external.live_float_to_int.upward_file.none"))
    t |> success(!undefined_at(t, "a1", "a1.log_not.int.if.external.live_overflow.upward_file.none"))
    t |> success(!undefined_at(t, "a1", "a1.log_not.int.if.external.dead_float_to_int.upward_file.none"))
    t |> success(undefined_at(t, "a1", "a1.div_zero.int.if.external.dead_float_to_int.none.none"))
    var constant = probe_named("a1", "a1.log_not.int.if.external.live_float_to_int.upward_file.none")
    for (s, i in SITES, count()) {
        if (s.name == "case_label") {
            constant.site = i
        }
    }
    t |> success(!no_reference(constant))
}

// the probes of the family's slice whose ids are `ids`, in that order
def private probes_named(family : string; ids : array<string>) : array<Probe> => <- [for (id in ids); probe_named(family, id)]

// a unit of `probes` built by the pinned clang under the test folder as `name`, and its run
def private native_of(name : string; probes : array<Probe>) : UnitRun {
    mkdir_rec(WORK)
    let path = get_full_file_name(path_join(WORK, name))
    fopen(path, "wb") $(f) {
        fwrite(f, unit_c(probes))
    }
    return <- native_unit(path)
}

[test(description = "the witness case's arm forms through the pinned clang under upward_file: the dead arms, the unevaluated later object, the short circuit and the later object read fold as the literal does (2), the live overflow is no fold (1)")]
def test_native_arm_unit(t : T?) {
    let forms <- ["literal", "const_after", "dead_float_to_int", "dead_overflow", "dead_later", "sizeof_later", "short_circuit", "live_overflow"]
    let ids <- [for (f in forms); "a1.log_not.int.if.external.{f}.upward_file.none"]
    let res <- native_of("arm.c", probes_named("a1", ids))
    t |> success(!res.failed, res.text)
    for (id, f in ids, forms) {
        t |> equal(res.values?[id] ?? "", f == "live_overflow" ? "v 1" : "v 2", id)
    }
}

[test(description = "a unit of upward_spliced probes holds the pragma across a line splice and no contiguous FENV_ROUND, and clang answers each as under upward_file; a unit of upward_file probes spells it")]
def test_spliced_unit(t : T?) {
    let sites <- ["if", "while", "ternary", "and_left"]
    let spliced <- probes_named("a1", [for (s in sites); "a1.log_not.int.{s}.external.literal.upward_spliced.none"])
    let plain <- probes_named("a1", [for (s in sites); "a1.log_not.int.{s}.external.literal.upward_file.none"])
    let text = unit_c(spliced)
    t |> success(find(text, "FENV_ROUND") < 0, text)
    t |> success(find(text, "#pragma STDC FENV_\\\nROUND FE_UPWARD\n") >= 0, text)
    t |> success(find(unit_c(plain), "FENV_ROUND") >= 0)
    var both : array<Probe>
    both |> push_from(spliced)
    both |> push_from(plain)
    let units <- group_units(both, 100, {"" => true})
    t |> equal(length(units), 2)
    let rs <- native_of("spliced.c", spliced)
    let rp <- native_of("plain.c", plain)
    t |> success(!rs.failed && !rp.failed, rs.text)
    for (s, ps, pp in sites, spliced, plain) {
        t |> equal(rs.values?[probe_id(ps)] ?? "", rp.values?[probe_id(pp)] ?? "x", s)
    }
}
