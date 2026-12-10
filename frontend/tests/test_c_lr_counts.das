options gen2
options stack = 262144
require dastest/testing_boost public
require strings
require daslib/enum_trait
require bison/bison_parser
require ../c_grammar.das
require ../c_dump.das
require ../c_defines.das
require ../pp_eval.das

//! The LR driver's operation counts over one fixture unit of the repository, pinned exactly: the
//! grammar's `counted` twin `c_lr_parse_counted` reads the unit, so a change of the driver or of the
//! grammar that adds work per token changes a total here.

// the fixture: a whole C file of the converter's tests, read through the preprocessor with the own
// headers and the linux predefines
let private FIXTURE = "converter/tests/fixtures/p5_lua_exprs.c"

// one read of the fixture: its tree's dump, and with `counted` the counts the read adds to the
// twin's global context, by counter name
struct private UnitRead {
    tree : string
    counts : table<string; int64>
}

def private read_unit(path : string; counted : bool) : UnitRead {
    var out : UnitRead
    var error = ""
    let predefines <- read_predefined(predefined_path("linux"), error)
    out.tree = error
    return <- out if (!empty(error))
    var provider = new PpFioProvider()
    var p : CLrParser
    p.counted = counted
    c_parser_open_source(p.lexer.cp, provider, path, predefines, [own_include_dir()], false, -1l, features_path("linux"), 0)
    let before = c_lr_parse_counted_counts()
    let u = c_lr_unit(p)
    let after = c_lr_parse_counted_counts()
    out.tree = p.lexer.cp.failed ? "error: {p.lexer.cp.err}" : c_tree_dump(p.lexer.cp.ast, u)
    for (c in each(BisonCount.turns)) {
        break if (c == BisonCount.total)
        out.counts |> insert("{c}", after[int(c)] - before[int(c)])
    }
    return <- out
}

[test(description = "the LR driver's operation counts over one fixture unit (converter/tests/fixtures/p5_lua_exprs.c through the preprocessor), read by the counted twin on a warm context, are pinned exactly - no production test, no stack growth and no refusal among them, every declaration ending before the token after it (ends_before) - and the twin's tree equals the plain parse's")]
def test_c_lr_counts(t : T?) {
    let plain <- read_unit(FIXTURE, false)
    t |> success(!starts_with(plain.tree, "error: "), slice(plain.tree, 0, 300))
    read_unit(FIXTURE, true)
    let got <- read_unit(FIXTURE, true)
    t |> equal(got.tree, plain.tree)
    let want <- {
        "turns" => 12247l, "defred_reads" => 12247l, "defaulted_reads" => 5250l, "lexer_calls" => 2528l,
        "action_reads" => 9451l, "shifts" => 2446l, "reductions" => 9638l, "free_units" => 4728l,
        "action_calls" => 4910l, "goto_reads" => 9638l, "dispatch_tests" => 0l, "state_writes" => 12084l,
        "token_writes" => 2446l, "token_reads" => 2446l, "value_reads" => 4828l, "value_writes" => 4910l,
        "saved_writes" => 2752l, "stack_grows" => 0l, "refusals" => 0l, "accepts" => 82l,
        "ends_before" => 81l
    }
    t |> equal(length(got.counts), length(want))
    for (k, v in keys(want), values(want)) {
        t |> equal(got.counts?[k] ?? -1l, v, k)
    }
}
