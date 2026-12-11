options gen2
// the pipeline parses clang's JSON dump below the test's own frames
options stack = 1048576
require dastest/testing_boost public
require strings
require daslib/fio
require daslib/strings_boost
require ../pipeline.das
require ../tiers.das
require ../dumper_a.das
require ../cir.das
require ../../frontend/diff.das

//! `&p[i]` of a data pointer is C's `p + i` (`emit.das` `pointer_index_address`): das's pointer
//! index `p[i]` under `addr` is null-checked by the JIT and `-exe` (`docs/probe-findings.md`
//! F100), where C reads no element. gcc-torture pr15296 is the suite's instance. An array's
//! element and the address one past its end keep their spelling.

let FIXTURES = "converter/tests/fixtures"

// store_target_order.c's native output: each scalar store lands where the global its target reads
// points after the right side ran, each record store where it pointed before
let NATIVE_STORE = "stmt 0 5\nval 0 5 5\nop 0 5 5\nbf 0 5\nbf-val 0 5 5\nbf-op 0 5\nvol 0 5\nvol-val 0 5 5\nvol-op 0 5\npacked 0 5\nrec 8 0\nrec-comma 9 0\nrec-deref 9 0\nrec-chain 8 0 8\nlocal 5 0\n"

// the converted program at `das_path` prints `expected`, the native build's output, under interp, jit, exe and aot
def prints_native(t : T?; das_path, work_root, expected : string) {
    t |> run("the program prints what the native build prints under interp, jit, exe and aot") @(t : T?) {
        for (tier in ["interp", "jit", "exe", "aot"]) {
            var out : string
            let rc = run_tier(das_path, tier, path_join(work_root, tier), out, CONVERTED_MODULES)
            t |> equal(rc, 0, "{tier}: {out}")
            let lines = join([for (ln in split(out, "\n")); ln; where !(ln |> starts_with("[I] "))], "\n")
            t |> equal(lines, expected, tier)
        }
    }
}

[test]
def test_pointer_index_address(t : T?) {
    var dir_error : string
    let work_root = create_temp_directory("c2das_pointer_index_address", dir_error)
    t |> equal(dir_error, "")
    let native = native_run(default_clang(), ["-w", "-O0"], "{FIXTURES}/pointer_index_address.c", path_join(work_root, "native"), 60.0)
    t |> equal(native.built, true, native.output)
    t |> equal(native.output, "1 3 2 2\n4 10 6 10 4\n1\n")
    let res <- convert("{FIXTURES}/pointer_index_address.c", path_join(work_root, "out"), "linux", "", "")
    t |> equal(res.error, "")
    let text = res.das_text
    let das_path = res.das_path
    t |> run("the address of a pointer's element is the pointer sum, whatever the pointee, a negative index included") @(t : T?) {
        for (sum in ["var _t0 = v5 + 0", "var _t0 = w5 + 0", "var q : int? = p + 3", "*(p + k)", "*(q + -2)", "(rp + 1).y", "invoke(*(fp + 1), 5)", "*(pp[1] + 2)", "var e : int? = a + n"]) {
            t |> equal(text |> contains(sum), true, sum)
        }
        t |> equal(text |> contains("addr(v5[0])"), false, text)
    }
    t |> run("an array's element keeps addr, and the address one past its end the decay plus the length") @(t : T?) {
        for (kept in ["var p : int? = addr(a[0])", "var pp : int ?? = addr(rows[0])", "fixed_array<int?>(addr(m[0][0]), addr(m[1][0]))", "var end : int? = addr(a[0]) + 4"]) {
            t |> equal(text |> contains(kept), true, kept)
        }
    }
    prints_native(t, das_path, work_root, native.output)
    rmdir_rec(work_root)
}

[test]
def test_address_of_deref(t : T?) {
    var dir_error : string
    let work_root = create_temp_directory("c2das_address_of_deref", dir_error)
    t |> equal(dir_error, "")
    let native = native_run(default_clang(), ["-w", "-O0"], "{FIXTURES}/address_of_deref.c", path_join(work_root, "native"), 60.0)
    t |> equal(native.built, true, native.output)
    t |> equal(native.output, "1 2 7\n1\n1 5\n5 1\n1 1 1 2\n1 2\n")
    let res <- convert("{FIXTURES}/address_of_deref.c", path_join(work_root, "out"), "linux", "", "")
    t |> equal(res.error, "")
    let text = res.das_text
    let das_path = res.das_path
    t |> run("`&*E` is `E` itself: a pointer, a call, a cast, a function pointer, a stepped pointer, a read pointer, an array's decay") @(t : T?) {
        for (same in ["return p\n", "return address_of_deref__get()", "return reinterpret<r?>(q)", "return f\n", "var t : int? = _t0", "return *pp\n", "var first : int? = addr(a[0])"]) {
            t |> equal(text |> contains(same), true, same)
        }
        t |> equal(text |> contains("addr(*"), false, text)
    }
    prints_native(t, das_path, work_root, native.output)
    rmdir_rec(work_root)
}

[test]
def test_pointer_sum_order(t : T?) {
    var dir_error : string
    let work_root = create_temp_directory("c2das_pointer_sum_order", dir_error)
    t |> equal(dir_error, "")
    let native = native_run(default_clang(), ["-w", "-O0"], "{FIXTURES}/pointer_sum_order.c", path_join(work_root, "native"), 60.0)
    t |> equal(native.built, true, native.output)
    t |> equal(native.output, "4 0 8 12 16\n4 8 4 8 20\n4 6\naddr-index 4: 1 2\nc-sum 4: 1 2\nc-sum-rev 4: 2 1\npost 2 2\nthree 1: 3 1 2\ndiff 0: 1 3\nint-add 4: 2 3\nsub-of-index 3: 3 2\n")
    let res <- convert("{FIXTURES}/pointer_sum_order.c", path_join(work_root, "out"), "linux", "", "")
    t |> equal(res.error, "")
    let text = res.das_text
    t |> run("a returned pointer sum is held in a variable first, which the interpreter's fast call of the body does not see through") @(t : T?) {
        for (held in ["var _t0 = p + 1\n    return _t0\n", "var _t0 = p - 1\n    return _t0\n", "var _t0 = p + 3\n    return _t0\n"]) {
            t |> equal(text |> contains(held), true, held)
        }
        t |> equal(text |> contains("return p + "), false, text)
    }
    t |> run("of two operands with an effect the left one is held first, a pointer's or an integer's") @(t : T?) {
        for (held in ["var _t0 = pointer_sum_order__base()\n", "let _t2 = pointer_sum_order__idx()\n"]) {
            t |> equal(text |> contains(held), true, held)
        }
        t |> equal(text |> contains("pointer_sum_order__base() + pointer_sum_order__idx()"), false, text)
    }
    prints_native(t, res.das_path, work_root, native.output)
    rmdir_rec(work_root)
}

[test]
def test_pointer_operand_order(t : T?) {
    var dir_error : string
    let work_root = create_temp_directory("c2das_pointer_operand_order", dir_error)
    t |> equal(dir_error, "")
    let native = native_run(default_clang(), ["-w", "-O0"], "{FIXTURES}/pointer_operand_order.c", path_join(work_root, "native"), 60.0)
    t |> equal(native.built, true, native.output)
    t |> equal(native.output, "addr-index 2\nret-addr-index 2\naddr-index-sub 1\naddr-index-neg 4\naddr-base 4\naddr-top-neg 5\nsum 2\nret-sum 2\nsum-base 4\nsum-rev 2\nsub 4\nret-sub 4\nsub-top 5\ndiff 4\ndiff-p -1\nlocal-left 2\nconst-left-rev 2\nlocal-right 2\n")
    let res <- convert("{FIXTURES}/pointer_operand_order.c", path_join(work_root, "out"), "linux", "", "")
    t |> equal(res.error, "")
    let text = res.das_text
    t |> run("of one operand with an effect and one that reads what it writes, C's left one is held first") @(t : T?) {
        for (held in ["var _t0 = pointer_operand_order__p\n", " = pointer_operand_order__base()\n", " = pointer_operand_order__top()\n", " = pointer_operand_order__k\n"]) {
            t |> equal(text |> contains(held), true, held)
        }
        t |> equal(text |> contains("pointer_operand_order__p + pointer_operand_order__step()"), false, text)
        t |> equal(text |> contains("pointer_operand_order__base() + pointer_operand_order__k"), false, text)
    }
    t |> run("a local whose address is never taken and a constant stay in place") @(t : T?) {
        for (kept in ["lp + pointer_operand_order__step()", "pointer_operand_order__base() + 1", "pointer_operand_order__base() + n"]) {
            t |> equal(text |> contains(kept), true, kept)
        }
    }
    prints_native(t, res.das_path, work_root, native.output)
    rmdir_rec(work_root)
}

[test]
def test_pointer_operand_contexts(t : T?) {
    var dir_error : string
    let work_root = create_temp_directory("c2das_pointer_operand_contexts", dir_error)
    t |> equal(dir_error, "")
    let native = native_run(default_clang(), ["-w", "-O0"], "{FIXTURES}/pointer_operand_contexts.c", path_join(work_root, "native"), 60.0)
    t |> equal(native.built, true, native.output)
    let contexts = "| cond0 16\n| land0 16\nbase idx | lor0 4\nbase idx elif | elif0 4\nbase idx | case0 4\n| ret0 -1\nbase idx | cond1 4\nbase idx | land1 4\n| lor1 16\nthen | elif1 16\none | case1 16\nbase idx | ret1 4\nstep [2] step [4] step [6] | while\n[1] step [2] step [4] step | for\nstep step | do 4\ng base idx | comma 4\nf base idx | decl 1 4\nbase idx | macro 4\n| static 3 4\n"
    let siblings = "step step | arg-step 104\nkset base | arg-base 204\nkset base idx | arg-idx 204\nstep step | lib-args 1 4\nfirst base idx | binary 22\ng base idx | comma 0 4\nbase idx h | sum-h 5\nstep step | plus-step 13\nbase idx | offset 403\nbase idx | addr-k 304\ng | step-k 5\n"
    let sites = "step | index 1\nstep | deref-sum 1\nstep | paren-index 2\nsetk | deref-rev 2\nstep | store 70 3\nstep | compound 2 3\nsetfp | callee 100\nsetfp | deref-callee 100\nseths | member-callee 100\nsettab | table-callee 100\nseta | array 50\nstep | local 1\n| plain 2 201\nbump | effect 1\n| typed y 1\n"
    t |> equal(native.output, contexts + siblings + sites)
    let res <- convert("{FIXTURES}/pointer_operand_contexts.c", path_join(work_root, "out"), "linux", "", "")
    t |> equal(res.error, "")
    let text = res.das_text
    t |> run("an operand C evaluates before the held one is held ahead of it") @(t : T?) {
        for (inline in ["show2(pointer_operand_contexts__step()", "show2(pointer_operand_contexts__kset()", "pointer_operand_contexts__first() +", "int64(pointer_operand_contexts__step()) +", "sum2(pointer_operand_contexts__g()"]) {
            t |> equal(text |> contains(inline), false, inline)
        }
    }
    t |> run("an operand nothing changes stays in place") @(t : T?) {
        for (held in ["pointer_operand_contexts__pair2(_t", "pointer_operand_contexts__show_at(_t"]) {
            t |> equal(text |> contains(held), false, held)
        }
        let format = "printf(cstr(\"| lib-args %d %d\\n\"), "
        t |> equal(text |> contains(format), true, format)
    }
    t |> run("a subscript's base, a dereferenced sum's left operand and a callee are held ahead of what the later operand hoists") @(t : T?) {
        for (inline in ["\"), pointer_operand_contexts__p[0])", "(pointer_operand_contexts__p + 0)[1]", "pointer_operand_contexts__p[0] = 70", "invoke(pointer_operand_contexts__fp, 0)", "invoke(pointer_operand_contexts__hs.fp, 0)", "invoke(pointer_operand_contexts__tab[0], 0)", "pointer_operand_contexts__pb.b[0] = "]) {
            t |> equal(text |> contains(inline), false, inline)
        }
    }
    t |> run("an array object, an unaddressed local and an operand nothing hoists after keep their spelling") @(t : T?) {
        for (kept in ["pointer_operand_contexts__a[0])", "lp[0])", "pointer_operand_contexts__p[pointer_operand_contexts__k], invoke(pointer_operand_contexts__fp, pointer_operand_contexts__k)", "pointer_operand_contexts__p[pointer_operand_contexts__bump()]"]) {
            t |> equal(text |> contains(kept), true, kept)
        }
    }
    t |> run("without the sidecar's `strict_aliasing` a pointer field beside an integer field's step is held too") @(t : T?) {
        t |> equal(text |> contains("pointer_operand_contexts__pb.b[_t"), false, text)
    }
    prints_native(t, res.das_path, work_root, native.output)
    rmdir_rec(work_root)
}

[test]
def test_pointer_operand_typed_apart(t : T?) {
    var dir_error : string
    let work_root = create_temp_directory("c2das_pointer_operand_typed_apart", dir_error)
    t |> equal(dir_error, "")
    let native = native_run(default_clang(), ["-w", "-O0"], "{FIXTURES}/pointer_operand_contexts.c", path_join(work_root, "native"), 60.0)
    t |> equal(native.built, true, native.output)
    let side = path_join(work_root, "pointer_operand_contexts.c2das")
    fwrite(side, "\{\"strict_aliasing\": true\}\n")
    let res <- convert("{FIXTURES}/pointer_operand_contexts.c", path_join(work_root, "out"), "linux", "", side)
    t |> equal(res.error, "")
    let text = res.das_text
    t |> run("under the sidecar's `strict_aliasing: true` a pointer field beside an integer field's step keeps its place, a pointer field its own index assigns is held") @(t : T?) {
        t |> equal(text |> contains("pointer_operand_contexts__pb.b[_t"), true, text)
        t |> equal(text |> contains("pointer_operand_contexts__pb.b[0] = "), false, text)
    }
    prints_native(t, res.das_path, work_root, native.output)
    rmdir_rec(work_root)
}

[test]
def test_pointed_array_address(t : T?) {
    var dir_error : string
    let work_root = create_temp_directory("c2das_pointed_array_address", dir_error)
    t |> equal(dir_error, "")
    let native = native_run(default_clang(), ["-w", "-O0"], "{FIXTURES}/pointed_array_address.c", path_join(work_root, "native"), 60.0)
    t |> equal(native.built, true, native.output)
    t |> equal(native.output, "0 0 0\n1 1 1 5 11\n24 32 16 44\n16 14 6\n")
    let res <- convert("{FIXTURES}/pointed_array_address.c", path_join(work_root, "out"), "linux", "", "")
    t |> equal(res.error, "")
    let text = res.das_text
    t |> run("the address in an array a pointer points at, and its decay, are arithmetic on the pointer") @(t : T?) {
        for (sum in ["var _t0 = reinterpret<int?>(p) + 0", "var _t0 = reinterpret<int?>(p + 0) + 0", "var q : int? = reinterpret<int?>(p)", "var _t0 = reinterpret<int?>(p + 1)\n", "var x : int? = reinterpret<int?>(p + 1) + 2"]) {
            t |> equal(text |> contains(sum), true, sum)
        }
        t |> equal(text |> contains("addr((*p)"), false, text)
        t |> equal(text |> contains("addr(p[0]"), false, text)
    }
    t |> run("an element read, an array object's element and sizeof keep their spellings") @(t : T?) {
        for (kept in ["addr(m[2][3])", "(*p)[3] + p[2][1]", "typeinfo sizeof(type<int[4]>)"]) {
            t |> equal(text |> contains(kept), true, kept)
        }
    }
    prints_native(t, res.das_path, work_root, native.output)
    rmdir_rec(work_root)
}

[test]
def test_pointer_subscript_order(t : T?) {
    var dir_error : string
    let work_root = create_temp_directory("c2das_pointer_subscript_order", dir_error)
    t |> equal(dir_error, "")
    let native = native_run(default_clang(), ["-w", "-O0"], "{FIXTURES}/pointer_subscript_order.c", path_join(work_root, "native"), 60.0)
    t |> equal(native.built, true, native.output)
    let marked = "idx base | rev-addr 2\nbase idx | addr 2\nidx base | rev-read 2\nbase idx | read 2\nidx base | rev-store 9\nbase idx | store 2\nidx base | rev-compound 3\nbase idx | compound 2\nidx base | rev-step 3\nbase idx | step 2\nidx rows | rev-decay 5\nrows idx | decay 5\n"
    let stepped = "rev-addr-step 4\naddr-step 2\nrev-read-step 4\nread-step 2\nrev-store-step 2 40\nstore-step 20 40\nrev-compound-step 20 140\n"
    t |> equal(native.output, marked + stepped)
    var cirs : array<string>
    cirs |> reserve(2)
    for (dumper in ["a", "c"]) {
        let dumper_root = path_join(work_root, dumper)
        let res <- convert("{FIXTURES}/pointer_subscript_order.c", path_join(dumper_root, "out"), "linux", "", "", "", "", "", "", false, "", "", false, "", "", dumper)
        t |> equal(res.error, "", dumper)
        cirs |> push(res.cir_text)
        let cir_text = res.cir_text
        let das_text = res.das_text
        t |> run("Dumper {dumper}: the pointer is the base whichever side C writes it on, and the node of each reversed subscript alone says its index was written first") @(t : T?) {
            t |> equal(length(split(cir_text, "\"i_first\": true")) - 1, 10, cir_text)
            t |> equal(cir_text |> contains("\"i_first\": false"), false, cir_text)
        }
        t |> run("Dumper {dumper}: the index C wrote first is held ahead of the base") @(t : T?) {
            t |> equal(das_text |> contains("pointer_subscript_order__idx()[pointer_subscript_order__base()]"), false, das_text)
            t |> equal(das_text |> contains("= pointer_subscript_order__idx()\n"), true, das_text)
            t |> equal(das_text |> contains("= pointer_subscript_order__step()\n"), true, das_text)
        }
        prints_native(t, res.das_path, dumper_root, native.output)
    }
    let cir_a = cirs[0]
    let cir_c = cirs[1]
    t |> run("Dumper C's C-IR is Dumper A's") @(t : T?) {
        t |> equal(cir_diff(cir_c, cir_a), "")
    }
    rmdir_rec(work_root)
}

[test]
def test_pointer_subscript_marshal(t : T?) {
    var dir_error : string
    let work_root = create_temp_directory("c2das_pointer_subscript_marshal", dir_error)
    t |> equal(dir_error, "")
    let native = native_run(default_clang(), ["-w", "-O0"], "{FIXTURES}/pointer_subscript_marshal.c", path_join(work_root, "native"), 60.0)
    t |> equal(native.built, true, native.output)
    t |> equal(native.output, "idx recs | rev-read 20\nrecs idx | read 20\nidx recs | rev-store 21\nrecs idx | store 22\nidx recs | rev-copy 22\nidx recs | rev-addr 22\nidx recs | rev-field-addr 4\nrecs idx | field-addr 4\n")
    for (dumper in ["a", "c"]) {
        let dumper_root = path_join(work_root, dumper)
        let res <- convert("{FIXTURES}/pointer_subscript_marshal.c", path_join(dumper_root, "out"), "linux", "", "", "", "", "", "", false, "", "", false, "", "", dumper)
        t |> equal(res.error, "", dumper)
        let das_text = res.das_text
        t |> run("Dumper {dumper}: of a marshal-only record's byte pointer and its index, C's left operand is held ahead, the index when C wrote it first") @(t : T?) {
            for (held in ["= pointer_subscript_marshal__idx()\n", "= pointer_subscript_marshal__recs()\n"]) {
                t |> equal(das_text |> contains(held), true, held)
            }
        }
        prints_native(t, res.das_path, dumper_root, native.output)
    }
    rmdir_rec(work_root)
}

[test]
def test_pointer_subscript_store(t : T?) {
    var dir_error : string
    let work_root = create_temp_directory("c2das_pointer_subscript_store", dir_error)
    t |> equal(dir_error, "")
    let native = native_run(default_clang(), ["-w", "-O0"], "{FIXTURES}/pointer_subscript_store.c", path_join(work_root, "native"), 60.0)
    t |> equal(native.built, true, native.output)
    let stores = "i2 i1 pa | rev-store 2\ni2 pa i1 | store 2\ni2 i1 pa | rev-add 4\ni2 pa i1 | add 6\npb i2 i1 pa | rev-store-index 30\npb i2 pa i1 | store-index 30\ni2 pb i1 pa | rev-sub-rev 0\npb i2 pa i1 | sub-index -30\ni2 i1 pa | rev-shl -120\ni2 pa | deref-store 2\ni2 pa | deref-mul 4\ni2 i1 pa | rev-value 2\ni2 i1 pa | rev-add-value 4\n"
    let others = "i1 sp sv | rev-struct 7\nsp i1 sv | struct 8\nsetk | pure-left-add 4 13\nsetk | rev-pure-left-add 4 22\nn4 hp | rev-one-past 4\nhp n4 | one-past 4\ni1 hp | rev-in-array 2\nhp i1 | in-array 2\nln ln | local 5 2 6\n"
    t |> equal(native.output, stores + others)
    for (dumper in ["a", "c"]) {
        let dumper_root = path_join(work_root, dumper)
        let res <- convert("{FIXTURES}/pointer_subscript_store.c", path_join(dumper_root, "out"), "linux", "", "", "", "", "", "", false, "", "", false, "", "", dumper)
        t |> equal(res.error, "", dumper)
        let das_text = res.das_text
        t |> run("Dumper {dumper}: a store's right side runs ahead of its target's operands, a record's store keeps its spelling") @(t : T?) {
            t |> equal(das_text |> contains("= pointer_subscript_store__i2()\n"), true, das_text)
            t |> equal(das_text |> contains("= pointer_subscript_store__sv()\n"), true, das_text)
        }
        t |> run("Dumper {dumper}: a target stepping a local or naming one holds no right side") @(t : T?) {
            t |> equal(das_text |> contains("] = pointer_subscript_store__ln()\n"), true, das_text)
            t |> equal(das_text |> contains("na += pointer_subscript_store__ln()\n"), true, das_text)
        }
        prints_native(t, res.das_path, dumper_root, native.output)
    }
    rmdir_rec(work_root)
}

[test]
def test_pointer_subscript_member(t : T?) {
    var dir_error : string
    let work_root = create_temp_directory("c2das_pointer_subscript_member", dir_error)
    t |> equal(dir_error, "")
    let native = native_run(default_clang(), ["-w", "-O0"], "{FIXTURES}/pointer_subscript_member.c", path_join(work_root, "native"), 60.0)
    t |> equal(native.built, true, native.output)
    t |> equal(native.output, "i1 tp | rev-first 3\ntp i1 | first 3\n")
    for (dumper in ["a", "c"]) {
        let dumper_root = path_join(work_root, dumper)
        let res <- convert("{FIXTURES}/pointer_subscript_member.c", path_join(dumper_root, "out"), "linux", "", "", "", "", "reinterpret", "", false, "", "", false, "", "", dumper)
        t |> equal(res.error, "", dumper)
        let das_text = res.das_text
        t |> run("Dumper {dumper}: under --first-member reinterpret the member's address is the reinterpreted sum, C's left operand held") @(t : T?) {
            t |> equal(das_text |> contains("reinterpret<int?>("), true, das_text)
            t |> equal(das_text |> contains("= pointer_subscript_member__i1()\n"), true, das_text)
        }
        prints_native(t, res.das_path, dumper_root, native.output)
    }
    rmdir_rec(work_root)
}

[test(description = "msvc's va_list subscript: both dumpers write the list as the base, and the emitter refuses the subscript by name until the cursor's byte read is lowered (fix queue row 215)")]
def test_va_list_subscript(t : T?) {
    var dir_error : string
    let work_root = create_temp_directory("c2das_va_list_subscript", dir_error)
    t |> equal(dir_error, "")
    for (dumper in ["a", "c"]) {
        let out = path_join(work_root, dumper)
        let res <- convert("{FIXTURES}/va_list_subscript.c", out, "msvc", "", "", "", "", "", "", false, "", "", false, "", "", dumper)
        t |> success(fexist(path_join(out, "va_list_subscript.cir.json")), res.error)
        var error : string
        var tu <- read_cir(fread(path_join(out, "va_list_subscript.cir.json")), error)
        var inscope bases, marks : array<bool>
        for (d in tu.decls) {
            each_expr(d.body) $(x) {
                if (x.e == "index") {
                    bases |> push(is_builtin_va_list(tu, x.base.t))
                    marks |> push(x.i_first)
                }
            }
        }
        delete_tu(tu)
        let read_error = error
        let nodes = length(bases)
        let all_va = !has_value(bases, false)
        let marked = length(marks) == 2 && !marks[0] && marks[1]
        let refusal = res.error
        t |> run("Dumper {dumper}: msvc's `va_list` is the base of `ap[0]` and of `0[ap]`, the second marked written index first") @(t : T?) {
            t |> equal(read_error, "")
            t |> equal(nodes, 2)
            t |> equal(all_va, true)
            t |> equal(marked, true)
        }
        t |> run("Dumper {dumper}: the emitter refuses the subscript by name, no das text that does not compile") @(t : T?) {
            t |> success(refusal |> contains("a subscript of msvc's `va_list` is not lowered yet"), refusal)
        }
    }
    rmdir_rec(work_root)
}

[test]
def test_store_target_order(t : T?) {
    var dir_error : string
    let work_root = create_temp_directory("c2das_store_target_order", dir_error)
    t |> equal(dir_error, "")
    let native = native_run(default_clang(), ["-w", "-O0"], "{FIXTURES}/store_target_order.c", path_join(work_root, "native"), 60.0)
    t |> equal(native.built, true, native.output)
    t |> equal(native.output, NATIVE_STORE)
    for (dumper in ["a", "c"]) {
        let dumper_root = path_join(work_root, dumper)
        let res <- convert("{FIXTURES}/store_target_order.c", path_join(dumper_root, "out"), "linux", "", "", "", "", "", "", false, "", "", false, "", "", dumper)
        t |> equal(res.error, "", dumper)
        let das_text = res.das_text
        t |> run("Dumper {dumper}: a scalar store's right side is held ahead of a target reading a global, none beside a target reading locals") @(t : T?) {
            t |> equal(das_text |> contains("    let _t0 = store_target_order__setg()\n"), true, das_text)
            t |> equal(das_text |> contains("la[k] = store_target_order__setg()\n"), true, das_text)
        }
        prints_native(t, res.das_path, dumper_root, native.output)
    }
    rmdir_rec(work_root)
}

[test(description = "a record store runs its target first whatever its right side (a comma, a conditional with a call, a dereferenced call, a chained store read back); Dumper A only: Dumper C refuses a conditional of record arms (a queue line of the record subscript-written-order-f9621718-s1)")]
def test_store_record_cond(t : T?) {
    var dir_error : string
    let work_root = create_temp_directory("c2das_store_record_cond", dir_error)
    t |> equal(dir_error, "")
    let native = native_run(default_clang(), ["-w", "-O0"], "{FIXTURES}/store_record_cond.c", path_join(work_root, "native"), 60.0)
    t |> equal(native.built, true, native.output)
    t |> equal(native.output, "comma 9 0\ncond 8 0\nderef 9 0\nviap 8 0\nidx 0 0\nchain 8 0 8\n")
    let res <- convert("{FIXTURES}/store_record_cond.c", path_join(work_root, "out"), "linux", "", "")
    t |> equal(res.error, "")
    prints_native(t, res.das_path, work_root, native.output)
    rmdir_rec(work_root)
}

[test]
def test_store_local_target(t : T?) {
    var dir_error : string
    let work_root = create_temp_directory("c2das_store_local_target", dir_error)
    t |> equal(dir_error, "")
    let native = native_run(default_clang(), ["-w", "-O0"], "{FIXTURES}/store_local_target.c", path_join(work_root, "native"), 60.0)
    t |> equal(native.built, true, native.output)
    t |> equal(native.output, "parser 4 1\nlocal 1 1 3 5 5\nheld 1 13 0 12 0 14 15\nmacro 16 1\n")
    for (dumper in ["a", "c"]) {
        let dumper_root = path_join(work_root, dumper)
        let res <- convert("{FIXTURES}/store_local_target.c", path_join(dumper_root, "out"), "linux", "", "", "", "", "", "", false, "", "", false, "", "", dumper)
        t |> equal(res.error, "", dumper)
        let das_text = res.das_text
        t |> run("Dumper {dumper}: a target whose address needs only a never-addressed local or a parameter holds no right side") @(t : T?) {
            for (kept in ["    p.f = store_local_target__g1(p.f)\n", "    pp.f = store_local_target__g1(pp.f)\n", "    p.a.b = store_local_target__g3(p)\n", "    s.f = store_local_target__g4(addr(x))\n", "    p.n = store_local_target__g5()\n"]) {
                t |> equal(das_text |> contains(kept), true, kept)
            }
        }
        t |> run("Dumper {dumper}: a target loading a pointer or an index from memory, a global's, an addressed local's, or a macro def's spelled with its first folded site's argument (`&sp.buff`) holds the call first") @(t : T?) {
            for (held in ["    qp.p.f = _t", "    store_local_target__a[store_local_target__gi] = _t", "    store_local_target__gp.f = _t", "    p.arr[p.n] = _t", "    ap.arr[1] = _t", "    var _t0 = store_local_target__grow(b.buffer, uint64(n))\n    b.buffer = _t0\n"]) {
                t |> equal(das_text |> contains(held), true, held)
            }
        }
        prints_native(t, res.das_path, dumper_root, native.output)
    }
    rmdir_rec(work_root)
}

[test]
def test_store_macro_sites(t : T?) {
    var dir_error : string
    let work_root = create_temp_directory("c2das_store_macro_sites", dir_error)
    t |> equal(dir_error, "")
    let native = native_run(default_clang(), ["-w", "-O0"], "{FIXTURES}/store_macro_sites.c", path_join(work_root, "native"), 60.0)
    t |> equal(native.built, true, native.output)
    t |> equal(native.output, "f1 0 5\nf2 0 5\nf3 0 5\nf4 0 5\nf5 0 5\nf6 0 5\nlocals 5 5\nmixed-local 5 0\nmixed-global 0 5\n")
    for (dumper in ["a", "c"]) {
        let dumper_root = path_join(work_root, dumper)
        let res <- convert("{FIXTURES}/store_macro_sites.c", path_join(dumper_root, "out"), "linux", "", "", "", "", "", "", false, "", "", false, "", "", dumper)
        t |> equal(res.error, "", dumper)
        prints_native(t, res.das_path, dumper_root, native.output)
    }
    rmdir_rec(work_root)
}
