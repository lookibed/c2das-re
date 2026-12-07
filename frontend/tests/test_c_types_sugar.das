options gen2
options stack = 262144
require dastest/testing_boost public
require ../c_ir.das

//! `frontend/c_types.das`'s sugar entries: a typedef name's or a `typeof`'s pool type beside the
//! canonical one it names, built by hand (`c_sugared`); their identity through `unqualified`, the
//! composites over them, their qualifiers, `c_canonical`, and the table, which takes only canonical
//! types from them.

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
        t |> equal(c_canonical(r, cv), c_qualified(r, i, C_CONST | C_VOLATILE))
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
        let p = c_pointer(r, td)
        t |> success(p != c_pointer(r, i))
        t |> equal(r.pool[p].to, td)
        t |> equal(r.unqualified[p], c_pointer(r, i))
        t |> equal(c_pointer(r, td), p)
        t |> equal(r.unqualified[c_pointer(r, ctd)], c_pointer(r, ci))
        let pp = c_pointer(r, p)
        t |> equal(r.unqualified[pp], c_pointer(r, c_pointer(r, i)))
        let a = c_array(r, td, 3)
        t |> equal(r.unqualified[a], c_array(r, i, 3))
        let ca = c_qualified(r, a, C_CONST)
        t |> equal(r.pool[ca].elem, ctd)
        t |> equal(r.unqualified[ca], c_array(r, ci, 3))
        var params <- [ctd, p]
        let f = c_function(r, td, params, false)
        var plain <- [i, c_pointer(r, i)]
        t |> equal(r.unqualified[f], c_function(r, i, plain, false))
        t |> equal(r.pool[f].params[1], p)
        t |> equal(c_canonical(r, f), r.unqualified[f])
        t |> equal(c_canonical(r, c_qualified(r, p, C_CONST)), c_qualified(r, c_pointer(r, i), C_CONST))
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
