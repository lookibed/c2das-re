options gen2
options stack = 262144
require dastest/testing_boost public
require strings
require daslib/strings_boost
require ../c_ir.das

//! `frontend/c_types.das`'s sugar entries: a typedef name's or a `typeof`'s pool type beside the
//! canonical one it names, built by hand (`c_sugared`); their identity through `unqualified`, the
//! composites over them, their qualifiers, `c_canonical`, and the table, which takes only canonical
//! types from them; then the entries a unit's typedef names and `typeof`s make.

// a builder over linux with an empty unit, handed to `blk`
def private with_builder(blk : block<(var r : CIr) : void>) {
    var r = new CIr
    c_ir_open(*r, target_lp64_linux(), "")
    blk |> invoke(*r)
    delete_tu(r.tu)
    unsafe {
        delete r
    }
}

def private int_of(var r : CIr) : int {
    var t = CirType(k = "int", w = 32, is_signed = true, spell = "int")
    return c_pool_type(r, t)
}

[test(description = "a typedef entry: its own id over the canonical one, which unqualified and c_canonical give; one entry per name and target, two names apart")]
def test_typedef_entry(t : T?) {
    with_builder() $(var r : CIr) {
        let i = int_of(r)
        let td = c_sugared(r, 7, i)
        t |> success(td != i)
        t |> equal(r.unqualified[td], i)
        t |> equal(r.quals[td], 0)
        t |> equal(r.sugar_of[td], 7)
        t |> equal(r.written[td], i)
        t |> equal(r.pool[td].k, "int")
        t |> equal(c_canonical(r, td), i)
        t |> equal(c_sugared(r, 7, i), td)
        let other = c_sugared(r, 8, i)
        t |> success(other != td)
        t |> equal(r.unqualified[other], i)
        t |> equal(r.sugar_of[i], -1)
        t |> equal(r.written[i], -1)
        t |> equal(c_canonical(r, i), i)
    }
}

[test(description = "qualifiers over a typedef entry keep it as written; a typedef of a qualified type carries its qualifiers; a typedef of a typedef names the inner entry")]
def test_typedef_quals(t : T?) {
    with_builder() $(var r : CIr) {
        let i = int_of(r)
        let ci = c_qualified(r, i, C_CONST)
        let td = c_sugared(r, 7, i)
        let ctd = c_qualified(r, td, C_CONST)
        t |> success(ctd != ci)
        t |> equal(r.written[ctd], td)
        t |> equal(r.unqualified[ctd], i)
        t |> equal(r.quals[ctd], C_CONST)
        t |> equal(c_canonical(r, ctd), ci)
        let cv = c_qualified(r, ctd, C_VOLATILE)
        t |> equal(r.written[cv], td)
        t |> equal(r.quals[cv], C_CONST | C_VOLATILE)
        let civ = c_qualified(r, i, C_CONST | C_VOLATILE)
        t |> equal(c_canonical(r, cv), civ)
        let tci = c_sugared(r, 9, ci)
        t |> equal(r.quals[tci], C_CONST)
        t |> equal(r.unqualified[tci], i)
        t |> equal(c_canonical(r, tci), ci)
        t |> equal(c_qualified(r, tci, C_CONST), tci)
        let tt = c_sugared(r, 10, td)
        t |> equal(r.written[tt], td)
        t |> equal(r.unqualified[tt], i)
        t |> equal(c_canonical(r, tt), i)
    }
}

[test(description = "a pointer, an array and a function over typedef entries: entries of their own, keyed by the parts as written, unqualified the composite of the canonical parts")]
def test_sugared_composites(t : T?) {
    with_builder() $(var r : CIr) {
        let i = int_of(r)
        let ci = c_qualified(r, i, C_CONST)
        let td = c_sugared(r, 7, i)
        let ctd = c_qualified(r, td, C_CONST)
        let pi = c_pointer(r, i)
        let p = c_pointer(r, td)
        t |> success(p != pi)
        t |> equal(r.pool[p].to, td)
        t |> equal(r.unqualified[p], pi)
        t |> equal(c_pointer(r, td), p)
        let pci = c_pointer(r, ci)
        let pctd = c_pointer(r, ctd)
        t |> equal(r.unqualified[pctd], pci)
        let ppi = c_pointer(r, pi)
        let pp = c_pointer(r, p)
        t |> equal(r.unqualified[pp], ppi)
        let ai = c_array(r, i, 3)
        let a = c_array(r, td, 3)
        t |> equal(r.unqualified[a], ai)
        let aci = c_array(r, ci, 3)
        let ca = c_qualified(r, a, C_CONST)
        t |> equal(r.pool[ca].elem, ctd)
        t |> equal(r.unqualified[ca], aci)
        var plain <- [i, pi]
        let fi = c_function(r, i, plain, false)
        var params <- [ctd, p]
        let f = c_function(r, td, params, false)
        t |> equal(r.unqualified[f], fi)
        t |> equal(r.pool[f].params[1], p)
        t |> equal(c_canonical(r, f), fi)
        let cpi = c_qualified(r, pi, C_CONST)
        let cp = c_qualified(r, p, C_CONST)
        t |> equal(c_canonical(r, cp), cpi)
    }
}

[test(description = "a typedef entry of an array, a pointer or a function type: the entry's kind its target's; a qualified array typedef qualifies the canonical element, a function typedef takes no qualifier")]
def test_typedef_of_derived(t : T?) {
    with_builder() $(var r : CIr) {
        let i = int_of(r)
        let arr = c_array(r, i, 3)
        let ta = c_sugared(r, 7, arr)
        t |> equal(r.pool[ta].k, "array")
        t |> equal(r.unqualified[ta], arr)
        let const_arr = c_array(r, c_qualified(r, i, C_CONST), 3)
        t |> equal(c_qualified(r, ta, C_CONST), const_arr)
        let p = c_pointer(r, i)
        let tp = c_sugared(r, 8, p)
        t |> equal(r.pool[tp].k, "ptr")
        t |> equal(r.unqualified[tp], p)
        var none : array<int>
        let fn = c_function(r, i, none, false)
        let tf = c_sugared(r, 9, fn)
        t |> equal(r.pool[tf].k, "func")
        t |> equal(c_qualified(r, tf, C_CONST), tf)
        t |> equal(c_canonical(r, tf), fn)
    }
}

[test(description = "a typeof entry stands apart from a typedef entry of the same type; a typeof of a typedef entry names it")]
def test_typeof_entry(t : T?) {
    with_builder() $(var r : CIr) {
        let i = int_of(r)
        let ty = c_sugared(r, C_SUGAR_TYPEOF, i)
        let td = c_sugared(r, 7, i)
        t |> success(ty != td && ty != i)
        t |> equal(r.sugar_of[ty], C_SUGAR_TYPEOF)
        t |> equal(r.unqualified[ty], i)
        t |> equal(c_sugared(r, C_SUGAR_TYPEOF, i), ty)
        let tyd = c_sugared(r, C_SUGAR_TYPEOF, td)
        t |> success(tyd != ty)
        t |> equal(r.written[tyd], td)
        t |> equal(c_canonical(r, tyd), i)
    }
}

[test(description = "the table takes the canonical entry of every sugared type: a sugared type's use adds nothing a canonical use has not")]
def test_sugar_use_is_canonical(t : T?) {
    with_builder() $(var r : CIr) {
        let i = int_of(r)
        let td = c_sugared(r, 7, i)
        let p = c_pointer(r, c_qualified(r, td, C_CONST))
        let used = c_types_use(r, p)
        t |> equal(length(r.tu.types), 2)
        t |> equal(c_types_use(r, c_pointer(r, i)), used)
        let use_i = c_types_use(r, i)
        t |> equal(c_types_use(r, td), use_i)
        t |> equal(length(r.tu.types), 2)
        let ci = c_qualified(r, i, C_CONST)
        t |> equal(c_types_use(r, ci), use_i)
    }
}

// pool type `t` as C spells it, a typedef entry by its name, a `typeof` entry as `typeof(...)`
def private shown(r : CIr; var p : CParser; t : int) : string {
    if (r.sugar_of[t] >= 0) {
        return c_symbol_text(p.unit, r.sugar_of[t])
    } elif (r.sugar_of[t] == C_SUGAR_TYPEOF) {
        return "typeof({shown(r, p, r.written[t])})"
    } elif (r.written[t] >= 0) {
        let q = r.quals[t] & ~r.quals[r.written[t]]
        return "{(q & C_CONST) != 0 ? "const " : ""}{(q & C_VOLATILE) != 0 ? "volatile " : ""}{shown(r, p, r.written[t])}"
    } elif (r.pool[t].k == "ptr") {
        return "{shown(r, p, r.pool[t].to)}*"
    } elif (r.pool[t].k == "array") {
        return "{shown(r, p, r.pool[t].elem)}[{r.pool[t].count}]"
    } elif (r.pool[t].k == "func") {
        return "{shown(r, p, r.pool[t].ret)}({join([for (x in r.pool[t].params); shown(r, p, x)], ",")})"
    }
    return r.pool[t].k == "int" || r.pool[t].k == "float" ? r.pool[t].spell : r.pool[t].k
}

// the typedef and `typeof` entries the builder made for unit `text`, in pool order, each as
// `<entry>=<written>~<canonical>`; `error: ` and the builder's error
def private sugar_in(text : string) : string {
    var p : CParser
    c_parser_open_text(p, text, "t.c", false)
    let u = c_unit(p)
    return "parse error: {p.err}" if (p.failed)
    var r = new CIr
    c_ir_open(*r, target_lp64_linux(), "")
    let ok = c_ir_unit(*r, p, u)
    let listed <- [for (i in range(length(r.pool))); "{shown(*r, p, i)}={shown(*r, p, r.written[i])}~{shown(*r, p, r.unqualified[i])}"; where r.sugar_of[i] != -1]
    let res = ok ? join(listed, " ") : "error: {r.err}"
    delete_tu(r.tu)
    unsafe {
        delete r
    }
    return res
}

// the entries over a typedef or `typeof` entry the builder made for unit `text` (a qualified one,
// a pointer, an array or a function), in pool order, as `shown` spells them
def private over_sugar_in(text : string) : string {
    var p : CParser
    c_parser_open_text(p, text, "t.c", false)
    let u = c_unit(p)
    return "parse error: {p.err}" if (p.failed)
    var r = new CIr
    c_ir_open(*r, target_lp64_linux(), "")
    let ok = c_ir_unit(*r, p, u)
    let listed <- [for (i in range(length(r.pool))); shown(*r, p, i); where r.sugar_of[i] == -1 && r.unqualified[i] != i && r.written[i] != r.unqualified[i]]
    let res = ok ? join(listed, " ") : "error: {r.err}"
    delete_tu(r.tu)
    unsafe {
        delete r
    }
    return res
}

[test(description = "a typedef name's use makes its entry over the canonical type; two names of one type two entries of one canonical type; a typedef of a typedef names the inner entry")]
def test_typedef_uses(t : T?) {
    t |> run("one name") @(t : T?) {
        t |> equal(sugar_in("typedef int T; T x;"), "T=int~int")
    }
    t |> run("two names of one type") @(t : T?) {
        t |> equal(sugar_in("typedef int A, B; A a; B b;"), "A=int~int B=int~int")
    }
    t |> run("a typedef of a typedef") @(t : T?) {
        t |> equal(sugar_in("typedef int T; typedef T U; U u;"), "T=int~int U=T~int")
    }
    t |> run("a qualified typedef keeps its name under the qualifier") @(t : T?) {
        t |> equal(over_sugar_in("typedef int T; const T c;"), "const T")
    }
}

[test(description = "a typedef of an array, a pointer or a function type: an entry of that kind over the canonical type; a declarator over a typedef entry a composite of it")]
def test_typedef_derived_uses(t : T?) {
    t |> equal(sugar_in("typedef int A3[3]; typedef int *P; typedef int F(int); A3 a; P p; F *fp;"),
               "A3=int[3]~int[3] P=int*~int* F=int(int)~int(int)")
    t |> equal(over_sugar_in("typedef long L; L *lp;"), "L*")
}

[test(description = "typeof of an expression and of a type name: a typeof entry over the type, apart from a typedef entry")]
def test_typeof_uses(t : T?) {
    t |> equal(sugar_in("int i; typeof(i) j; typeof(int *) k;"), "typeof(int)=int~int typeof(int*)=int*~int*")
    t |> equal(sugar_in("typedef int T; T i; typeof(T) j;"), "T=int~int typeof(T)=T~int")
}

[test(description = "a typedef declared in a block shadows the outer one: one name, two entries over the two types, the outer one again past the block")]
def test_block_typedef(t : T?) {
    t |> equal(sugar_in("typedef short T; void f(void) \{ \{ typedef long T; T a; \} T b; \}"), "T=long~long T=short~short")
}
