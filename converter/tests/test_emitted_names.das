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
require ../emit.das

//! A program's function, object, parameter, local or record named like a name the emitter spells
//! bare or a c_runtime module exports (read from `EMITTED_NAMES` and `C_RUNTIME_EXPORTS`
//! themselves) takes a free numbered name and a typedef of such a name keeps it, on the single-file
//! path through Dumper A and Dumper C and on the multi-file path alike, and the program prints what
//! the native build of the pinned clang prints (`converter/ARCHITECTURE_EMITTER_TEXT.md#emitted-names`).

// the program's frame: a variadic, a `volatile` object, an empty and a plain string literal, a
// past-the-end address, an `int` read as an enum, a `do`-`while`, a record copy, `setjmp` and
// `main(argc, argv)`, so the emitter spells its helpers beside the program's names; `top` sits at
// file scope, `body` opens `main`, and `term` adds to the printed sum
def private program(top, body, term : string) : string {
    let frame = "#include <setjmp.h>\nint putchar(int);\nstatic void out(int v) \{ if (v >= 10) out(v / 10); putchar('0' + v % 10); \}\nstruct P \{ int a; double d; \};\nstatic int vsum(int n, ...) \{ __builtin_va_list ap; __builtin_va_start(ap, n); int s = 0; for (int i = 0; i < n; i++) s += __builtin_va_arg(ap, int); double dd = __builtin_va_arg(ap, double); int *pp = __builtin_va_arg(ap, int *); struct P q = __builtin_va_arg(ap, struct P); __builtin_va_end(ap); return s + (int)dd + *pp + q.a; \}\nenum E2 \{ A2, B2 \};\nstatic const char *strs[] = \{ \"a\", \"\" \};\nvolatile int vv = 1;\nstatic jmp_buf jb;\n"
    let main_body = "int arr[3] = \{1, 2, 3\}; int *e = &arr[3]; int kk = 3; int *e2 = &arr[kk];\nvv = 2; int r = vv; int ei = 1; enum E2 en = (enum E2)ei;\nint k = 0; do \{ k++; \} while (k < 2);\nstruct P q = \{1, 2.0\}; struct P q2 = q; int one = 1;\nint s = vsum(2, 1, 1, 1.0, &one, q2);\nint jr = setjmp(jb); if (jr == 0) longjmp(jb, 1);\n"
    let sum = "s + r + (int)en + k + (int)(e - arr) + (int)(e2 - arr) + (strs[1][0] == 0) + argc + (argv[0] != 0) + jr"
    return frame + top + "int main(int argc, char **argv) \{\n" + body + main_body + "out({sum} + {term}); putchar('\\n');\nreturn 0;\n\}\n"
}

// the identifier kinds, each a program naming every one of `names` so: its file-scope text, the
// start of `main` and the sum's terms
def private kind_program(kind : string; names : array<string>) : string {
    var tops, bodies, terms : array<string>
    for (n, i in names, count()) {
        continue if ((kind == "global" || kind == "typedef") && has_value(LIBRARY_FUNCTIONS, n))
        let v = i % 7 + 1
        if (kind == "global") {
            tops |> push("int {n} = {v};\n")
            terms |> push(n)
        } elif (kind == "func") {
            tops |> push("int {n}(int x) \{ return x + {v}; \}\n")
            terms |> push("{n}(1)")
        } elif (kind == "func0") {
            tops |> push("int {n}(void) \{ return {v}; \}\n")
            terms |> push("{n}()")
        } elif (kind == "param") {
            tops |> push("static int pf{i}(int {n}) \{ volatile int pv = {n}; int pk = 0; do \{ pk++; \} while (pk < 1); const char *ps = \"\"; return pv + pk + (ps[0] == 0) + {v}; \}\n")
            terms |> push("pf{i}(1)")
        } elif (kind == "local") {
            bodies |> push("int {n} = {v};\n")
            terms |> push(n)
        } elif (kind == "tag") {
            tops |> push("struct {n} \{ int v; \};\nstruct {n} tg{i} = \{{v}\};\n")
            terms |> push("tg{i}.v")
        } elif (kind == "define") {
            tops |> push("#define {n} {v}\n")
            terms |> push(n)
        } elif (kind == "typedef") {
            tops |> push("typedef int {n};\n{n} td{i} = {v};\n")
            terms |> push("td{i}")
        }
    }
    return program(join(tops, ""), join(bodies, ""), join(terms, " + "))
}

// the C library functions among the names: clang refuses a file-scope object or typedef of one as a
// redefinition of the library function, so those kinds leave them out
let LIBRARY_FUNCTIONS <- ["fprintf", "fscanf", "memcpy", "printf", "scanf", "snprintf", "sprintf", "sscanf"]

let KINDS = fixed_array("global", "func", "func0", "param", "local", "tag", "typedef", "define")

// `c_text` written as `<dir>/a.c`, with `b.c` (`other`) beside it for the multi-file path; the C file's path
def private write_unit(dir, c_text : string; other : string = "int probe_other(int x) \{ return x; \}\n") : string {
    mkdir_rec(dir)
    fwrite(path_join(dir, "b.c"), other)
    let c_path = path_join(dir, "a.c")
    fwrite(c_path, c_text)
    return c_path
}

// the program at `c_path` converted through `path` (`a` and `c` one file through that dumper,
// `multi` beside `b.c`) prints on each of `tiers` what its native build prints
def private runs_native(t : T?; c_path, path : string; tiers : array<string>) {
    let dir = dir_name(c_path)
    let native = native_run(default_clang(), ["-w", "-funsigned-char"], [c_path, path_join(dir, "b.c")], path_join(dir, "native"), 60.0, array<string>())
    t |> equal(native.built, true, native.output)
    let res <- path == "multi" ? convert_program([c_path, path_join(dir, "b.c")], path_join(dir, path), "linux", "", "", "", "", "main", "source") : convert(c_path, path_join(dir, path), "linux", "", "", dumper = path)
    t |> equal(res.error, "", "{c_path} {path}")
    if (!empty(res.error)) {
        return
    }
    for (tier in tiers) {
        var out : string
        let rc = run_tier(res.das_path, tier, path_join(dir, "{path}_{tier}"), out, CONVERTED_MODULES)
        t |> equal(rc, 0, "{c_path} {path} {tier}: {out}")
        let lines = join([for (ln in split(out, "\n")); ln; where !(ln |> starts_with("[I] "))], "\n")
        t |> equal(lines, native.output, "{c_path} {path} {tier}")
    }
}

[test(description = "every emitted name, read from EMITTED_NAMES and C_RUNTIME_EXPORTS, as a program's global, function with and without a parameter, parameter, local, record tag, typedef and object-like macro converts on the single-file path through Dumper A and Dumper C and on the multi-file path and prints what the native build prints on interp", timeout = 1200)]
def test_every_emitted_name(t : T?) {
    var names <- [for (name in EMITTED_NAMES); name; where name != "main"]
    for (name in C_RUNTIME_EXPORTS) {
        if (!has_value(names, name)) {
            names |> push(name)
        }
    }
    sort(names)
    t |> equal(length(names), 128, "EMITTED_NAMES and C_RUNTIME_EXPORTS, C main aside: a new name joins the enumeration")
    let root = path_join(test_temp_dir(), "every_name")
    for (kind in KINDS) {
        let c_path = write_unit(path_join(root, kind), kind_program(kind, names))
        for (path in fixed_array("a", "c", "multi")) {
            t |> run("{kind} {path}") @(t : T?) {
                runs_native(t, c_path, path, ["interp"])
            }
        }
    }
}

[test(description = "one emitted name per identifier kind in one program prints what the native build prints on the four tiers through both dumpers", timeout = 1200)]
def test_kinds_four_tiers(t : T?) {
    let top = "int c2das_empty = 3;\nint c_volatile_load(int x) \{ return x + 1; \}\nint c2das_layout_check(void) \{ return 2; \}\nstatic int pf(int va_i) \{ return va_i + 1; \}\nstruct CVaList \{ int v; \};\nstruct CVaList tg = \{4\};\ntypedef int CStorage;\nCStorage td = 5;\n#define c_long_bits 7\n"
    let c_path = write_unit(path_join(test_temp_dir(), "four_tiers"), program(top, "int c_argc = 6;\n", "c2das_empty + c_volatile_load(1) + c2das_layout_check() + pf(1) + tg.v + td + c_argc + c_long_bits"))
    for (path in fixed_array("a", "c")) {
        t |> run(path) @(t : T?) {
            runs_native(t, c_path, path, ["interp", "jit", "exe", "aot"])
        }
    }
}

[test(description = "a global named like an emitted name is spelled with the first free number, every reference with it, and a global of a free name keeps it", timeout = 1200)]
def test_rename_text(t : T?) {
    let c_path = write_unit(path_join(test_temp_dir(), "text"), program("int c2das_empty = 7;\nint c2das_empty1 = 1;\nint plain = 2;\n", "", "c2das_empty + c2das_empty1 + plain"))
    let res <- convert(c_path, path_join(dir_name(c_path), "a"), "linux", "", "")
    t |> equal(res.error, "")
    let text = fexist(res.das_path) ? fread(res.das_path) : ""
    t |> success(find(text, "var c2das_empty2 : int = 7") >= 0, text)
    t |> success(find(text, "var c2das_empty1 : int = 1") >= 0, text)
    t |> success(find(text, "var plain : int = 2") >= 0, text)
    t |> success(find(text, "c2das_empty2 + c2das_empty1 + plain") >= 0, text)
}

[test(description = "a program's own c_qsort, a function of parameters named like a c_runtime export, takes a free name, so C's qsort call still reaches the library sort and the program's calls its own, as natively on the four tiers through both dumpers", timeout = 1200)]
def test_library_call_beside_own_function(t : T?) {
    let c_text = "#include <stdio.h>\n#include <stdlib.h>\nstatic int cmp(const void *a, const void *b) \{ return *(const int *)a - *(const int *)b; \}\nvoid c_qsort(void *b, size_t n, size_t s, int (*f)(const void *, const void *)) \{ printf(\"mine %zu\\n\", n); \}\nint main(void) \{ int a[3] = \{3, 1, 2\}; qsort(a, 3, sizeof(int), cmp); printf(\"%d %d %d\\n\", a[0], a[1], a[2]); c_qsort(a, 3, sizeof(int), cmp); return 0; \}\n"
    let c_path = write_unit(path_join(test_temp_dir(), "own_c_qsort"), c_text)
    for (path in fixed_array("a", "c")) {
        t |> run(path) @(t : T?) {
            runs_native(t, c_path, path, ["interp", "jit", "exe", "aot"])
        }
    }
}

[test(description = "a function-like macro named like a c_runtime export beside the C call the emitter maps to that export: the macro's uses take its body and C's qsort the library sort, as natively on the four tiers through both dumpers", timeout = 1200)]
def test_function_macro_beside_library_call(t : T?) {
    let c_text = "#include <stdio.h>\n#include <stdlib.h>\n#define c_qsort(a) ((a) + 1)\nstatic int cmp(const void *a, const void *b) \{ return *(const int *)a - *(const int *)b; \}\nint main(void) \{ int a[3] = \{3, 1, 2\}; qsort(a, 3, sizeof(int), cmp); printf(\"%d %d %d %d\\n\", a[0], a[1], a[2], c_qsort(a[2])); return 0; \}\n"
    let c_path = write_unit(path_join(test_temp_dir(), "macro_c_qsort"), c_text)
    for (path in fixed_array("a", "c")) {
        t |> run(path) @(t : T?) {
            runs_native(t, c_path, path, ["interp", "jit", "exe", "aot"])
        }
    }
}

[test(description = "a #define constant named like an emitted name keeps its value at every use and the module declares no let of it; a constant of a free name is its let", timeout = 1200)]
def test_define_text(t : T?) {
    let c_path = write_unit(path_join(test_temp_dir(), "define_text"), program("#define c2das_empty 8\n#define PLAIN 9\n", "", "c2das_empty * 2 + PLAIN"))
    let res <- convert(c_path, path_join(dir_name(c_path), "a"), "linux", "", "")
    t |> equal(res.error, "")
    let text = fexist(res.das_path) ? fread(res.das_path) : ""
    t |> success(find(text, "let private c2das_empty") < 0, text)
    t |> success(find(text, "let private PLAIN = 9") >= 0, text)
    t |> success(find(text, "8 * 2 + PLAIN") >= 0, text)
}

// the programs where an emitted name meets another renaming rule of the converter: the record `_c_`
// rule (`printf`, `cstr` are names the AOT context spells), a static of one with a record of it, the
// `main` wrapper's and the mapped libc functions' free-name rule (`c_argc`, `memcpy`), and the link's
// renaming of a static beside an external of one name (b.c)
let COMPOSED <- [
    ("tag_reserved", "#include <stdio.h>\nstruct printf \{ int width; \};\nstruct cstr \{ int v; \};\nint main(void) \{ struct printf w = \{7\}; struct cstr c = \{8\}; printf(\"%d %d %s\\n\", w.width, c.v, \"x\"); return 0; \}\n", ""),
    ("static_and_tag", "#include <stdio.h>\n#include <stdlib.h>\nstruct c_qsort \{ int v; \};\nstatic int cmp(const void *a, const void *b) \{ return *(const int *)a - *(const int *)b; \}\nstatic void c_qsort(int *a) \{ printf(\"mine %d\\n\", a[0]); \}\nint main(void) \{ int a[3] = \{3, 1, 2\}; struct c_qsort s = \{5\}; qsort(a, 3, sizeof(int), cmp); c_qsort(a); printf(\"%d %d\\n\", a[2], s.v); return 0; \}\n", ""),
    ("wrapper_and_libc", "#include <stdio.h>\nint c_argc(void) \{ return 7; \}\nvoid *memcpy(void *d, const void *s, unsigned long n) \{ char *dd = d; const char *ss = s; while (n--) *dd++ = *ss++; return d; \}\nint main(int argc, char **argv) \{ int x = 0, y = 5; memcpy(&x, &y, sizeof x); printf(\"%d %d %d\\n\", c_argc(), x, argc); return 0; \}\n", ""),
    ("link_static", "#include <stdio.h>\nstatic int cstr(int x) \{ return x + 1; \}\nint other(int x);\nint main(void) \{ printf(\"%d %d %s\\n\", cstr(1), other(2), \"y\"); return 0; \}\n", "int cstr(int x) \{ return x * 10; \}\nint other(int x) \{ return cstr(x); \}\n")
]

[test(description = "an emitted name another renaming rule also takes - the record `_c_` rule, a static beside a record of its name, the wrapper's and the mapped libc functions' free names, the link's static beside an external - is renamed by one rule, in its own C name space, and the program prints what the native build prints through Dumper A, Dumper C and the multi-file path", timeout = 1200)]
def test_composed_rules(t : T?) {
    for (case in COMPOSED) {
        let c_path = empty(case._2) ? write_unit(path_join(test_temp_dir(), "composed_{case._0}"), case._1) : write_unit(path_join(test_temp_dir(), "composed_{case._0}"), case._1, case._2)
        // the link's case is a program of two files: the multi-file path alone
        var inscope paths <- empty(case._2) ? ["a", "c", "multi"] : ["multi"]
        for (path in paths) {
            t |> run("{case._0} {path}") @(t : T?) {
                runs_native(t, c_path, path, ["interp"])
            }
        }
    }
}
