options gen2
options stack = 262144
require dastest/testing_boost public
require strings
require daslib/strings_boost
require daslib/fio
require ../types/types_compare.das
require ../../converter/cir.das

//! `compare/types/types_compare.das`: the structural names, the first difference of two tables, of
//! two units' C-IR and of their conversion censuses, a run's counts, and the fixtures of
//! `compare/types/fixtures/` through Dumper A and the builder under both dialects.

let FIXTURES = "compare/types/fixtures"

// a C-IR type table: int, short, char, a pointer to char, `int (char *, ...)`, `short ()`, the
// typedef `T` of short, and an int of a second spelling
def private sample_types() : array<CirType> {
    var f = CirType(k = "func", ret = 0, variadic = true)
    f.params |> push(3)
    return <- [CirType(k = "int", w = 32, is_signed = true, spell = "int"), CirType(k = "int", w = 16, is_signed = true, spell = "short"),
               CirType(k = "int", w = 8, is_signed = false, spell = "char"), CirType(k = "ptr", to = 2), f, CirType(k = "func", ret = 1),
               CirType(k = "typedef", name = "T", to = 1), CirType(k = "array", elem = 2, count = -1)]
}

[test(description = "a type's structural name spells each part through its parts' names, the same type alike in any table")]
def test_type_name(t : T?) {
    let types <- sample_types()
    t |> equal(join(table_names(types), " "), "int/32s short/16s char/8u ptr(char/8u) func(int/32s;ptr(char/8u);...) func(short/16s;) typedef(T=short/16s) array(char/8u,-1)")
    t |> equal(type_name(types, 9), "?")
    let rec <- [CirType(k = "struct", name = "S")]
    t |> equal(type_name(rec, 0), "struct S")
    t |> equal(type_name([CirType(k = "void")], 0), "void")
    t |> success(has_aggregate(rec))
    t |> success(!has_aggregate(types))
}

[test(description = "the first difference of two name lists: a differing entry, either side longer, none")]
def test_first_difference(t : T?) {
    t |> equal(first_difference(["a", "b"], ["a", "c"]), "entry 1: builder b, Dumper A c")
    t |> equal(first_difference(["a", "b"], ["a"]), "entry 1: builder b, Dumper A has 1 entries")
    t |> equal(first_difference(["a"], ["a", "c"]), "entry 1: Dumper A c, builder has 1 entries")
    t |> equal(first_difference(["a"], ["a"]), "")
}

// a unit of the sample types and one function `main` of type 5 whose body returns `e`
def private unit_returning(var e : CirExpr?) : CirTu {
    var tu : CirTu
    tu.types <- sample_types()
    var body = new CirStmt(s = "compound")
    body.body |> push(new CirStmt(s = "return", e = e))
    tu.decls |> push(new CirDecl(k = "func", c_name = "main", t = 5, body = body))
    return <- tu
}

// `short` read from the reference `s`, then converted to `int`: an implicit cast pair
def private read_short() : CirExpr? => new CirExpr(e = "cast", t = 0, cast_kind = "IntegralCast", a = new CirExpr(e = "cast", t = 1, cast_kind = "LValueToRValue", a = new CirExpr(e = "ref", t = 1, name = "s")))

[test(description = "the C-IR comparison: equal units, then the first differing field of a declaration, a statement and an expression, a cast's kind and explicitness, a missing operand; a reference's name, but not the parentheses")]
def test_cir_difference(t : T?) {
    var a <- unit_returning(read_short())
    var b <- unit_returning(read_short())
    t |> equal(cir_difference(a, b), "")
    b.decls[0].body.body[0].e.a.a.name = "main__s"
    t |> equal(cir_difference(a, b), "decl 0 (main).body.0.e.a.a.name: builder s, Dumper A main__s")
    b.decls[0].body.body[0].e.a.a.name = "s"
    b.decls[0].body.body[0].e.paren = true
    t |> equal(cir_difference(a, b), "")
    b.decls[0].body.body[0].e.cast_kind = "NoOp"
    t |> equal(cir_difference(a, b), "decl 0 (main).body.0.e.cast: builder IntegralCast, Dumper A NoOp")
    b.decls[0].body.body[0].e.cast_kind = "IntegralCast"
    b.decls[0].body.body[0].e.explicit_cast = true
    t |> equal(cir_difference(a, b), "decl 0 (main).body.0.e.cast: builder IntegralCast, Dumper A IntegralCast!")
    b.decls[0].body.body[0].e.explicit_cast = false
    b.decls[0].body.body[0].e.a.t = 0
    t |> equal(cir_difference(a, b), "decl 0 (main).body.0.e.a.t: builder short/16s, Dumper A int/32s")
    b.decls[0].body.body[0].e.a.t = 1
    b.decls[0].body.body[0].s = "expr"
    t |> equal(cir_difference(a, b), "decl 0 (main).body.0.s: builder return, Dumper A expr")
    b.decls[0].body.body[0].s = "return"
    b.decls[0].t = 4
    t |> equal(cir_difference(a, b), "decl 0 (main).t: builder func(short/16s;), Dumper A func(int/32s;ptr(char/8u);...)")
    b.decls[0].t = 5
    b.decls |> push(new CirDecl(k = "global", c_name = "g", t = 0))
    t |> equal(cir_difference(a, b), "decls: builder 1, Dumper A 2")
    t |> equal(expr_difference(a.types, null, b.types, b.decls[0].body.body[0].e, "x"), "x: builder none, Dumper A cast")
    delete_tu(a)
    delete_tu(b)
}

// the C-IR difference of two units returning `read_short()` after `change` has edited them
def private changed(change : block<(var a, b : CirTu) : void>) : string {
    var a <- unit_returning(read_short())
    var b <- unit_returning(read_short())
    invoke(change, a, b)
    let d = cir_difference(a, b)
    delete_tu(a)
    delete_tu(b)
    return d
}

[test(description = "the C-IR comparison reports each field it compares: an expression's value, bytes, operator, character mark, vol, trait value and type, argument and item counts, an item's position and value, an argument and each operand; a statement's type, value, mark, label, body count, expressions and statements; a declaration's kind, name, linkage, origin, parameters and initializer")]
def test_cir_fields(t : T?) {
    t |> equal(changed() $(var _a, b) { b.decls[0].body.body[0].name = "y"; }, "decl 0 (main).body.0.name: builder , Dumper A y")
    t |> equal(changed() $(var _a, b) { b.decls[0].name = "x"; }, "decl 0 (main).name: builder , Dumper A x")
    let e = "decl 0 (main).body.0.e"
    t |> equal(changed() $(var _a, b) { b.decls[0].body.body[0].e.v = "7"; }, "{e}.v: builder , Dumper A 7")
    t |> equal(changed() $(var _a, b) { b.decls[0].body.body[0].e.bytes |> push(uint8(65)); }, "{e}.bytes: builder [], Dumper A [ 0x41]")
    t |> equal(changed() $(var _a, b) { b.decls[0].body.body[0].e.op = "neg"; }, "{e}.op: builder , Dumper A neg")
    t |> equal(changed() $(var _a, b) { b.decls[0].body.body[0].e.is_char = true; }, "{e}.char: builder false, Dumper A true")
    t |> equal(changed() $(var _a, b) { b.decls[0].body.body[0].e.vol = true; }, "{e}.vol: builder false, Dumper A true")
    t |> equal(changed() $(var _a, b) { b.decls[0].body.body[0].e.trait_v = 8ul; }, "{e}.trait_v: builder 0x0, Dumper A 0x8")
    t |> equal(changed() $(var _a, b) { b.decls[0].body.body[0].e.of_t = 1; }, "{e}.of_t: builder int/32s, Dumper A short/16s")
    t |> equal(changed() $(var _a, b) { b.decls[0].body.body[0].e.args |> push(read_short()); }, "{e}.args: builder 0, Dumper A 1")
    t |> equal(changed() $(var _a, b) { b.decls[0].body.body[0].e.init_items |> push(CirInitItem(pos = 0, v = read_short())); }, "{e}.items: builder 0, Dumper A 1")
    t |> equal(changed() $(var a, b) {
        a.decls[0].body.body[0].e.init_items |> push(CirInitItem(pos = 0, v = read_short()))
        b.decls[0].body.body[0].e.init_items |> push(CirInitItem(pos = 1, v = read_short()))
    }, "{e}.item0.pos: builder 0, Dumper A 1")
    t |> equal(changed() $(var a, b) {
        a.decls[0].body.body[0].e.init_items |> push(CirInitItem(pos = 0, v = read_short()))
        b.decls[0].body.body[0].e.init_items |> push(CirInitItem(pos = 0, v = new CirExpr(e = "int_lit", t = 0, v = "1")))
    }, "{e}.item0.e: builder cast, Dumper A int_lit")
    t |> equal(changed() $(var a, b) {
        a.decls[0].body.body[0].e.args |> push(read_short())
        b.decls[0].body.body[0].e.args |> push(new CirExpr(e = "int_lit", t = 0, v = "1"))
    }, "{e}.arg0.e: builder cast, Dumper A int_lit")
    t |> equal(changed() $(var _a, b) { b.decls[0].body.body[0].e.b = read_short(); }, "{e}.b: builder none, Dumper A cast")
    t |> equal(changed() $(var _a, b) { b.decls[0].body.body[0].e.c = read_short(); }, "{e}.c: builder none, Dumper A cast")
    t |> equal(changed() $(var _a, b) { b.decls[0].body.body[0].e.fn = read_short(); }, "{e}.fn: builder none, Dumper A cast")
    t |> equal(changed() $(var _a, b) { b.decls[0].body.body[0].e.base = read_short(); }, "{e}.base: builder none, Dumper A cast")
    t |> equal(changed() $(var _a, b) { b.decls[0].body.body[0].e.i = read_short(); }, "{e}.i: builder none, Dumper A cast")
    t |> equal(changed() $(var _a, b) { b.decls[0].body.body[0].e.init = read_short(); }, "{e}.init: builder none, Dumper A cast")
    let s = "decl 0 (main).body.0"
    t |> equal(changed() $(var _a, b) { b.decls[0].body.body[0].t = 1; }, "{s}.t: builder int/32s, Dumper A short/16s")
    t |> equal(changed() $(var _a, b) { b.decls[0].body.body[0].v = 5l; }, "{s}.v: builder 0, Dumper A 5")
    t |> equal(changed() $(var _a, b) { b.decls[0].body.body[0].is_char = true; }, "{s}.char: builder false, Dumper A true")
    t |> equal(changed() $(var _a, b) { b.decls[0].body.body[0].label_name = "l"; }, "{s}.label: builder , Dumper A l")
    t |> equal(changed() $(var _a, b) { b.decls[0].body.body[0].body |> push(new CirStmt(s = "null")); }, "{s}.body: builder 0, Dumper A 1")
    t |> equal(changed() $(var _a, b) { b.decls[0].body.body[0].init = read_short(); }, "{s}.init: builder none, Dumper A cast")
    t |> equal(changed() $(var _a, b) { b.decls[0].body.body[0].cond = read_short(); }, "{s}.cond: builder none, Dumper A cast")
    t |> equal(changed() $(var _a, b) { b.decls[0].body.body[0].inc = read_short(); }, "{s}.inc: builder none, Dumper A cast")
    t |> equal(changed() $(var a, b) {
        a.decls[0].body.body[0].body |> push(new CirStmt(s = "null"))
        b.decls[0].body.body[0].body |> push(new CirStmt(s = "break"))
    }, "{s}.0.s: builder null, Dumper A break")
    t |> equal(changed() $(var _a, b) { b.decls[0].body.body[0].init_s = new CirStmt(s = "null"); }, "{s}.init_s: builder none, Dumper A null")
    t |> equal(changed() $(var _a, b) { b.decls[0].body.body[0].then_s = new CirStmt(s = "null"); }, "{s}.then: builder none, Dumper A null")
    t |> equal(changed() $(var _a, b) { b.decls[0].body.body[0].else_s = new CirStmt(s = "null"); }, "{s}.else: builder none, Dumper A null")
    t |> equal(changed() $(var _a, b) { b.decls[0].body.body[0].body_s = new CirStmt(s = "null"); }, "{s}.body_s: builder none, Dumper A null")
    t |> equal(changed() $(var _a, b) { b.decls[0].k = "global"; }, "decl 0 (main).k: builder func, Dumper A global")
    t |> equal(changed() $(var _a, b) { b.decls[0].c_name = "x"; }, "decl 0 (x).c_name: builder main, Dumper A x")
    t |> equal(changed() $(var _a, b) { b.decls[0].is_static = true; }, "decl 0 (main).static: builder false, Dumper A true")
    t |> equal(changed() $(var _a, b) { b.decls[0].is_extern = true; }, "decl 0 (main).extern: builder false, Dumper A true")
    t |> equal(changed() $(var _a, b) { b.decls[0].from_func = "f"; }, "decl 0 (main).from_func: builder , Dumper A f")
    t |> equal(changed() $(var _a, b) { b.decls[0].params |> push(CirParam(t = 0)); }, "decl 0 (main).params: builder , Dumper A :int/32s")
    t |> equal(changed() $(var _a, b) { b.decls[0].init = read_short(); }, "decl 0 (main).init: builder none, Dumper A cast")
}

[test(description = "the census comparison: equal censuses, then the first keys whose counts differ, both counts each")]
def test_census_difference(t : T?) {
    var a <- unit_returning(read_short())
    var b <- unit_returning(read_short())
    t |> equal(census_difference(a, b), "")
    b.decls[0].body.body[0].e.cast_kind = "NoOp"
    t |> success(starts_with(census_difference(a, b), "chain\tIntegralCast > LValueToRValue builder 1, Dumper A 0 | chain\tNoOp > LValueToRValue builder 0, Dumper A 1"), census_difference(a, b))
    // four casts of other kinds: more keys differ than the three shown
    var chain = new CirExpr(e = "ref", t = 1, name = "s")
    for (kind in fixed_array("LValueToRValue", "BitCast", "FloatingCast", "PointerToBoolean", "NoOp")) {
        chain = new CirExpr(e = "cast", t = 0, cast_kind = kind, a = chain)
    }
    delete_expr(b.decls[0].body.body[0].e)
    b.decls[0].body.body[0].e = chain
    t |> equal(length(split(census_difference(a, b), " | ")), 3, census_difference(a, b))
    delete_tu(a)
    delete_tu(b)
}

[test(description = "the ratchet's keys: a unit's dialect and file stem; a list's lines, its comments aside")]
def test_ratchet(t : T?) {
    t |> equal(ratchet_key("msvc", "suites/x/00012.c"), "msvc 00012")
    t |> equal(ratchet_key("linux", "pr34.c.c"), "linux pr34")
    let keys <- ratchet_keys("# a comment\nlinux 00001\n\nmsvc 00002\n")
    var listed <- [for (k in keys(keys)); k]
    sort(listed)
    t |> equal(join(listed, ","), "linux 00001,msvc 00002")
}

[test(description = "a ratchet's text: the listed keys and the run's byte-identical ones, sorted, a listed key the run did not compare kept")]
def test_ratchet_text(t : T?) {
    let listed <- ratchet_keys("linux 00009\nmsvc 00001\n")
    let text = ratchet_text(listed, ["msvc 00001", "linux 00002"])
    t |> equal(text, "# units whose Dumper C C-IR is Dumper A's byte for byte (compare/types/run.das); the ratchet, kept sorted\nlinux 00002\nlinux 00009\nmsvc 00001\n")
}

[test(description = "over a whole suite a listed unit the run did not compare under one of its dialects is stale, and the update drops it; a key of a dialect the run left out stays")]
def test_ratchet_stale(t : T?) {
    let listed <- ratchet_keys("linux 00001\nlinux 00007\nmsvc 00007\n")
    let seen <- {"linux 00001" => true}
    let stale <- ratchet_stale(listed, seen, ["linux"])
    t |> equal(join(stale, ","), "linux 00007")
    t |> equal(ratchet_text(listed, ["linux 00001"], stale), "# units whose Dumper C C-IR is Dumper A's byte for byte (compare/types/run.das); the ratchet, kept sorted\nlinux 00001\nmsvc 00007\n")
}

[test(description = "a ratchet file that does not exist is an error; a unit named on the command line is no suite's: never checked against the list nor written to it", timeout = 600)]
def test_ratchet_runs(t : T?) {
    let missing = path_join(test_temp_dir(), "no_such_ratchet.txt")
    t |> equal(run_types(TypesArgs(dialect <- ["linux"], ratchet = missing, units <- ["{FIXTURES}/differs.c"])), 1)
    t |> success(!stat(missing).is_reg)
    let ratchet = path_join(test_temp_dir(), "ratchet.txt")
    let text = "# a list\nlinux differs\n"
    fwrite(ratchet, text)
    t |> equal(run_types(TypesArgs(dialect <- ["linux"], ratchet = ratchet, update_ratchet = true, units <- ["{FIXTURES}/conversions.c", "{FIXTURES}/differs.c"])), 0)
    t |> equal(fread(ratchet), text)
}

[test(description = "the refusal half's counts: a unit Dumper A failed on that Dumper C refuses at a place, at none, or builds")]
def test_count_refusals(t : T?) {
    var n : TypesTotals
    t |> equal(count_types(n, TypesResult(unit = "a.c", dialect = "linux", dumper_error = "a.c:1:2: x", builder_error = "builder: a.c:1:2: y")), "a.c [linux]: Dumper A failed: a.c:1:2: x; Dumper C: builder: a.c:1:2: y")
    t |> equal(count_types(n, TypesResult(unit = "b.c", dialect = "msvc", dumper_error = "z", builder_error = "parser: cannot read b.c")), "b.c [msvc]: Dumper A failed: z; Dumper C refuses it at no place: parser: cannot read b.c")
    t |> equal(count_types(n, TypesResult(unit = "c.c", dialect = "linux", dumper_error = "w")), "c.c [linux]: Dumper A failed: w; Dumper C accepts it")
    t |> equal("{n.dumper_failed} {n.c_refuses} {n.c_unplaced} {n.c_accepts} {n.refused}", "3 1 1 1 0")
    t |> equal(describe_types_totals("x", n), "x: 3 units, 3 Dumper A failed (1 Dumper C refuses at a place, 1 at none, 1 accepts), 0 refused, 0 whole table, 0 C-IR, 0 census, 0 bytes agree, 0 differ; byte-identical: aggregates 0/0, scalar-only 0/0, core (no array) 0/0")
}

[test(description = "a run's counts: Dumper A failed, a unit with aggregates refused or byte-identical, a scalar-only one refused, agreeing, differing in the table, the C-IR or the census")]
def test_count(t : T?) {
    var n : TypesTotals
    t |> equal(count_types(n, TypesResult(unit = "a.c", dialect = "linux", dumper_error = "boom")), "a.c [linux]: Dumper A failed: boom; Dumper C accepts it")
    t |> equal(count_types(n, TypesResult(unit = "b.c", dialect = "msvc", aggregate = true, builder_error = "builder: x")), "b.c [msvc, aggregate]: refused: builder: x")
    t |> equal(count_types(n, TypesResult(unit = "c.c", dialect = "msvc", aggregate = true, whole = true, cir = true, census = true, bytes = true)), "")
    t |> equal(count_types(n, TypesResult(unit = "d.c", dialect = "linux", builder_error = "parser: y")), "d.c [linux]: refused: parser: y")
    t |> equal(count_types(n, TypesResult(unit = "e.c", dialect = "linux", whole = true, cir = true, census = true, bytes = true, core = true)), "")
    t |> equal(count_types(n, TypesResult(unit = "f.c", dialect = "linux", whole = true, cir = true, bytes = true, difference = "census z")), "f.c [linux]: differs: census z")
    t |> equal(count_types(n, TypesResult(unit = "g.c", dialect = "linux", census = true, core = true, difference = "table entry 0: z")), "g.c [linux, core]: differs: table entry 0: z")
    t |> equal(count_types(n, TypesResult(unit = "h.c", dialect = "linux", whole = true, census = true, difference = "C-IR x")), "h.c [linux]: differs: C-IR x")
    t |> equal(describe_types_totals("all", n), "all: 8 units, 1 Dumper A failed (0 Dumper C refuses at a place, 0 at none, 1 accepts), 2 refused, 4 whole table, 3 C-IR, 4 census, 3 bytes agree, 3 differ; byte-identical: aggregates 1/2, scalar-only 2/5, core (no array) 1/2")
}

// the fixture `name` compared under `dialect` as `whole/cir/census/bytes/aggregate`, the builder's error
// or the differences after it
def private compared(name, dialect : string) : string {
    let r = compare_types("{FIXTURES}/{name}", target_by_name(dialect))
    return "Dumper A: {r.dumper_error}" if (!empty(r.dumper_error))
    let shape = "{r.whole}/{r.cir}/{r.census}/{r.bytes}/{r.aggregate}"
    return !empty(r.builder_error) ? "{shape} {r.builder_error}" : empty(r.difference) ? shape : "{shape} {r.difference}"
}

[test(description = "the fixtures through Dumper A and the builder under both dialects: every conversion group agrees in the table, the C-IR, the census and byte for byte, an aggregate's initializer holding an `offsetof` and the constant forms with clang's `__builtin_constant_p` answers among them; declarations in branches, a loop body and an old-style parameter list, a type only an expression names and an own header's typedef agree; a unit clang types otherwise differs in all four", timeout = 600)]
def test_fixtures(t : T?) {
    for (dialect in ["linux", "msvc"]) {
        t |> run(dialect) @(t : T?) {
            t |> equal(compared("conversions.c", dialect), "true/true/true/true/false")
            t |> equal(compared("redeclared.c", dialect), "true/true/true/true/false")
            t |> equal(compared("walk_bodies.c", dialect), "true/true/true/true/false")
            t |> equal(compared("expr_only.c", dialect), "true/true/true/true/false")
            t |> equal(compared("header.c", dialect), "true/true/true/true/false")
            t |> equal(compared("decl_order.c", dialect), "true/true/true/true/false")
            t |> equal(compared("expr_first.c", dialect), "true/true/true/true/false")
            t |> equal(compared("aggregate.c", dialect), "true/true/true/true/true")
            t |> equal(compared("constants.c", dialect), "true/true/true/true/true")
            t |> equal(compared("differs.c", dialect), "true/true/true/true/false")
            t |> equal(compared("refused.c", dialect), "false/false/false/false/false builder: {FIXTURES}/refused.c:4:12: a prefixed string literal is not typed yet")
            let generic = compare_types("{FIXTURES}/generic.c", target_by_name(dialect))
            t |> equal(generic.dumper_error, "{FIXTURES}/generic.c:2:9: unsupported expression `GenericSelectionExpr`")
            t |> equal(generic.builder_error, "parser: {FIXTURES}/generic.c:2:9: a generic selection (_Generic) is not parsed")
        }
    }
}

[test(description = "has_aggregate takes a union and an enum")]
def test_aggregate_kinds(t : T?) {
    t |> success(has_aggregate([CirType(k = "union", name = "U")]))
    t |> success(has_aggregate([CirType(k = "enum", name = "E")]))
}

[test(description = "the builder's C-IR refuses a unit the parser refuses, a file the preprocessor cannot read, and an #error the preprocessor reaches through an evaluated #if, each naming the step", timeout = 600)]
def test_builder_refusals(t : T?) {
    let dir = path_join(test_temp_dir(), "edges")
    mkdir_rec(dir)
    let generic = path_join(dir, "generic.c")
    fwrite(generic, "int x = _Generic(1, int: 2, default: 3);\n")
    var error : string
    var tu : CirTu
    builder_tu(generic, target_lp64_linux(), tu, error)
    t |> success(starts_with(error, "parser: "), error)
    delete_tu(tu)
    error = ""
    var missing : CirTu
    builder_tu(path_join(dir, "missing.c"), target_lp64_linux(), missing, error)
    t |> success(starts_with(error, "parser: cannot read "), error)
    delete_tu(missing)
    error = ""
    let evaluated = path_join(dir, "evaluated.c")
    fwrite(evaluated, "#if 1 + 1\n#error boom\n#endif\nint x;\n")
    var stood_in : CirTu
    builder_tu(evaluated, target_lp64_linux(), stood_in, error)
    t |> success(starts_with(error, "parser: ") && find(error, "#error boom") >= 0, error)
    delete_tu(stood_in)
}

// `a * a` as `SQ(a)` expands it: the product the whole expansion of site `site` with argument
// text `arg`, each `a` a copy of its argument, the left one named `name` when it is not empty
def private square(site : int; arg : string = "a"; name : string = "") : CirExpr? {
    var x = new CirExpr(e = "bin", op = "mul", t = 0, a = new CirExpr(e = "ref", t = 0, name = "a", macro = name), b = new CirExpr(e = "ref", t = 0, name = "a"))
    x.fn_macro |> emplace(CirMacroUse(m = 0, site = site, args <- [arg]))
    x.a.macro_args |> push(CirMacroArg(site = site, k = 0))
    x.b.macro_args |> push(CirMacroArg(site = site, k = 0))
    return x
}

// a unit returning `e` whose `macros` table holds `SQ(x)` with `uses`
def private squared_unit(var e : CirExpr?; uses : int) : CirTu {
    var tu <- unit_returning(e)
    tu.macros |> emplace(CirMacro(name = "SQ", params <- ["x"], file = "m.c", line = 1, text = "#define SQ(x) ((x) * (x))", uses <- [uses]))
    return <- tu
}

// the counts of Dumper C's unit returning `ours` (its uses `ours_uses`) held against Dumper A's
// returning `theirs`, as `matched/missing/extra` per field, then each missing line
def private macro_counts(var ours, theirs : CirExpr?; ours_uses : int = 2; theirs_uses : int = 2) : string {
    var o <- squared_unit(ours, ours_uses)
    var th <- squared_unit(theirs, theirs_uses)
    let c <- compare_macro_fields(o, th)
    delete_tu(o)
    delete_tu(th)
    let counts = "{c.names_matched}/{c.names - c.names_matched}/{c.names_extra} {c.uses_matched}/{c.uses - c.uses_matched}/{c.uses_extra} {c.copies_matched}/{c.copies - c.copies_matched}/{c.copies_extra} {c.macros_matched}/{c.macros - c.macros_matched}/{c.macros_extra} order {c.uses_order} known {c.uses_known}"
    return join([counts, join(c.missing, "; ")], " | ")
}

[test(description = "the macro fields of two units node by node: equal marks under other site ids match; a name, an expansion, a copy or a table entry of Dumper A that Dumper C lacks or holds otherwise is missing, one of Dumper C alone is extra; a use only Dumper C counts is no difference; one node's expansions in another order are counted")]
def test_macro_fields(t : T?) {
    t |> equal(macro_counts(square(7, "a", "N"), square(3, "a", "N")), "1/0/0 1/0/0 2/0/0 1/0/0 order 0 known 0 | ")
    t |> equal(macro_counts(square(0), square(0, "a", "N")), "0/1/0 1/0/0 2/0/0 1/0/0 order 0 known 0 | decl 0 (main).body.0.e.a: macro N, Dumper C ''")
    t |> equal(macro_counts(square(0, "a", "N"), square(0)), "0/0/1 1/0/0 2/0/0 1/0/0 order 0 known 0 | ")
    t |> equal(macro_counts(square(0, "b"), square(0)),
               "0/0/0 0/1/1 0/2/2 1/0/0 order 0 known 0 | decl 0 (main).body.0.e: fn_macro SQ@m.c:1(a); decl 0 (main).body.0.e.a: macro_args SQ@m.c:1(a) #0; decl 0 (main).body.0.e.b: macro_args SQ@m.c:1(a) #0")
    t |> equal(macro_counts(square(0), square(0), 2, -1), "0/0/0 1/0/0 2/0/0 1/0/0 order 0 known 1 | ")
    t |> equal(macro_counts(square(0), square(0), 1, 2), "0/0/0 1/0/0 2/0/0 0/1/0 order 0 known 0 | macro SQ: uses[0] 1 / 2 (Dumper C / Dumper A)")
    var ours = square(0)
    var theirs = square(0)
    ours.fn_macro |> emplace(CirMacroUse(m = 0, site = 1, args <- ["c"]))
    var first <- [CirMacroUse(m = 0, site = 1, args <- ["c"])]
    first |> push_clone(theirs.fn_macro[0])
    delete theirs.fn_macro
    theirs.fn_macro <- first
    t |> equal(macro_counts(ours, theirs), "0/0/0 2/0/0 2/0/0 1/0/0 order 1 known 0 | ")
    var o <- squared_unit(square(0), 2)
    var th <- squared_unit(square(0), 2)
    o.macros |> emplace(CirMacro(name = "ID", params <- ["x"], file = "m.c", line = 2, text = "#define ID(x) x", uses <- [1]))
    th.macros[0].line = 9
    let c <- compare_macro_fields(o, th)
    t |> equal(c.macros_extra, 2)
    // a use's macro is its name, file and line: the expansion and its copies differ with the entry
    t |> equal(join(c.missing, "; "), "decl 0 (main).body.0.e: fn_macro SQ@m.c:9(a); decl 0 (main).body.0.e.a: macro_args SQ@m.c:9(a) #0; decl 0 (main).body.0.e.b: macro_args SQ@m.c:9(a) #0; macro SQ at m.c:9: no entry of Dumper C")
    t |> equal(join(c.extra, "; "), "decl 0 (main).body.0.e: fn_macro SQ@m.c:1(a); decl 0 (main).body.0.e.a: macro_args SQ@m.c:1(a) #0; decl 0 (main).body.0.e.b: macro_args SQ@m.c:1(a) #0; macro SQ at m.c:1; macro ID at m.c:2")
    var sum : MacroCounts
    sum += c
    sum += c
    t |> equal(macro_missing(sum), 8)
    t |> success(macros_failed(TypesArgs(macros = true), sum))
    t |> success(!macros_failed(TypesArgs(), sum))
    t |> success(!macros_failed(TypesArgs(macros = true), MacroCounts()))
    t |> equal(describe_macro_counts("x", sum), "x macro fields over 2 units: Dumper A's marks matched/missing, Dumper C's extra - macro 0/0, 0; fn_macro 0/2, 2 (0 nodes in another order); macro_args 0/4, 4; macros 0/2, 4 (0 uses only Dumper C knows)")
    delete_tu(o)
    delete_tu(th)
}

[test(description = "run_types with --macros: a byte-identical unit's macro fields agree with Dumper A's, Dumper C's statement macro alone counted, under both dialects; run.das prints the counts and, with --show-extra, each mark of Dumper C alone", timeout = 600)]
def test_run_types_macros(t : T?) {
    t |> equal(run_types(TypesArgs(dialect <- ["linux"], units <- ["{FIXTURES}/macros.c"], macros = true)), 0)
    let argv <- [get_das_root() + "/bin/daslang", "-load_module", "dasCRuntime", "-load_module", "c_runtime", "-load_module", "fetch/dasFlex", "compare/types/run.das", "--",
                 "--macros", "--show-extra", "{FIXTURES}/macros.c"]
    var out : string
    t |> equal(run_and_capture(argv, out, 600.0), 0)
    t |> success(find(out, "total macro fields over 2 units: Dumper A's marks matched/missing, Dumper C's extra - macro 6/0, 0; fn_macro 12/0, 2 (0 nodes in another order); macro_args 20/0, 4; macros 6/0, 2 (0 uses only Dumper C knows)") >= 0, out)
    t |> success(find(out, "macros.c [msvc]: macro fields, Dumper C alone: decl 0 (main).body.3: fn_macro SET@{FIXTURES}/macros.c:9(&a, POS_B)") >= 0, out)
    let quiet <- [get_das_root() + "/bin/daslang", "-load_module", "dasCRuntime", "-load_module", "c_runtime", "-load_module", "fetch/dasFlex", "compare/types/run.das", "--",
                  "--macros", "--dialect", "linux", "{FIXTURES}/macros.c"]
    var plain : string
    t |> equal(run_and_capture(quiet, plain, 600.0), 0)
    t |> success(find(plain, "linux macro fields over 1 units") >= 0 && find(plain, "Dumper C alone") < 0, plain)
}

[test(description = "run_types: a unit that agrees passes, a refused one fails, no unit fails; the c-testsuite folder missing is an error; run.das as a child prints the totals", timeout = 600)]
def test_run_types(t : T?) {
    t |> equal(run_types(TypesArgs(dialect <- ["linux"], units <- ["{FIXTURES}/conversions.c"])), 0)
    t |> equal(run_types(TypesArgs(dialect <- ["linux"], units <- ["{FIXTURES}/refused.c"])), 1)
    t |> equal(run_types(TypesArgs()), 1)
    var error : string
    let units <- c_testsuite_units(test_temp_dir(), error)
    t |> success(ends_with(error, "is missing (fetch it with suites/c_testsuite/fetch.sh)") && empty(units), error)
    let argv <- [get_das_root() + "/bin/daslang", "-load_module", "dasCRuntime", "-load_module", "c_runtime", "-load_module", "fetch/dasFlex", "compare/types/run.das", "--",
                 "--dialect", "linux", "{FIXTURES}/conversions.c"]
    var out : string
    t |> equal(run_and_capture(argv, out, 600.0), 0)
    t |> success(find(out, "total: 1 units, 0 Dumper A failed (0 Dumper C refuses at a place, 0 at none, 0 accepts), 0 refused, 1 whole table, 1 C-IR, 1 census, 1 bytes agree, 0 differ; byte-identical: aggregates 0/0, scalar-only 1/1, core (no array) 0/0") >= 0, out)
}

// what run.das prints for fixture `unit` under linux, run as a child
def private run_das_output(unit : string) : string {
    let argv <- [get_das_root() + "/bin/daslang", "-load_module", "dasCRuntime", "-load_module", "c_runtime", "-load_module", "fetch/dasFlex", "compare/types/run.das", "--",
                 "--dialect", "linux", "{FIXTURES}/{unit}"]
    var out : string
    run_and_capture(argv, out, 600.0)
    return out
}

[test(description = "run.das's totals count the aggregate units and their byte-identical ones: a unit whose initializer the builder refuses, a record initialized with its own `offsetof` and an aligned record, each byte for byte", timeout = 600)]
def test_run_types_aggregates(t : T?) {
    let refused = run_das_output("aggregate_refused.c")
    t |> success(find(refused, "total: 1 units, 0 Dumper A failed (0 Dumper C refuses at a place, 0 at none, 0 accepts), 1 refused, 0 whole table, 0 C-IR, 0 census, 0 bytes agree, 0 differ; byte-identical: aggregates 0/1, scalar-only 0/0") >= 0, refused)
    for (unit in ["aggregate.c", "aligned_record.c"]) {
        let identical = run_das_output(unit)
        t |> success(find(identical, "total: 1 units, 0 Dumper A failed (0 Dumper C refuses at a place, 0 at none, 0 accepts), 0 refused, 1 whole table, 1 C-IR, 1 census, 1 bytes agree, 0 differ; byte-identical: aggregates 1/1, scalar-only 0/0") >= 0, identical)
    }
}


[test(description = "a unit agreeing in all but its bytes differs; the gcc-torture corpus unfetched is an error; a ratchet key of a name with no dot")]
def test_count_bytes_and_corpus(t : T?) {
    var n : TypesTotals
    t |> equal(count_types(n, TypesResult(unit = "i.c", dialect = "linux", whole = true, cir = true, census = true, difference = "bytes line 1: x")), "i.c [linux]: differs: bytes line 1: x")
    t |> equal(n.differ, 1)
    var error : string
    let units <- gcc_torture_units(test_temp_dir(), error)
    t |> success(empty(units) && ends_with(error, "is missing (fetch it with suites/gcc_torture/fetch.sh)"), error)
    t |> equal(ratchet_key("linux", "x/00012"), "linux 00012")
}

// a fetched c-testsuite under a new root holding the fixtures `names`, and that root
def private suite_root(name : string; names : array<string>) : string {
    let root = path_join(test_temp_dir(), name)
    let folder = path_join(root, "suites/c_testsuite/fetch/c-testsuite/tests/single-exec")
    mkdir_rec(folder)
    for (unit in names) {
        fwrite(path_join(folder, unit), fread("{FIXTURES}/{unit}"))
    }
    return root
}

[test(description = "a whole-suite ratchet run: a listed unit no longer byte-identical fails it and nothing is written though another grew; a listed unit the suite no longer holds is reported and the update drops it", timeout = 900)]
def test_ratchet_suite_runs(t : T?) {
    let root = suite_root("suite", ["conversions.c", "refused.c"])
    let ratchet = path_join(root, "ratchet.txt")
    let regressed = "# list\nlinux refused\n"
    fwrite(ratchet, regressed)
    t |> equal(run_types(TypesArgs(c_testsuite = true, root = root, dialect <- ["linux"], ratchet = ratchet, update_ratchet = true)), 1)
    t |> equal(fread(ratchet), regressed)
    fwrite(ratchet, "# list\nlinux nosuch\n")
    t |> equal(run_types(TypesArgs(c_testsuite = true, root = root, dialect <- ["linux"], ratchet = ratchet, update_ratchet = true)), 0)
    t |> equal(fread(ratchet), "# units whose Dumper C C-IR is Dumper A's byte for byte (compare/types/run.das); the ratchet, kept sorted\nlinux conversions\n")
}

[test(description = "a whole-suite run with the refusal lists: Dumper A's refusal of a unit is written by the update with the unit's folder taken out, a listed refusal replaced; a unit Dumper C refuses at a place joins the refused ratchet; a listed unit Dumper A accepts, or one no longer refused, fails the run and nothing is written; a list that is no file is an error", timeout = 900)]
def test_refusal_suite_runs(t : T?) {
    let root = suite_root("refusals", ["conversions.c", "generic.c"])
    let identical = path_join(root, "identical.txt")
    let refused = path_join(root, "refused.txt")
    let refusals = path_join(root, "refusals.txt")
    fwrite(identical, "# list\n")
    fwrite(refused, "# list\n")
    fwrite(refusals, "# list\nlinux generic\told\n")
    t |> equal(run_types(TypesArgs(c_testsuite = true, root = root, dialect <- ["linux"], ratchet = identical, refused_ratchet = refused, refusals = refusals, update_ratchet = true)), 0)
    t |> equal(fread(refusals), "{REFUSAL_LIST_HEADER}linux generic\tgeneric.c:2:9: unsupported expression `GenericSelectionExpr`\n")
    t |> equal(fread(refused), "{REFUSED_HEADER}linux generic\n")
    t |> equal(fread(identical), "{IDENTICAL_HEADER}linux conversions\n")
    let accepted = "# list\nlinux conversions\tx\n"
    fwrite(refusals, accepted)
    fwrite(refused, "# list\n")
    t |> equal(run_types(TypesArgs(c_testsuite = true, root = root, dialect <- ["linux"], refused_ratchet = refused, refusals = refusals, update_ratchet = true)), 1)
    t |> equal(fread(refusals), accepted)
    t |> equal(fread(refused), "# list\n")
    fwrite(refused, "# list\nlinux conversions\n")
    fwrite(refusals, "# list\n")
    t |> equal(run_types(TypesArgs(c_testsuite = true, root = root, dialect <- ["linux"], refused_ratchet = refused, refusals = refusals, update_ratchet = true)), 1)
    t |> equal(fread(refusals), "# list\n")
    t |> equal(run_types(TypesArgs(c_testsuite = true, root = root, dialect <- ["linux"], refusals = path_join(root, "none.txt"))), 1)
}

[test(description = "a suite unit against the lists: one Dumper A refuses keeps its refusal and joins the refused ratchet only when Dumper C refuses it at a place; a listed refusal Dumper A no longer makes, or a listed refused unit no longer refused at a place, regresses")]
def test_note_suite_unit(t : T?) {
    let args = TypesArgs(ratchet = "r", refused_ratchet = "c", refusals = "a")
    var lists : SuiteLists
    note_suite_unit(lists, args, "/s/00001.c", TypesResult(dialect = "linux", dumper_error = "/s/00001.c:1:2: x", builder_error = "builder: /s/00001.c:1:2: y"))
    note_suite_unit(lists, args, "/s/00002.c", TypesResult(dialect = "linux", dumper_error = "/s/00002.c:1:2: x", builder_error = "parser: cannot read /s/00002.c"))
    note_suite_unit(lists, args, "/s/00003.c", TypesResult(dialect = "msvc", dumper_error = "z"))
    t |> equal(join(lists.refused, ","), "linux 00001")
    t |> equal(lists.refusals?["linux 00001"] ?? "?", "00001.c:1:2: x")
    t |> equal(lists.refusals?["linux 00002"] ?? "?", "00002.c:1:2: x")
    t |> equal(lists.refusals?["msvc 00003"] ?? "?", "z")
    t |> equal(lists.regressed, 0)
    lists.refusals_listed["linux 00004"] = "x"
    lists.refused_listed["linux 00002"] = true
    note_suite_unit(lists, args, "/s/00004.c", TypesResult(dialect = "linux", bytes = true))
    note_suite_unit(lists, args, "/s/00002.c", TypesResult(dialect = "linux", dumper_error = "x", builder_error = "parser: cannot read /s/00002.c"))
    t |> equal(lists.regressed, 2)
    t |> equal(join(lists.identical, ","), "linux 00004")
    t |> success(key_exists(lists.seen, "linux 00004") && key_exists(lists.seen, "msvc 00003"))
}

[test(description = "the gcc-torture corpus is every top-level .c file of the execute folder, sorted, whatever expected_pass.txt lists")]
def test_gcc_units_all(t : T?) {
    let root = path_join(test_temp_dir(), "torture")
    let folder = path_join(root, "suites/gcc_torture/fetch/gcc/gcc/testsuite/gcc.c-torture/execute")
    mkdir_rec(path_join(folder, "ieee"))
    for (name in ["b.c", "a.c", "notes.txt", "ieee/c.c"]) {
        fwrite(path_join(folder, name), "int main(void) \{ return 0; \}\n")
    }
    var error : string
    let units <- gcc_torture_units(root, error)
    t |> equal(error, "")
    t |> equal(join([for (u in units); base_name(u)], ","), "a.c,b.c")
}
