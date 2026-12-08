options gen2
options indenting = 4

module macro_fields public

require strings
require math
require daslib/strings_boost
require ../../converter/cir.das

//! The macro fields of Dumper C's C-IR held against Dumper A's (`ARCHITECTURE.md#macro-fields`):
//! two units whose C-IR is one byte for byte but for those fields, node by node. Every mark Dumper
//! A writes must be Dumper C's with equal content; a mark Dumper C alone writes is counted apart.

//! The counts of one unit's comparison, or of a run's: per field, Dumper A's marks, how many Dumper
//! C has with equal content, and Dumper C's marks Dumper A lacks; the line of each mark of Dumper A
//! that Dumper C lacks, and of each one Dumper C alone writes.
struct MacroCounts {
    units : int                 //!< units compared node by node
    names : int                 //!< `macro` on an expression
    names_matched : int
    names_extra : int
    uses : int                  //!< `fn_macro` entries: the macro (name, file, line) and the arguments' text
    uses_matched : int
    uses_extra : int
    uses_order : int            //!< nodes whose matched entries Dumper C lists in another order
    copies : int                //!< `macro_args` entries: the expansion's entry and the parameter
    copies_matched : int
    copies_extra : int
    macros : int                //!< `macros` entries: name, file, line, parameters, text and uses
    macros_matched : int
    macros_extra : int
    uses_known : int            //!< a `uses` count Dumper A gives as -1 and Dumper C knows
    missing : array<string>
    extra : array<string>       //!< the line of each mark Dumper C alone writes
}

//! The marks of Dumper A that Dumper C lacks or holds with other content, over every field.
def macro_missing(c : MacroCounts) : int =>
    (c.names - c.names_matched) + (c.uses - c.uses_matched) + (c.copies - c.copies_matched) + (c.macros - c.macros_matched)

//! `b`'s counts added to `a`, its lines dropped.
def operator +=(var a : MacroCounts; b : MacroCounts) {
    a.units += b.units
    a.names += b.names
    a.names_matched += b.names_matched
    a.names_extra += b.names_extra
    a.uses += b.uses
    a.uses_matched += b.uses_matched
    a.uses_extra += b.uses_extra
    a.uses_order += b.uses_order
    a.copies += b.copies
    a.copies_matched += b.copies_matched
    a.copies_extra += b.copies_extra
    a.macros += b.macros
    a.macros_matched += b.macros_matched
    a.macros_extra += b.macros_extra
    a.uses_known += b.uses_known
}

//! The line of a run's macro counts.
def describe_macro_counts(name : string; c : MacroCounts) : string {
    return ("{name} macro fields over {c.units} units: Dumper A's marks matched/missing, Dumper C's extra - macro {c.names_matched}/{c.names - c.names_matched}, {c.names_extra}; "
        + "fn_macro {c.uses_matched}/{c.uses - c.uses_matched}, {c.uses_extra} ({c.uses_order} nodes in another order); "
        + "macro_args {c.copies_matched}/{c.copies - c.copies_matched}, {c.copies_extra}; "
        + "macros {c.macros_matched}/{c.macros - c.macros_matched}, {c.macros_extra} ({c.uses_known} uses only Dumper C knows)")
}

// the key of expansion `u` of unit `tu`: its macro's name, file and line and its arguments' text
def private use_key(tu : CirTu; u : CirMacroUse) : string {
    return "?{u.m}" if (u.m < 0 || u.m >= length(tu.macros))
    assume m = tu.macros[u.m]
    return "{m.name}@{m.file}:{m.line}({join(u.args, ", ")})"
}

// each site of unit `tu` to the key of its expansion; a site no `fn_macro` holds, which only a copy
// names, to `? site n`, `n` its order among such sites by its first copy in the unit's text
[arch(at="ARCHITECTURE.md#macro-fields")]
def private site_keys(tu : CirTu) : table<int; string> {
    var keys : table<int; string>
    for (d in tu.decls) {
        continue if (d == null)
        each_subexpr(d.init) $(x) {
            for (u in x.fn_macro) {
                keys[u.site] = use_key(tu, u)
            }
        }
        each_stmt(d.body) $(st) {
            for (u in st.fn_macro) {
                keys[u.site] = use_key(tu, u)
            }
        }
        each_expr(d.body) $(x) {
            for (u in x.fn_macro) {
                keys[u.site] = use_key(tu, u)
            }
        }
    }
    var stray = 0
    for (d in tu.decls) {
        continue if (d == null)
        each_subexpr(d.init) $(x) {
            key_stray_sites(keys, stray, x)
        }
        each_expr(d.body) $(x) {
            key_stray_sites(keys, stray, x)
        }
    }
    return <- keys
}

// each site a copy at `x` names that `keys` lacks, keyed `? site n`, `n` counted in `stray`
def private key_stray_sites(var keys : table<int; string>; var stray : int&; x : CirExpr const?) {
    for (a in x.macro_args) {
        if (!key_exists(keys, a.site)) {
            keys[a.site] = "? site {stray}"
            stray++
        }
    }
}

// Dumper A's keys `theirs` matched against Dumper C's `ours` as multisets: how many matched, the
// unmatched of each side, and whether the matched ones stand in one order
struct private Matched {
    matched : int
    missing : array<string>
    extra : array<string>
    same_order : bool
}

def private match_keys(ours, theirs : array<string>) : Matched {
    var r = Matched(same_order = true)
    var left := ours
    var taken : array<int>
    for (k in theirs) {
        let at = find_index(left, k)
        if (at < 0) {
            r.missing |> push(k)
            continue
        }
        r.matched++
        left[at] = "\u0000"
        taken |> push(at)
    }
    for (i in range(1, length(taken))) {
        r.same_order &&= taken[i - 1] < taken[i]
    }
    r.extra <- [for (k in left); k; where k != "\u0000"]
    return <- r
}

// the state of one comparison: both units, each side's site keys, the counts
struct private Pairing {
    ours_sites : table<int; string>
    theirs_sites : table<int; string>
    counts : MacroCounts
}

// the `fn_macro` lists of a node pair at `at`
def private pair_uses(var pr : Pairing; ours_tu, theirs_tu : CirTu; ours, theirs : array<CirMacroUse>; at : string) {
    return if (empty(ours) && empty(theirs))
    let ok <- [for (u in ours); use_key(ours_tu, u)]
    let tk <- [for (u in theirs); use_key(theirs_tu, u)]
    let m <- match_keys(ok, tk)
    pr.counts.uses += length(tk)
    pr.counts.uses_matched += m.matched
    pr.counts.uses_extra += length(m.extra)
    pr.counts.uses_order += m.same_order ? 0 : 1
    note_lines(pr.counts, m, "{at}: fn_macro")
}

// the unmatched keys of `m` as the lines of `counts`, each after `head`
def private note_lines(var counts : MacroCounts; m : Matched; head : string) {
    counts.missing |> push_from([for (k in m.missing); "{head} {k}"])
    counts.extra |> push_from([for (k in m.extra); "{head} {k}"])
}

// one expression pair at `at` and every pair under it
def private pair_expr(var pr : Pairing; ours_tu, theirs_tu : CirTu; ours, theirs : CirExpr const?; at : string) {
    return if (ours == null || theirs == null)
    if (!empty(theirs.macro)) {
        pr.counts.names++
        if (ours.macro == theirs.macro) {
            pr.counts.names_matched++
        } else {
            pr.counts.missing |> push("{at}: macro {theirs.macro}, Dumper C '{ours.macro}'")
        }
    } elif (!empty(ours.macro)) {
        pr.counts.names_extra++
        pr.counts.extra |> push("{at}: macro {ours.macro}")
    }
    pair_uses(pr, ours_tu, theirs_tu, ours.fn_macro, theirs.fn_macro, at)
    if (!empty(ours.macro_args) || !empty(theirs.macro_args)) {
        let ok <- [for (a in ours.macro_args); "{pr.ours_sites?[a.site] ?? "?"} #{a.k}"]
        let tk <- [for (a in theirs.macro_args); "{pr.theirs_sites?[a.site] ?? "?"} #{a.k}"]
        let m <- match_keys(ok, tk)
        pr.counts.copies += length(tk)
        pr.counts.copies_matched += m.matched
        pr.counts.copies_extra += length(m.extra)
        note_lines(pr.counts, m, "{at}: macro_args")
    }
    for (i in range(min(length(ours.args), length(theirs.args)))) {
        pair_expr(pr, ours_tu, theirs_tu, ours.args[i], theirs.args[i], "{at}.arg{i}")
    }
    for (i in range(min(length(ours.init_items), length(theirs.init_items)))) {
        pair_expr(pr, ours_tu, theirs_tu, ours.init_items[i].v, theirs.init_items[i].v, "{at}.item{i}")
    }
    pair_expr(pr, ours_tu, theirs_tu, ours.a, theirs.a, "{at}.a")
    pair_expr(pr, ours_tu, theirs_tu, ours.b, theirs.b, "{at}.b")
    pair_expr(pr, ours_tu, theirs_tu, ours.c, theirs.c, "{at}.c")
    pair_expr(pr, ours_tu, theirs_tu, ours.fn, theirs.fn, "{at}.fn")
    pair_expr(pr, ours_tu, theirs_tu, ours.base, theirs.base, "{at}.base")
    pair_expr(pr, ours_tu, theirs_tu, ours.i, theirs.i, "{at}.i")
    pair_expr(pr, ours_tu, theirs_tu, ours.init, theirs.init, "{at}.init")
    pair_expr(pr, ours_tu, theirs_tu, ours.list, theirs.list, "{at}.list")
}

// one statement pair at `at` and every pair under it
def private pair_stmt(var pr : Pairing; ours_tu, theirs_tu : CirTu; ours, theirs : CirStmt const?; at : string) {
    return if (ours == null || theirs == null)
    pair_uses(pr, ours_tu, theirs_tu, ours.fn_macro, theirs.fn_macro, at)
    pair_expr(pr, ours_tu, theirs_tu, ours.init, theirs.init, "{at}.init")
    pair_expr(pr, ours_tu, theirs_tu, ours.e, theirs.e, "{at}.e")
    pair_expr(pr, ours_tu, theirs_tu, ours.cond, theirs.cond, "{at}.cond")
    pair_expr(pr, ours_tu, theirs_tu, ours.inc, theirs.inc, "{at}.inc")
    for (i in range(min(length(ours.body), length(theirs.body)))) {
        pair_stmt(pr, ours_tu, theirs_tu, ours.body[i], theirs.body[i], "{at}.{i}")
    }
    pair_stmt(pr, ours_tu, theirs_tu, ours.init_s, theirs.init_s, "{at}.init_s")
    pair_stmt(pr, ours_tu, theirs_tu, ours.then_s, theirs.then_s, "{at}.then")
    pair_stmt(pr, ours_tu, theirs_tu, ours.else_s, theirs.else_s, "{at}.else")
    pair_stmt(pr, ours_tu, theirs_tu, ours.body_s, theirs.body_s, "{at}.body_s")
}

// what differs between Dumper C's entry `ours` and Dumper A's `theirs` of one macro, "" for
// nothing; a use only Dumper C counts is counted apart
def private macro_difference(var counts : MacroCounts; ours, theirs : CirMacro) : string {
    if (join(ours.params, ",") != join(theirs.params, ",")) {
        return "params {join(ours.params, ",")} / {join(theirs.params, ",")}"
    } elif (ours.text != theirs.text) {
        return "text '{ours.text}' / '{theirs.text}'"
    } elif (length(ours.uses) != length(theirs.uses)) {
        return "uses {ours.uses} / {theirs.uses}"
    }
    var why = ""
    for (k in range(length(theirs.uses))) {
        if (ours.uses[k] != theirs.uses[k] && theirs.uses[k] == -1 && ours.uses[k] >= 0) {
            counts.uses_known++
        } elif (ours.uses[k] != theirs.uses[k] && empty(why)) {
            why = "uses[{k}] {ours.uses[k]} / {theirs.uses[k]}"
        }
    }
    return why
}

//! The macro fields of `ours`, Dumper C's C-IR, held against `theirs`, Dumper A's, of one unit
//! whose C-IR is one but for them: each node pair's `macro`, `fn_macro` and `macro_args`, an
//! expansion and a copy by its macro (name, file, line) and its arguments' text, and each entry of
//! the `macros` table by its name, file and line.
[arch(at="ARCHITECTURE.md#macro-fields")]
def compare_macro_fields(ours, theirs : CirTu) : MacroCounts {
    var pr = Pairing(ours_sites <- site_keys(ours), theirs_sites <- site_keys(theirs))
    pr.counts.units = 1
    for (i in range(min(length(ours.decls), length(theirs.decls)))) {
        let o = ours.decls[i]
        let t = theirs.decls[i]
        continue if (o == null || t == null)
        let at = "decl {i} ({t.c_name})"
        pair_expr(pr, ours, theirs, o.init, t.init, "{at}.init")
        pair_stmt(pr, ours, theirs, o.body, t.body, "{at}.body")
    }
    var paired : table<int>
    for (m in theirs.macros) {
        pr.counts.macros++
        var found = -1
        for (j, om in count(), ours.macros) {
            if (found < 0 && om.name == m.name && om.file == m.file && om.line == m.line) {
                found = j
            }
        }
        if (found < 0) {
            pr.counts.missing |> push("macro {m.name} at {m.file}:{m.line}: no entry of Dumper C")
            continue
        }
        paired |> insert(found)
        let why = macro_difference(pr.counts, ours.macros[found], m)
        if (empty(why)) {
            pr.counts.macros_matched++
        } else {
            pr.counts.missing |> push("macro {m.name}: {why} (Dumper C / Dumper A)")
        }
    }
    pr.counts.macros_extra = length(ours.macros) - length(paired)
    for (j, m in count(), ours.macros) {
        if (!key_exists(paired, j)) {
            pr.counts.extra |> push("macro {m.name} at {m.file}:{m.line}")
        }
    }
    return <- pr.counts
}
