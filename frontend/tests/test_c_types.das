options gen2
options stack = 262144
require dastest/testing_boost public
require strings
require daslib/strings_boost
require ../c_ir.das

//! `frontend/c_types.das`: per type form its table entry and clang's spelling, under both dialects;
//! the order a unit's declarations, definitions and bodies first use their types in; typedefs,
//! parameter adjustment, old-style definitions, unsized arrays sized by their initializers, the own
//! headers' declarations; and every refusal with its place.

// a table entry as one word: its key, a typedef by its name and target
def private entry(t : CirType) : string => t.k == "typedef" ? "typedef:{t.name}:{t.to}" : c_type_key(t)

// the type table of unit `text` (named `t.c`) as its entries in order, blank-separated; `error: `
// and the builder's error, or `parse error: ` and the parser's; `library` is the own headers'
// folder
def private types_of(text : string; msvc : bool = false; library : string = "") : string {
    var p : CParser
    c_parser_open_text(p, text, "t.c", msvc)
    let u = c_unit(p)
    return "parse error: {p.err}" if (p.failed)
    var r = new CIr
    c_ir_open(*r, msvc ? target_llp64_msvc() : target_lp64_linux(), library)
    let ok = c_ir_unit(*r, p, u)
    let listed = ok ? join([for (t in r.tu.types); entry(t)], " ") : "error: {r.err}"
    delete_tu(r.tu)
    unsafe {
        delete r
    }
    return listed
}

let SCALARS = "char a; signed char b; unsigned char c; short d; unsigned short e; int f; unsigned g; long h; unsigned long i; long long j; unsigned long long k; _Bool l; float m; double n; long double o; void q(void); short int d2; int signed f2; signed f3; long int h2; long unsigned int i2; long long int j2; unsigned char signed_twice; char unsigned c2; const volatile int cv;"

[test(description = "every builtin type keyword set as clang spells it, each width the dialect's, plain char unsigned, alternate spellings and qualifiers folding into one entry")]
def test_scalars(t : T?) {
    t |> run("linux, LP64") @(t : T?) {
        t |> equal(types_of(SCALARS), "int:8:false:char int:8:true:signed char int:8:false:unsigned char int:16:true:short int:16:false:unsigned short int:32:true:int int:32:false:unsigned int int:64:true:long int:64:false:unsigned long int:64:true:long long int:64:false:unsigned long long int:8:false:_Bool float:32 float:64:double float:64:long double void func:15::false")
    }
    t |> run("msvc, LLP64: long is 32 bits") @(t : T?) {
        t |> equal(types_of(SCALARS, true), "int:8:false:char int:8:true:signed char int:8:false:unsigned char int:16:true:short int:16:false:unsigned short int:32:true:int int:32:false:unsigned int int:32:true:long int:32:false:unsigned long int:64:true:long long int:64:false:unsigned long long int:8:false:_Bool float:32 float:64:double float:64:long double void func:15::false")
    }
    t |> run("msvc declares size_t before the unit, linux does not") @(t : T?) {
        t |> equal(types_of("size_t n; long l;", true), "int:64:false:unsigned long long int:32:true:long")
        t |> equal(types_of("size_t n;"), "parse error: t.c:1:1: expected a declaration, got 'size_t'")
    }
}

[test(description = "array sizes and index designators as integer constant expressions, through the unit's one evaluator: arithmetic, sizeof, a character constant")]
def test_constant_sizes(t : T?) {
    t |> equal(types_of("char a[2 * 3 + (1 << 2)], b[sizeof(int)], c['a' - 96]; int d[] = \{[2 + 1] = 1\};"),
               "int:8:false:char array:0:10 array:0:4 array:0:1 int:32:true:int array:4:4")
}

[test(description = "pointers, arrays and functions: each part before the type it builds, a function's result before its parameters, C's inside-out declarator reading")]
def test_derived(t : T?) {
    t |> run("a function returning a function pointer, an array of arrays of pointers, a pointer to an array") @(t : T?) {
        t |> equal(types_of("int (*f(char))(long); int *a[3][4]; int (*r)[5];"),
                   "int:32:true:int int:64:true:long func:0:1:false ptr:2 int:8:false:char func:3:4:false ptr:0 array:6:4 array:7:3 array:0:5 ptr:9")
    }
    t |> run("(void) and () are one type; variadic apart; a parameter's qualifiers and name dropped") @(t : T?) {
        t |> equal(types_of("int f(void); int g(); int h(int, ...); int k(const int x);"),
                   "int:32:true:int func:0::false func:0:0:true func:0:0:false")
    }
    t |> run("an array size in parentheses, octal, hex and suffixed") @(t : T?) {
        t |> equal(types_of("char a[(2)], b[010], c[0x10u], d[3UL], e[0];"),
                   "int:8:false:char array:0:2 array:0:8 array:0:16 array:0:3 array:0:0")
    }
}

[test(description = "typedefs: the entry after the type it names, a use adding no entry, one entry per name, a typedef of a function type declaring a function, typeof of a type name")]
def test_typedefs(t : T?) {
    t |> run("file scope") @(t : T?) {
        t |> equal(types_of("typedef unsigned long size; typedef size *sp, arr[2]; sp x; typedef int F(int); F *fp; F g; typeof(char *) tc;"),
                   "int:64:false:unsigned long typedef:size:0 ptr:0 typedef:sp:2 array:0:2 typedef:arr:4 int:32:true:int func:6:6:false typedef:F:7 ptr:7 int:8:false:char ptr:10")
    }
    t |> run("block scope: a name ends with its block, and one name keeps one entry whatever type a later block gives it") @(t : T?) {
        t |> equal(types_of("typedef short T; void f(void) \{ \{ typedef long T; T a; \} T b; \{ typedef char T; T c; \} \}"),
                   "int:16:true:short typedef:T:0 void func:2::false int:64:true:long int:8:false:char")
    }
}

[test(description = "parameters adjusted as clang adjusts them: an array, an array of unknown size, a function and an array typedef become pointers, the array never entered")]
def test_parameters(t : T?) {
    t |> equal(types_of("typedef char row[8]; void h(int a[3], int b[][4], int fn(void), row d, const int *e, ...);"),
               "int:8:false:char array:0:8 typedef:row:1 void int:32:true:int ptr:4 array:4:4 ptr:6 func:4::false ptr:8 ptr:0 func:3:5,7,9,10,5:true")
}

let BODY = "short g(long a, char *b) \{ unsigned x; \{ typedef double D; D y; \} for (float i; ; ) ; if (1) \{ long long z; \} else \{ signed char w; \} static unsigned short s; extern float e; int g2(void); short g(long, char *); switch (1) \{ case 1: \{ unsigned char c1; \} default: \{ _Bool b1; \} \} while (0) \{ long double ld; \} do \{ unsigned long ul; \} while (0); lab: \{ int *ip; \} return 0; \}"

[test(description = "a definition: its type, its parameters, then its body's declarations depth-first in source order, a block function declaration of a declared name adding nothing")]
def test_definition(t : T?) {
    t |> run("every statement form") @(t : T?) {
        t |> equal(types_of(BODY),
                   "int:16:true:short int:64:true:long int:8:false:char ptr:2 func:0:1,3:false int:32:false:unsigned int float:64:double typedef:D:6 float:32 int:32:true:int int:64:true:long long int:8:true:signed char int:16:false:unsigned short func:9::false int:8:false:unsigned char int:8:false:_Bool float:64:long double int:64:false:unsigned long ptr:9")
    }
    t |> run("an old-style definition: R (P...) with its parameters promoted, then each parameter in the identifier list's order") @(t : T?) {
        t |> equal(types_of("int k(a, b, c) char b; double a; int c[2]; \{ return 0; \}"),
                   "int:32:true:int float:64:double ptr:0 func:0:1,0,2:false int:8:false:char")
        t |> equal(types_of("int k(a, b, c) float a; unsigned short b; _Bool c; \{ return 0; \}"),
                   "int:32:true:int float:64:double func:0:1,0,0:false float:32 int:16:false:unsigned short int:8:false:_Bool")
        // Dumper A types the parameter by its mode (probe m29_knr)
        t |> equal(types_of("int f(x) int x __attribute__((mode(DI))); \{ return 0; \}"), "int:32:true:int int:64:true:long func:0:1:false")
    }
    t |> run("a block declaration of a function no declaration named yet adds its type and parameters") @(t : T?) {
        t |> equal(types_of("void f(void) \{ int g(char *); \}"), "void func:0::false int:32:true:int int:8:false:char ptr:3 func:2:4:false")
    }
}

[test(description = "an unsized array takes its count from its initializer: a string literal run's bytes, escapes and universal character names counted, a list's items with index designators, a braced string, braced rows, a pointer array's string item")]
def test_unsized_arrays(t : T?) {
    t |> equal(types_of("char s[] = \"ab\\n\\x41\\101\\u00e9\" \"c\"; int v[] = \{1, 2, 3\}; char u[] = \{\"xy\"\}; int m[][2] = \{\{1, 2\}, \{3, 4\}, \{5\}\}; extern int e[]; char w[][3] = \{\"a\", \"b\"\}; int d[] = \{5, [2] = 2, 3\}; char *q[] = \{\"z\"\};"),
               "int:8:false:char array:0:9 int:32:true:int array:2:3 array:0:3 array:2:2 array:5:3 array:2:-1 array:4:2 array:2:4 ptr:0 array:10:1 array:0:2")
}

let LIBRARY = "# 1 \"/lib/h.h\" 1\ntypedef unsigned long size_t;\ntypedef _Complex double cplx;\nint puts(const char *);\nstatic int lib_def(void) \{ return 0; \}\n# 2 \"t.c\" 2\nsize_t n; int f(void) \{ int puts(const char *); int lib_def(void); return 0; \}\n"

[test(description = "the own headers' declarations add no type: their typedef names resolve, their function names count as declared, an untyped one refused where the unit uses it")]
def test_library(t : T?) {
    t |> equal(types_of(LIBRARY, false, "/lib/"), "int:64:false:unsigned long int:32:true:int func:1::false")
    t |> equal(types_of(LIBRARY + "cplx c;\n", false, "/lib/"),
               "error: t.c:3:1: the typedef name 'cplx' is not typed yet: /lib/h.h:2:9: a complex type is not typed yet")
    t |> equal(types_of(LIBRARY), "error: /lib/h.h:2:9: a complex type is not typed yet")
}

// a type-changing attribute stands where Dumper A refuses the type's spelling: the declaration's
// name, a parameter's function's name, a member's tag; on a vector of a pointer or a function, where
// clang rejects it, at the attribute
def private type_attribute_places(t : T?) {
    let rows = [
        // probe: vector_size_spec, Dumper A refuses at 2:46
        ("void f(void);\n__attribute__((vector_size(16))) int g;", "2:38: the attribute 'vector_size'"),
        // probe: j2b_vector_size_ret, Dumper A refuses at 3:38
        ("int __attribute__((vector_size(16))) f(void);", "1:38: the attribute 'vector_size'"),
        // probe: j2b_vector_size_typedef_spec, Dumper A refuses at 3:46
        ("typedef __attribute__((vector_size(16))) int V;", "1:46: the attribute 'vector_size'"),
        // probe: j2b_ext_vector_spec, Dumper A refuses at 3:41
        ("__attribute__((ext_vector_type(4))) int g;", "1:41: the attribute 'ext_vector_type'"),
        // probe: j2b_vector_size_local_spec, Dumper A refuses at 3:55
        ("void f(void) \{ __attribute__((vector_size(16))) int v; \}", "1:53: the attribute 'vector_size'"),
        // probe: j2b_vector_size_member, Dumper A refuses at 3:8
        ("struct S \{ int a __attribute__((vector_size(16))); \};", "1:8: the attribute 'vector_size'"),
        // probe: j2b_vector_size_member_spec, Dumper A refuses at 3:8
        ("struct S \{ __attribute__((vector_size(16))) int a; \};", "1:8: the attribute 'vector_size'"),
        // probe: j2b_vector_size_second, Dumper A refuses at 3:8
        ("int a, b __attribute__((vector_size(16)));", "1:8: the attribute 'vector_size'"),
        // probe: j2b_vector_size_member_anon, Dumper A refuses at 3:1
        ("struct \{ int a __attribute__((vector_size(16))); \} s;", "1:1: the attribute 'vector_size'"),
        // probe: j2b_vector_size_param (a definition's parameter), Dumper A refuses at 3:12
        ("static int f(int x __attribute__((vector_size(16)))) \{ return 0; \}", "1:12: the attribute 'vector_size'"),
        // clang refuses, probe: j2b_vector_size_fn_after (a vector of a function, at the attribute)
        ("int f(void) __attribute__((vector_size(16)));", "1:28: the attribute 'vector_size'"),
        // clang refuses, probe: j2d_vs_arr (a vector of an array, at the attribute)
        ("typedef int va[2] __attribute__((vector_size(6)));", "1:34: the attribute 'vector_size'"),
        // clang refuses, probe: j2e_vs_arr_var
        ("int a[2] __attribute__((vector_size(8)));", "1:25: the attribute 'vector_size'"),
        // clang refuses, probe: j2e_vs_arr_member
        ("struct S \{ int a[2] __attribute__((vector_size(8))); \};", "1:36: the attribute 'vector_size'"),
        // clang refuses, probe: j2e_vs_arr_param
        ("void f(int a[2] __attribute__((vector_size(8))));", "1:32: the attribute 'vector_size'"),
        // clang refuses, probe: j2e_vs_arr_local
        ("int main(void) \{ int a[2] __attribute__((vector_size(8))); return 0; \}", "1:42: the attribute 'vector_size'"),
        // clang refuses, probe: j2e_vs_arr_ptrs
        ("typedef int *X[2] __attribute__((vector_size(8)));", "1:34: the attribute 'vector_size'"),
        // clang refuses, probe: j2e_vs_arr_2d
        ("typedef int X[2][3] __attribute__((vector_size(8)));", "1:36: the attribute 'vector_size'"),
        // clang refuses, probe: j2e_ext_vector_arr
        ("typedef int X[2] __attribute__((ext_vector_type(2)));", "1:33: the attribute 'ext_vector_type'")
    ]
    for (row in rows) {
        t |> equal(types_of(row._0), "error: t.c:{row._1}, which changes a type, is not typed yet", row._0)
    }
    // clang refuses, probes: j2b_mode_ptr_after, j2e_mode_arr, m17_ptrafter, m26_array (a mode of a pointer or an array, clang's error at the attribute)
    t |> equal(types_of("int *p __attribute__((mode(DI)));"), "error: t.c:1:23: mode attribute only supported for integer and floating-point types")
    t |> equal(types_of("typedef int X[2] __attribute__((mode(QI)));"), "error: t.c:1:33: mode attribute only supported for integer and floating-point types")
}

[test(description = "every construct the builder does not type yet is refused at its place")]
def test_refusals(t : T?) {
    t |> equal(types_of("_Complex double c;"), "error: t.c:1:1: a complex type is not typed yet")
    t |> equal(types_of("_Atomic int a;"), "error: t.c:1:1: an _Atomic type is not typed yet")
    t |> equal(types_of("__builtin_va_list ap;"), "int:64:false:unsigned long long array:0:3 tag:0")
    t |> equal(types_of("typeof(1) x;"), "int:32:true:int")
    t |> equal(types_of("typeof(y) x;"), "error: t.c:1:8: use of undeclared identifier 'y'")
    // clang refuses, probe: j2c_undeclared_after_aligned (an `aligned` argument's undeclared-identifier error ends with it)
    t |> equal(types_of("int g __attribute__((aligned(4)));\ntypeof(__y) x;"), "error: t.c:2:8: the identifier '__y', which names no variable or function the builder knows, is not typed yet")
    t |> equal(types_of("_Alignas(8) int x;"), "error: t.c:1:1: an _Alignas alignment is not typed yet")
    // Dumper A types a mode (probe m04_di)
    t |> equal(types_of("int x __attribute__((mode(DI)));"), "int:64:true:long")
    // probe: vector_size_typedef, Dumper A refuses its type spelling at the declaration's name
    t |> equal(types_of("typedef int v4 __attribute__((__vector_size__(16)));"), "error: t.c:1:13: the attribute '__vector_size__', which changes a type, is not typed yet")
    // probe: j2b_vector_size_spec_ptr, Dumper A refuses its type spelling at the declaration's name
    t |> equal(types_of("int __attribute__((vector_size(8))) *p;"), "error: t.c:1:38: the attribute 'vector_size', which changes a type, is not typed yet")
    // clang refuses, probe: j2b_vector_size_ptr (a vector of a pointer, clang's error at the attribute)
    t |> equal(types_of("int * __attribute__((mode(DI))) p;"), "error: t.c:1:22: mode attribute only supported for integer and floating-point types")
    // Dumper A types a mode in a declarator's parentheses and a parameter's (probes m33_paren, m13_param)
    t |> equal(types_of("int (__attribute__((mode(DI))) p);"), "int:64:true:long")
    t |> equal(types_of("void f(int x __attribute__((mode(DI))));"), "void int:64:true:long func:0:1:false")
    type_attribute_places(t)
    t |> equal(types_of("void f(int n) \{ int a[n]; \}"), "error: t.c:1:23: an array size other than an integer constant expression is not typed yet")
    t |> equal(types_of("int a[4294967296];"), "error: t.c:1:7: an array size below 0 or past 2^31 - 1 is not typed yet")
    // queue row 131: clang folds a `const` size past 2^31 - 1 (probe: 4000000000 elements, native sizeof 16000000000)
    t |> equal(types_of("const unsigned n = 4000000000u; int a[n];"), "error: t.c:1:39: an array size below 0 or past 2^31 - 1 is not typed yet")
    // queue row 131: past the address space clang does not fold (probe: clang 22 1:47 variable length array declaration not allowed at file scope)
    t |> equal(types_of("const long long n = 0x4000000000000000LL; int a[n];"), "error: t.c:1:49: an array size below 0 or past 2^31 - 1 is not typed yet")
    t |> equal(types_of("int a[1 - 2];"), "error: t.c:1:7: 'a' declared as an array with a negative size")
    t |> equal(types_of("void f(int n, int (*a)[*]);"), "error: t.c:1:19: a variable-length array is not typed yet")
    t |> equal(types_of("void f(int n) \{ int a[] = \{[n] = 1\}; \}"), "error: t.c:1:28: an array index other than an integer constant expression is not typed yet")
    t |> equal(types_of("int s[] = L\"x\";"), "error: t.c:1:11: a wide string literal is not typed yet")
    t |> equal(types_of("char s[] = L\"x\";"), "error: t.c:1:12: a wide string literal is not typed yet")
    t |> equal(types_of("int s[] = (\{ 1; \});"), "error: t.c:1:11: an unsized array initialized by this expression is not typed yet")
}
[test(description = "a declaration's specifiers name one type for all its declarators: a typedef one of them binds does not change the next")]
def test_specifiers_once(t : T?) {
    t |> equal(types_of("typedef int T; void f(void) \{ typedef T T2, *T, T3; T3 x; \}"),
               "int:32:true:int typedef:T:0 void func:2::false typedef:T2:0 ptr:0 typedef:T3:0")
}

[test(description = "a redeclaration takes the composite of the earlier type: a prototype kept by a declaration with none, an array size kept by one with none, a header's prototype; any other different type refused")]
def test_redeclarations(t : T?) {
    t |> equal(types_of("int f(int); int f();"), "int:32:true:int func:0:0:false")
    t |> equal(types_of("int f(); int f(int x) \{ return x; \}"), "int:32:true:int func:0::false func:0:0:false")
    t |> equal(types_of("int f(); int f(a) int a; \{ return a; \}"), "int:32:true:int func:0::false func:0:0:false")
    t |> equal(types_of("void f(const int x); void f(int x);"), "void int:32:true:int func:0:1:false")
    t |> equal(types_of("int x; const int x;"), "error: t.c:1:18: a redeclaration of 'x' with other qualifiers is invalid C, which clang rejects")
    t |> equal(types_of("extern const int a[]; const int a[2];"), "int:32:true:int array:0:-1 array:0:2")
    t |> equal(types_of("extern int a[3]; int a[];"), "int:32:true:int array:0:3")
    t |> equal(types_of("extern int a[]; int a[2];"), "int:32:true:int array:0:-1 array:0:2")
    t |> equal(types_of("int g(int); void h(void) \{ extern int g(); \}"), "int:32:true:int func:0:0:false void func:2::false")
    t |> equal(types_of(LIBRARY + "int puts();\n", false, "/lib/"),
               "int:64:false:unsigned long int:32:true:int func:1::false int:8:false:char ptr:3 func:1:4:false")
    t |> equal(types_of("int f(int); int f(char);"),
               "error: t.c:1:17: a redeclaration of 'f' whose type differs from the earlier one's is not typed yet (its composite type waits for the Aggregates phase)")
    t |> equal(types_of("int a[2]; int a[3];"),
               "error: t.c:1:15: a redeclaration of 'a' whose type differs from the earlier one's is not typed yet (its composite type waits for the Aggregates phase)")
}

[test(description = "arrays of unknown size: one a typedef names sized by the initializer, a tentative definition completed to one element unless a later definition sizes it")]
def test_array_completion(t : T?) {
    t |> equal(types_of("typedef char A[]; A a = \"hello\";"), "int:8:false:char array:0:-1 typedef:A:1 array:0:6")
    t |> equal(types_of("typedef int V[]; V v = \{1, 2\};"), "int:32:true:int array:0:-1 typedef:V:1 array:0:2")
    t |> equal(types_of("int a[];"), "int:32:true:int array:0:1")
    t |> equal(types_of("int a[]; int a[5];"), "int:32:true:int array:0:-1 array:0:5")
    t |> equal(types_of("int a[]; int a[];"), "int:32:true:int array:0:-1 array:0:1")
    t |> equal(types_of("int b[]; extern int b[];"), "int:32:true:int array:0:1 array:0:-1")
    t |> equal(types_of("extern int e[];"), "int:32:true:int array:0:-1")
    t |> equal(types_of("int a[]; extern int a[5];"),
               "error: t.c:1:5: an array of unknown size defined tentatively and sized by a later extern declaration is not typed yet (its completion waits for the Aggregates phase)")
}

[test(description = "a typedef of void alone in a parameter list is (void), no parameter")]
def test_void_typedef(t : T?) {
    t |> equal(types_of("typedef void V; int f(V);"), "void typedef:V:0 int:32:true:int func:2::false")
    t |> equal(types_of("typedef void V; int f(const V);"), "void typedef:V:0 int:32:true:int func:2::false")
}

[test(description = "type-changing constructs are refused wherever they stand: _Atomic on a pointer or an array parameter, the __ext_vector_type__ spelling, a header typedef's trailing attribute, a designator past the largest count")]
def test_refusals_everywhere(t : T?) {
    t |> equal(types_of("int * _Atomic p;"), "error: t.c:1:7: an _Atomic type is not typed yet")
    t |> equal(types_of("void f(int a[_Atomic 2]);"), "error: t.c:1:14: an _Atomic type is not typed yet")
    // probe: ext_vector_typedef, Dumper A refuses its type spelling at the declaration's name
    t |> equal(types_of("typedef int V __attribute__((__ext_vector_type__(4))); V a;"),
               "error: t.c:1:13: the attribute '__ext_vector_type__', which changes a type, is not typed yet")
    t |> equal(types_of("# 1 \"/lib/h.h\" 1\ntypedef int V __attribute__((vector_size(16)));\n# 2 \"t.c\" 2\nV a;\n", false, "/lib/"),
               "error: t.c:2:1: the typedef name 'V' is not typed yet: /lib/h.h:1:30: the attribute 'vector_size', which changes a type, is not typed yet")
    t |> equal(types_of("int a[] = \{[2147483647] = 1\};"), "error: t.c:1:12: an array sized past 2^31 - 1 is not typed yet")
    t |> equal(types_of("int a[] = \{[2147483646] = 1\};"), "int:32:true:int array:0:2147483647")
}


[test(description = "the branches each unit reaches: the other spellings of a type-changing attribute, a parameter's parenthesised or abstract declarator, hex sizes, octal and UCN escapes by length, a designator of another kind, a size a later designator does not shrink, an unsized array inside a declarator, the boundaries of old-style promotion and of a void typedef list, a function typedef parameter")]
def test_branch_inputs(t : T?) {
    t |> equal(types_of("int x __attribute__((__mode__(DI)));"), "int:64:true:long")
    // probe: ext_vector_typedef, Dumper A refuses its type spelling at the declaration's name
    t |> equal(types_of("typedef int V __attribute__((ext_vector_type(4))); V a;"), "error: t.c:1:13: the attribute 'ext_vector_type', which changes a type, is not typed yet")
    t |> equal(types_of("void f(int (a)[3]);"), "void int:32:true:int ptr:1 func:0:2:false")
    t |> equal(types_of("void f(int []);"), "void int:32:true:int ptr:1 func:0:2:false")
    t |> equal(types_of("typedef char row[8]; void g(row);"), "int:8:false:char array:0:8 typedef:row:1 void ptr:0 func:3:4:false")
    t |> equal(types_of("char a[0xA];"), "int:8:false:char array:0:10")
    t |> equal(types_of("char s[] = \"\\1012\";"), "int:8:false:char array:0:3")
    t |> equal(types_of("char s[] = \"\\U0001F600\";"), "int:8:false:char array:0:5")
    // clang 22 -fsyntax-only sizes: a raw literal's bytes as written, u8 and named or delimited escapes decoded
    t |> equal(types_of("char s[] = R\"(a\\n)\";"), "int:8:false:char array:0:4")
    t |> equal(types_of("char s[] = u8\"\\u00e9\";"), "int:8:false:char array:0:3")
    t |> equal(types_of("char s[] = \"\\N\{GREEK SMALL LETTER ALPHA\}\";"), "int:8:false:char array:0:3")
    t |> equal(types_of("char s[] = \"\\x\{41\}\\o\{101\}\\u\{3b1\}\";"), "int:8:false:char array:0:5")
    t |> equal(types_of("char s[] = u8R\"x(()x\" \"z\";"), "int:8:false:char array:0:3")
    // clang 22 sizes: a line splice in a raw string's body stays, its `\r\n` one byte, a `\r\n` one byte, a lone `\r` itself
    t |> equal(types_of("char s[] = R\"(a\\\nb)\";"), "int:8:false:char array:0:5")
    t |> equal(types_of("char s[] = R\"(a\\  \nb)\";"), "int:8:false:char array:0:7")
    t |> equal(types_of("char s[] = R\"(ab)\\\n\")\";"), "int:8:false:char array:0:7")
    t |> equal(types_of("char s[] = R\"(a\\\r\nb)\";"), "int:8:false:char array:0:5")
    t |> equal(types_of("char s[] = R\"(a\r\nb)\";"), "int:8:false:char array:0:4")
    t |> equal(types_of("char s[] = R\"(a\\\rb)\";"), "int:8:false:char array:0:5")
    t |> equal(types_of("char s[] = u8R\"x(a\\\nb)x\";"), "int:8:false:char array:0:5")
    t |> equal(types_of("char s[] = R\"ab(q)a\\\nb\")ab\";"), "int:8:false:char array:0:8")
    t |> equal(types_of("char s[] = \"\\u20ac\";"), "int:8:false:char array:0:4")
    t |> equal(types_of("char s[] = \"\\u0024\";"), "int:8:false:char array:0:2")
    t |> equal(types_of("char s[] = \"\\u00E9\";"), "int:8:false:char array:0:3")
    t |> equal(types_of("int a[] = \{.x = 1\};"), "error: t.c:1:12: a member designator of other than a struct or union is not typed yet")
    t |> equal(types_of("int a[] = \{1, 2, 3, [0] = 9\};"), "int:32:true:int array:0:3")
    t |> equal(types_of("int (*p)[];"), "int:32:true:int array:0:-1 ptr:1")
    t |> equal(types_of("int k(a) unsigned a; \{ return 0; \}"), "int:32:true:int int:32:false:unsigned int func:0:1:false")
    t |> equal(types_of("typedef int I; int f(I);"), "int:32:true:int typedef:I:0 func:0:0:false")
    t |> equal(types_of("typedef int F(int); void h(F f);"), "int:32:true:int func:0:0:false typedef:F:1 void ptr:1 func:3:4:false")
}

[test(description = "the branches of scopes, sizes and redeclarations each unit reaches: a block typedef's end restoring or erasing, a sized typedef array kept, a later extern's size through its initializer or parentheses, the result and element of a redeclaration, the prototype kept, a block variable and a block extern, an old-style body, a header's definition, _Atomic before a tag, _Alignas of a type")]
def test_branch_scopes(t : T?) {
    t |> equal(types_of("typedef short T; void f(void) \{ \{ typedef long T; \} T *b; \}"), "int:16:true:short typedef:T:0 void func:2::false int:64:true:long ptr:0")
    t |> equal(types_of("# 1 \"/lib/h.h\" 1\ntypedef struct F FILE;\n# 2 \"t.c\" 2\nvoid f(void) \{ \{ typedef int FILE; \} FILE *fp; \}\n", false, "/lib/"),
               "void func:0::false int:32:true:int typedef:FILE:2 tag:0 ptr:4")
    t |> equal(types_of("typedef char B[4]; B b = \"a\";"), "int:8:false:char array:0:4 typedef:B:1")
    t |> equal(types_of("int a[]; extern int a[] = \{1, 2\};"),
               "error: t.c:1:5: an array of unknown size defined tentatively and sized by a later extern declaration is not typed yet (its completion waits for the Aggregates phase)")
    t |> equal(types_of("int a[]; extern int (a[5]);"),
               "error: t.c:1:5: an array of unknown size defined tentatively and sized by a later extern declaration is not typed yet (its completion waits for the Aggregates phase)")
    t |> equal(types_of("int f(); long f(int);"),
               "error: t.c:1:15: a redeclaration of 'f' whose type differs from the earlier one's is not typed yet (its composite type waits for the Aggregates phase)")
    t |> equal(types_of("extern int a[]; long a[2];"),
               "error: t.c:1:22: a redeclaration of 'a' whose type differs from the earlier one's is not typed yet (its composite type waits for the Aggregates phase)")
    t |> equal(types_of("int f(int); int f(); int f();"), "int:32:true:int func:0:0:false")
    t |> equal(types_of("int a[2]; void f(void) \{ int a[3]; \}"), "int:32:true:int array:0:2 void func:2::false array:0:3")
    t |> equal(types_of("int a[3]; void f(void) \{ extern int a[]; \}"), "int:32:true:int array:0:3 void func:2::false")
    t |> equal(types_of("int k(a) int a; \{ long x; return 0; \}"), "int:32:true:int func:0:0:false int:64:true:long")
    t |> equal(types_of("# 1 \"/lib/h.h\" 1\nstatic long lib_def(void) \{ return 0; \}\n# 2 \"t.c\" 2\nint f(void) \{ long lib_def(void); return 0; \}\n", false, "/lib/"),
               "int:32:true:int func:0::false")
    t |> equal(types_of("_Atomic struct S *p;"), "error: t.c:1:1: an _Atomic type is not typed yet")
    t |> equal(types_of("_Alignas(int) int x;"), "error: t.c:1:1: an _Alignas alignment is not typed yet")
}

[test(description = "a GNU binary literal sizes an array as its base-2 value")]
def test_binary_size(t : T?) {
    t |> equal(types_of("int a[0b11];"), "int:32:true:int array:0:3")
}

[test(description = "an array declarator's constant size below 0 is clang's error where clang's Sema reads the declarator, at the size and naming the declarator's name, a parameter's too though it becomes a pointer; an abstract one's is 'array size is negative' (clang 22.1.8: probes zz/neg.c, neg2.c)")]
def test_negative_array_sizes(t : T?) {
    // clang refuses each row: its first error, in clang's words at clang's place (probes zz neg.clang.txt)
    let rows <- [
        ("int a[-1];", "error: t.c:1:7: 'a' declared as an array with a negative size"),
        ("void f(int b[-2]);", "error: t.c:1:14: 'b' declared as an array with a negative size"),
        ("int f2(void) \{ int c[-3]; return 0; }", "error: t.c:1:22: 'c' declared as an array with a negative size"),
        ("struct S \{ int d[-4]; };", "error: t.c:1:18: 'd' declared as an array with a negative size"),
        ("int (*e)[-5];", "error: t.c:1:10: 'e' declared as an array with a negative size"),
        ("typedef int T[-6];", "error: t.c:1:15: 'T' declared as an array with a negative size"),
        ("void g(int [-7]);", "error: t.c:1:13: array size is negative"),
        ("int h[2][-8];", "error: t.c:1:10: 'h' declared as an array with a negative size"),
        ("int k = sizeof(int[-9]);", "error: t.c:1:20: array size is negative"),
        ("int b[(1) - 4];", "error: t.c:1:7: 'b' declared as an array with a negative size"),
    ]
    for (row in rows) {
        t |> equal(types_of(row._0), row._1)
    }
}

[test(description = "an array size no integer constant expression gives where no variable-length array may stand is clang's error at the declarator's name: at file scope, in a block's `extern` or `static` declaration, in a member, in a function's result, and in a static object's initializer at the initializer; a size of floating type, a negative folded size, a `sizeof` or `typeof` of a variable-length type name, as clang words each (clang 22.1.8: probes r126 fourth/f*, b*, review/s*)")]
def test_file_scope_variable_sizes(t : T?) {
    // clang refuses each row: its first error, in clang's words at clang's place
    let rows <- [
        ("int t(int); int x[t(1)];", "error: t.c:1:17: variable length array declaration not allowed at file scope"),
        ("int t(int); int x[t(1)], y[t(2)];", "error: t.c:1:17: variable length array declaration not allowed at file scope"),
        ("int t(int); int x[2], y[t(2)];", "error: t.c:1:23: variable length array declaration not allowed at file scope"),
        ("int t(int); extern int x[t(1)];", "error: t.c:1:24: variable length array declaration not allowed at file scope"),
        ("int t(int); typedef int A[2][t(1)];", "error: t.c:1:25: variable length array declaration not allowed at file scope"),
        ("int t(int); static int x[t(1)];", "error: t.c:1:24: variable length array declaration not allowed at file scope"),
        ("int t(int); int (*p)[t(1)];", "error: t.c:1:19: variably modified type declaration not allowed at file scope"),
        ("int t(int); int a[t(1)][2];", "error: t.c:1:17: variable length array declaration not allowed at file scope"),
        ("int t(int); typedef int (*P)[t(1)];", "error: t.c:1:27: variably modified type declaration not allowed at file scope"),
        ("int t(int); struct S \{ int n; int m[t(1)]; };", "error: t.c:1:35: fields must have a constant size: 'variable length array in structure' extension will never be supported"),
        ("int t(int); struct S \{ int (*q)[t(1)]; };", "error: t.c:1:30: fields must have a constant size: 'variable length array in structure' extension will never be supported"),
        ("int t(int); int y = sizeof(int[t(1)]);", "error: t.c:1:21: initializer element is not a compile-time constant"),
        ("int t(int); int y = 1 + sizeof(int[t(1)]);", "error: t.c:1:21: initializer element is not a compile-time constant"),
        ("const int n = 3; int y = sizeof(int[n]);", "error: t.c:1:26: initializer element is not a compile-time constant"),
        ("int t(int); int (*g(void))[t(1)];", "error: t.c:1:19: function declaration cannot have variably modified type"),
        ("int t(int); int (*g(void))[t(1)] \{ return 0; }", "error: t.c:1:19: function declaration cannot have variably modified type"),
        ("void f(int n) \{ extern int a[n]; }", "error: t.c:1:28: variable length array declaration cannot have 'extern' linkage"),
        ("void f(int n) \{ static int a[n]; }", "error: t.c:1:28: variable length array declaration cannot have 'static' storage duration"),
        ("void f(int n) \{ extern int (*p)[n]; }", "error: t.c:1:30: variably modified type declaration cannot have 'extern' linkage"),
        ("void f(int n) \{ extern int (*g(void))[n]; }", "error: t.c:1:30: function declaration cannot have variably modified type"),
        ("void f(int n) \{ struct S \{ int m[n]; }; }", "error: t.c:1:32: fields must have a constant size: 'variable length array in structure' extension will never be supported"),
        ("void f(int n) \{ static int y = sizeof(int[n]); }", "error: t.c:1:32: initializer element is not a compile-time constant"),
        ("int n; int a[n];", "error: t.c:1:12: variable length array declaration not allowed at file scope"),
        ("const int n = 3; int (*f(void))[n] \{ return 0; }", "error: t.c:1:24: function declaration cannot have variably modified type"),
        ("const int n = 3; int (*f(void))[n];", "error: t.c:1:24: function declaration cannot have variably modified type"),
        ("const int n = 3; void g(void) \{ extern int (*f(void))[n]; }", "error: t.c:1:46: function declaration cannot have variably modified type"),
        ("const int n = 3; int (*(*fp)(void))[n];", "error: t.c:1:26: variably modified type declaration not allowed at file scope"),
        ("const int n = 3; struct S \{ int (*(*fp)(void))[n]; } s;", "error: t.c:1:37: fields must have a constant size: 'variable length array in structure' extension will never be supported"),
        ("const int n = 3; typedef int (*F(void))[n];", "error: t.c:1:32: variably modified type declaration not allowed at file scope"),
        ("const int n = 3; int (*a[2])[n];", "error: t.c:1:24: variably modified type declaration not allowed at file scope"),
        ("const int n = 3; void g(void) \{ extern int (*(*fp)(void))[n]; }", "error: t.c:1:48: variably modified type declaration cannot have 'extern' linkage"),
        ("const int n = 3; int b[sizeof(int[n])];", "error: t.c:1:22: variable length array declaration not allowed at file scope"),
        ("const int n = 3; struct S \{ int b[sizeof(int[n])]; } s;", "error: t.c:1:33: fields must have a constant size: 'variable length array in structure' extension will never be supported"),
        ("const int n = 3; void g(void) \{ static int b[sizeof(int[n])]; }", "error: t.c:1:44: variable length array declaration cannot have 'static' storage duration"),
        ("int a[sizeof(int[(1, 3)])];", "error: t.c:1:5: variable length array declaration not allowed at file scope"),
        ("const int n = 3; int b[sizeof(typeof(int[n]))];", "error: t.c:1:22: variable length array declaration not allowed at file scope"),
        ("const int n = -1; int a[n];", "error: t.c:1:23: variable length array declaration not allowed at file scope"),
        ("const int n = -1; struct S \{ int a[n]; } s;", "error: t.c:1:34: array size is negative"),
        ("const int n = -1; typedef int T[n];", "error: t.c:1:31: array size is negative"),
        ("const int n = -1; int (*p)[n];", "error: t.c:1:25: variably modified type declaration not allowed at file scope"),
        ("const float n = 3.5; int a[n];", "error: t.c:1:28: size of array has non-integer type 'float'"),
        ("const float n = 3.5; struct S \{ int a[n]; } s;", "error: t.c:1:39: size of array has non-integer type 'float'"),
        ("int a[3.5];", "error: t.c:1:7: size of array has non-integer type 'double'"),
        ("void f(void) \{ float x = 1; int a[x]; }", "error: t.c:1:35: size of array has non-integer type 'float'"),
        ("int g; int a[(g, 2)];", "error: t.c:1:12: variable length array declaration not allowed at file scope"),
        ("int g; int a[(g = 1, 2)];", "error: t.c:1:12: variable length array declaration not allowed at file scope"),
        ("const union \{ int a; int b; } u = \{ 3 }; int a[u.b];", "error: t.c:1:46: variable length array declaration not allowed at file scope"),
        ("const int k[] = \{ 3, 4 }; int a[k[2]];", "error: t.c:1:31: variable length array declaration not allowed at file scope"),
        ("const int k[] = \{ 3, 4 }; int a[k[-1]];", "error: t.c:1:31: variable length array declaration not allowed at file scope"),
        ("int f(void) \{ extern const int n; static int a[n]; return sizeof a; } const int n = 3;", "error: t.c:1:46: variable length array declaration cannot have 'static' storage duration"),
        ("int g; int *p = (int[g])\{1};", "error: t.c:1:17: compound literal cannot be of variable-length array type"),
        ("void f(void) \{ int g = 3; int *p = (int[g])\{1}; }", "error: t.c:1:36: compound literal cannot be of variable-length array type"),
        ("const int n = -1; int *p = (int[n])\{1};", "error: t.c:1:28: array size is negative"),
        ("const float n = 3.5; int *p = (int[n])\{1};", "error: t.c:1:36: size of array has non-integer type 'float'"),
        ("const int n = 3; long s = sizeof(int[n]);", "error: t.c:1:27: initializer element is not a compile-time constant"),
        ("const int n = 3; int a[2] = \{ sizeof(int[n]), 1 };", "error: t.c:1:31: initializer element is not a compile-time constant"),
        ("const int n = 3; struct \{ int a; long b; } s = \{ 1, sizeof(int[n]) };", "error: t.c:1:53: initializer element is not a compile-time constant"),
        ("const int n = 3; int a[2] = \{ 1, sizeof(int[n]) };", "error: t.c:1:34: initializer element is not a compile-time constant"),
        ("const int n = 3; int a[] = \{ 1, sizeof(int[n]) };", "error: t.c:1:33: initializer element is not a compile-time constant"),
        ("const int n = 3; int a[2][2] = \{ \{ 1, sizeof(int[n]) } };", "error: t.c:1:39: initializer element is not a compile-time constant"),
        ("const int n = 3; int a[2] = \{ [1] = sizeof(int[n]) };", "error: t.c:1:37: initializer element is not a compile-time constant"),
        ("const int n = 3; void f(void) \{ static int a[2] = \{ 1, sizeof(int[n]) }; }", "error: t.c:1:56: initializer element is not a compile-time constant"),
        ("const int n = 3; typeof(int[n]) x;", "error: t.c:1:33: variable length array declaration not allowed at file scope"),
        ("const int n = 3; typeof(int[n]) x, y;", "error: t.c:1:33: variable length array declaration not allowed at file scope"),
        ("const int n = 3; typeof(int[n]) *x;", "error: t.c:1:34: variably modified type declaration not allowed at file scope"),
        ("const int n = 3; typedef typeof(int[n]) T;", "error: t.c:1:41: variable length array declaration not allowed at file scope"),
        ("const int n = 3; struct S \{ typeof(int[n]) m; } s;", "error: t.c:1:44: fields must have a constant size: 'variable length array in structure' extension will never be supported"),
        ("const int n = 3; struct S \{ typeof(int[n]) *m; } s;", "error: t.c:1:45: fields must have a constant size: 'variable length array in structure' extension will never be supported"),
        ("const int n = 3; void f(void) \{ static typeof(int[n]) x; }", "error: t.c:1:55: variable length array declaration cannot have 'static' storage duration"),
        ("const int n = 3; void f(void) \{ extern typeof(int[n]) x; }", "error: t.c:1:55: variable length array declaration cannot have 'extern' linkage"),
        ("const int n = 3; void f(void) \{ extern typeof(int[n]) *x; }", "error: t.c:1:56: variably modified type declaration cannot have 'extern' linkage"),
    ]
    for (row in rows) {
        t |> equal(types_of(row._0), row._1)
    }
}

[test(description = "an array size GNU folds where no variable-length array may stand - a `const` integer object, a comma whose left operand clang evaluates and discards (a constant, a string literal, a static object's address) - is the folded constant, through pointers and arrays of variable length; a prototype's parameter sizes stay its parameters' (clang 22.1.8 accepts each: probes r126 fourth/f11, f17-f19, f22-f24, b05, b07, f14, review/ rows)")]
def test_folded_variable_sizes(t : T?) {
    let rows <- [
        ("const int n = 3; int a[n];", "int:32:true:int array:0:3"),
        ("int a[(1, 2)];", "int:32:true:int array:0:2"),
        ("const int n = 3; struct S \{ int m[n]; } s;", "int:32:true:int tag:0 array:0:3"),
        ("const int n = 3; int (*p)[n];", "int:32:true:int array:0:3 ptr:1"),
        ("void f(void) \{ const int m = 3; static int a[m]; }", "void func:0::false int:32:true:int array:2:3"),
        ("int t(int); int g(int n, int a[t(n)]);", "int:32:true:int func:0:0:false ptr:0 func:0:0,2:false"),
        ("const int n = 3; typedef int B[n]; B b;", "int:32:true:int array:0:3 typedef:B:1"),
        ("const int n = 3; extern int a[n];", "int:32:true:int array:0:3"),
        ("const int n = 3; int a[2][n];", "int:32:true:int array:0:3 array:1:2"),
        ("const int n = 3; int (*(*a)[n])[n];", "int:32:true:int array:0:3 ptr:1 array:2:3 ptr:3"),
        ("const int n = 3; int b[_Alignof(int[n])];", "int:32:true:int array:0:4"),
        ("int a[(\"x\", 2)];", "int:32:true:int array:0:2"),
        ("int g = 4; int a[(&g, 2)];", "int:32:true:int array:0:2"),
        ("const int n = 3; int a[(n, 2.5, 4)];", "int:32:true:int array:0:4"),
        ("int a[(1.5, 2)];", "int:32:true:int array:0:2"),
        ("struct S \{ int a, b, c; }; const struct S s = \{ .c = 5 }; int a[s.c]; int b[s.b + 1];", "tag:0 int:32:true:int array:1:5 array:1:1"),
        ("const union \{ int a; float f; } u = \{ 3 }; int a[u.a];", "tag:0 int:32:true:int float:32 array:1:3"),
        ("struct P \{ int x, y; }; const struct \{ struct P p; int z; } s = \{ \{ 1, 2 }, 3 }; int a[s.p.y];", "tag:0 int:32:true:int tag:1 array:1:2"),
        ("struct P \{ int x, y; }; const struct P ps[] = \{ \{ 1, 2 }, \{ 3, 4 } }; int a[ps[1].y];", "tag:0 int:32:true:int array:0:2 array:1:4"),
        ("const char str[] = \"abc\"; int a[str[1]]; int b[str[3] + 1];", "int:8:false:char array:0:4 int:32:true:int array:2:98 array:2:1"),
        ("const int i = 1; const int k[] = \{ 3, 4 }; int a[k[i]];", "int:32:true:int array:0:2 array:0:4"),
        ("const int k[4] = \{ 3, 4 }; int a[k[3] + 1];", "int:32:true:int array:0:4 array:0:1"),
        ("const int k[] = \{ [3] = 7 }; int a[k[3]];", "int:32:true:int array:0:4 array:0:7"),
        ("const int *const cp = 0; int a[cp == 0 ? 2 : 3];", "int:32:true:int ptr:0 array:0:2"),
        ("int g; const int *const cp = &g; int a[cp == 0 ? 2 : 3];", "int:32:true:int ptr:0 array:0:3"),
        ("int g; const int *const cp = &g; const int n = 2; int a[(cp, n)];", "int:32:true:int ptr:0 array:0:2"),
        ("const int n = 3; int f(void) \{ extern const int n; static int a[n]; return sizeof a; }", "int:32:true:int func:0::false array:0:3 int:64:false:unsigned long"),
        ("struct S \{ int a, b; }; const struct S s = \{ 1, 2 }; struct T \{ int m[s.b]; } t;", "tag:0 int:32:true:int tag:1 array:1:2"),
    ]
    for (row in rows) {
        t |> equal(types_of(row._0), row._1)
    }
    // spec: docs/very-detailed-plan.md:33 (C99 minus VLAs): clang takes a block's `static` pointer to a variable-length array (also one a `typeof` names), a block's typedef of one and a prototype's parameter of one; refused at the size
    t |> equal(types_of("void f(int n) \{ static int (*p)[n]; }"), "error: t.c:1:33: an array size other than an integer constant expression is not typed yet")
    t |> equal(types_of("void f(int n) \{ typedef int T[n]; }"), "error: t.c:1:31: an array size other than an integer constant expression is not typed yet")
    t |> equal(types_of("int g(int n, int (*a)[n]);"), "error: t.c:1:23: an array size other than an integer constant expression is not typed yet")
    t |> equal(types_of("const int n = 3; void f(void) \{ static typeof(int[n]) *x; }"), "error: t.c:1:51: an array size other than an integer constant expression is not typed yet")
    // spec: docs/very-detailed-plan.md:33: clang takes a cast to a pointer to a variable-length array in a static initializer unfolded (Dumper A refuses it too)
    t |> equal(types_of("const int n = 3; int (*p)[3] = (int(*)[n])0;"), "error: t.c:1:40: an array size other than an integer constant expression is not typed yet")
    t |> equal(types_of("int g; int (*p)[3] = (int(*)[g])0;"), "error: t.c:1:30: an array size other than an integer constant expression is not typed yet")
    // spec: docs/very-detailed-plan.md:33: a block's automatic array sized by a `const` object is a variable-length array to clang (probe: clang 22 -Wvla warns `variable length array used`), never GNU-folded
    t |> equal(types_of("void f(void) \{ const int m = 3; int a[m]; }"), "error: t.c:1:39: an array size other than an integer constant expression is not typed yet")
}

[test(description = "a `const` pointer's value in an array size GNU folds where no variable-length array may stand: null or an object of static storage, a function, a string literal, as a truth value (`!`, `&&`, `||`, `?:`, `_Bool`), converted to an integer (null only), compared, subtracted and read through, a `const` aggregate's pointer item too, in a member's and a block `static`'s size; a function pointer and a `void *` step by 1 byte, as GNU sizes both, a function compares equal to another function's address at any offset and orders at offset 0, an array of function pointers steps by 8 (clang 22.1.8 accepts each: probes r126 audit/aud_*, audit/n*, fix queue row 422 cs/as_*)")]
def test_folded_pointer_sizes(t : T?) {
    let rows <- [

        ("const int *const cp = 0; int a[cp ? 1 : 2];", "int:32:true:int ptr:0 array:0:2"),
        ("const int *const cp = 0; int a[!cp + 1];", "int:32:true:int ptr:0 array:0:2"),
        ("const int *const cp = 0; int a[(cp && 1) + 3];", "int:32:true:int ptr:0 array:0:3"),
        ("const int *const cp = 0; int a[(cp || 0) + 1];", "int:32:true:int ptr:0 array:0:1"),
        ("const int *const cp = 0; int a[(long)cp + 2];", "int:32:true:int ptr:0 array:0:2"),
        ("const int *const cp = 0; int a[(int)cp + 1]; int b[(char)cp + 1]; int c[(unsigned long)cp + 3];", "int:32:true:int ptr:0 array:0:1 array:0:3"),
        ("const int *const cp = 0; int a[(_Bool)cp + 1];", "int:32:true:int ptr:0 array:0:1"),
        ("int g; int *const cp = &g; int a[cp ? 1 : 2];", "int:32:true:int ptr:0 array:0:1"),
        ("int g; int *const cp = &g; int a[!!cp + 1]; int b[(_Bool)cp + 1]; int c[(0 || cp) + 1];", "int:32:true:int ptr:0 array:0:2"),
        ("int g, h; int *const cp = &g; int *const cq = &h; int a[(cp == cq) + 1]; int b[(cp != cq) + 1]; int c[(cp && cq) + 1];", "int:32:true:int ptr:0 array:0:1 array:0:2"),
        ("int g; int *const cp = &g; int *const cq = &g; int a[(cp == cq) + 1];", "int:32:true:int ptr:0 array:0:2"),
        ("int g; int *const cp = &g; int a[(cp + 1 == cp) + 1]; int b[cp - cp + 1];", "int:32:true:int ptr:0 array:0:1"),
        ("const int n = 3; const int *const cp = &n; int a[*cp];", "int:32:true:int ptr:0 array:0:3"),
        ("const char *const sp = \"ab\"; int a[sp ? 1 : 2]; int b[sp[0]];", "int:8:false:char ptr:0 array:0:3 int:32:true:int array:3:1 array:3:97"),
        ("int f(void) \{ return 0; } int (*const fp)(void) = f; int a[fp ? 1 : 2];", "int:32:true:int func:0::false ptr:1 array:0:1"),
        ("int g; const struct S \{ int *p; } s = \{ &g }; int a[s.p ? 1 : 2]; const struct S z = \{ 0 }; int b[z.p ? 1 : 2];", "int:32:true:int tag:0 ptr:0 array:0:1 array:0:2"),
        ("int g; int *const ps[2] = \{ 0, &g }; int a[ps[1] ? 1 : 2]; int b[ps[0] ? 1 : 2];", "int:32:true:int ptr:0 array:1:2 array:0:1 array:0:2"),
        ("int g; int *const ps[2] = \{ &g }; int a[ps[1] ? 1 : 2];", "int:32:true:int ptr:0 array:1:2 array:0:2"),
        ("const struct S \{ int x; int *p; } s = \{ 1 }; int a[s.p ? 1 : 2];", "tag:0 int:32:true:int ptr:1 array:1:2"),
        ("int *const cp = (void *)0; int *const cq = (int *)0; int a[cp ? 1 : 2]; int b[cq ? 1 : 2];", "int:32:true:int ptr:0 void ptr:2 array:0:2"),
        ("int *const cp = 0; struct T \{ int m[cp ? 1 : 2]; } t;", "int:32:true:int ptr:0 tag:0 array:0:2"),
        ("int *const cp = 0; int f(void) \{ static int a[cp ? 1 : 2]; return sizeof a; }", "int:32:true:int ptr:0 func:0::false array:0:2 int:64:false:unsigned long"),
        ("int g; int a[&g ? 1 : 2]; int b[!&g + 1]; int c[(int *)0 ? 1 : 2];", "int:32:true:int array:0:1 array:0:2"),
        ("const int n = 3, m = 5; const int *const cp = 0; int a[cp ? n : m];", "int:32:true:int ptr:0 array:0:5"),
        ("int g[2]; int *const cp = g; int a[(cp + 1 == &g[1]) + 1]; int b[(cp < cp + 1) + 1]; int c[&g[1] - cp];", "int:32:true:int array:0:2 ptr:0 array:0:1"),
        ("const int k[3] = \{ 4, 5, 6 }; const int *const cp = k; int a[cp[2]]; int b[*(cp + 1)];", "int:32:true:int array:0:3 ptr:0 array:0:6 array:0:5"),
        ("int a[((int *)0 < (int *)0) + 1];", "int:32:true:int array:0:1"),
        ("int *const cp = 0; int *const cq = 0; int a[cq - cp + 1];", "int:32:true:int ptr:0 array:0:1"),
        ("int *const cp = 0; int a[(cp == (void *)0) + 1];", "int:32:true:int ptr:0 array:0:2"),
        ("struct S \{ int x, y; }; static struct S s; int a[(&s.y - &s.x) + 1];", "tag:0 int:32:true:int array:1:2"),
        ("struct S \{ int x, y; }; const struct S s = \{ 1, 7 }; const struct S *const sp = &s; int a[sp->y];", "tag:0 int:32:true:int ptr:0 array:1:7"),
        ("int g[2]; int h; int a[(&g[1] == &h) + 1];", "int:32:true:int array:0:2 array:0:1"),
        ("int g; int a[(&g + 1 == &g + 1) + 1];", "int:32:true:int array:0:2"),
        ("const char *const sp = \"ab\"; int a[sp[2] + 1];", "int:8:false:char ptr:0 array:0:3 int:32:true:int array:3:1"),
        ("int f(void); int a[(f == f) + 1];", "int:32:true:int func:0::false array:0:2"),
        ("int f(void); int a[((char *)(f + 1) == (char *)f + 1) + 1]; int b[((char *)(f - 1) == (char *)f - 1) + 1];", "int:32:true:int func:0::false array:0:2"),
        ("int f(void); int a[(char *)(f + 2) - (char *)f]; int b[(char *)(&f + 2) - (char *)f]; int c[(char *)(2 + f) - (char *)f];", "int:32:true:int func:0::false array:0:2"),
        ("int f(void); int a[(char *)f - (char *)(f - 2) + 1]; int b[(f + 3) - f];", "int:32:true:int func:0::false array:0:3"),
        ("int f(void), g(void); int a[(f + 1 == g) + 2]; int b[(f + 8 == g) + 2]; int c[(f >= f) + 1];", "int:32:true:int func:0::false array:0:2"),
        ("int f(void); int (*fa[3])(void); int a[(char *)(fa + 1) - (char *)fa]; int b[sizeof(int (*)(void))];", "int:32:true:int func:0::false ptr:1 array:2:3 array:0:8"),
        ("char cb[8]; int a[(void *)(cb + 4) - (void *)cb]; int b[(char *)((void *)cb + 3) - cb]; int c[((void *)cb + 1 > (void *)cb) + 1];", "int:8:false:char array:0:8 int:32:true:int array:2:4 array:2:3 array:2:2"),
        ("const union U \{ int a; int b; } u = \{ 3 }; const union U *const up = &u; int a[up->a];", "tag:0 int:32:true:int ptr:0 array:1:3"),
        ("struct P \{ int x, y; }; const struct P ps[2] = \{ \{ 1, 2 }, \{ 3, 4 } }; const struct P *const pp = ps; int a[pp[1].y]; int b[(pp + 1)->x];", "tag:0 int:32:true:int array:0:2 ptr:0 array:1:4 array:1:3"),
    ]
    for (row in rows) {
        t |> equal(types_of(row._0), row._1)
    }

    // queue row 128: a static initializer reading another `const` object (clang folds it, probe: r126 audit/n23_from_const_ptr.c sizeof 4)
    t |> equal(types_of("int g; int *const cp = &g; int *const cq = cp; int a[cq ? 1 : 2];"), "error: t.c:1:44: a static object's initializer whose constancy clang's evaluator decides and the builder cannot is not typed yet")
}

[test(description = "a pointer value GNU's fold does not read in an array size where no variable-length array may stand is clang's error at the declarator's name: an address converted to an integer, an order of two objects, a pointer past its object, a read out of the subobject it steps in or through a cast that reinterprets its pointee, an order past its object, a function's address ordered at an offset other than 0, a read out of its object or of a union's other member, a pointer not `const`, `volatile`, uninitialized, or holding an automatic object's address (clang 22.1.8 refuses each: probes r126 audit/n*, fix queue row 422 cs/as_gt, as_ge1, as_vp_past)")]
def test_unfolded_pointer_sizes(t : T?) {
    // clang refuses each row: its first error, in clang's words at clang's place
    let rows <- [

        ("int g; int *const cp = &g; int a[(int)cp + 1];", "error: t.c:1:32: variable length array declaration not allowed at file scope"),
        ("int g; int *const cp = &g; int a[(long)cp + 2];", "error: t.c:1:32: variable length array declaration not allowed at file scope"),
        ("int g, h; int *const cp = &g; int *const cq = &h; int a[(cp < cq) + 1];", "error: t.c:1:55: variable length array declaration not allowed at file scope"),
        ("int *cp = 0; int a[cp ? 1 : 2];", "error: t.c:1:18: variable length array declaration not allowed at file scope"),
        ("int *const cp; int a[cp ? 1 : 2];", "error: t.c:1:20: variable length array declaration not allowed at file scope"),
        ("int *const volatile cp = 0; int a[cp ? 1 : 2];", "error: t.c:1:33: variable length array declaration not allowed at file scope"),
        ("int f(void) \{ int l; int *const cp = &l; static int a[cp ? 1 : 2]; return sizeof a; }", "error: t.c:1:53: variable length array declaration cannot have 'static' storage duration"),
        ("int g, h; int a[(&g + 1 == &h) + 1];", "error: t.c:1:15: variable length array declaration not allowed at file scope"),
        ("const int n = 3; const int *const cp = &n; int a[cp[1]];", "error: t.c:1:48: variable length array declaration not allowed at file scope"),
        ("const char *const sp = \"ab\"; int a[sp[3] + 1];", "error: t.c:1:34: variable length array declaration not allowed at file scope"),
        ("const union U \{ int a; int b; } u = \{ 3 }; const union U *const up = &u; int a[up->b];", "error: t.c:1:78: variable length array declaration not allowed at file scope"),
        ("int g; int a[(&g + 2 > &g) + 1];", "error: t.c:1:12: variable length array declaration not allowed at file scope"),
        ("int garr[2]; int a[(garr + 3 > garr) + 1];", "error: t.c:1:18: variable length array declaration not allowed at file scope"),
        ("const int gcm[2][2] = \{ \{ 1, 2 }, \{ 3, 4 } }; int a[*(gcm[0] + 2)];", "error: t.c:1:51: variable length array declaration not allowed at file scope"),
        ("const struct \{ int a; int b; } gcs = \{ 5, 6 }; int a[((const int *)&gcs)[1]];", "error: t.c:1:52: variable length array declaration not allowed at file scope"),
        ("const int gcarr[2] = \{ 7, 8 }; int a[*(const int *)(const char *)gcarr];", "error: t.c:1:36: variable length array declaration not allowed at file scope"),
        ("struct \{ int x; int y; } gs; int a[((char *)&gs + 9 > (char *)&gs) + 1];", "error: t.c:1:34: variable length array declaration not allowed at file scope"),
        ("const int gcm[2][2] = \{ \{ 1, 2 }, \{ 3, 4 } }; int a[*(gcm[1] - 1)];", "error: t.c:1:51: variable length array declaration not allowed at file scope"),
        ("int a[*(const unsigned char *)\"abcd\"];", "error: t.c:1:5: variable length array declaration not allowed at file scope"),
        ("int f(void); int a[(f + 1 > f) + 1];", "error: t.c:1:18: variable length array declaration not allowed at file scope"),
        ("int f(void); int a[(f + 1 >= f + 1) + 1];", "error: t.c:1:18: variable length array declaration not allowed at file scope"),
        ("char cb[8]; int a[((void *)cb + 9 > (void *)cb) + 1];", "error: t.c:1:17: variable length array declaration not allowed at file scope"),
    ]
    for (row in rows) {
        t |> equal(types_of(row._0), row._1)
    }
}

[test(description = "a pointer with no object - from null or an integer, through members, indexes and arithmetic - folds in an array size as clang's evaluator folds it: its integer value is the offset, its truth the offset's being nonzero, it equals, orders and subtracts from another such pointer by offset, a difference of no whole elements truncated toward zero, a function or `void` pointee stepping 1 byte; a dereference of one and its equality with, order against or difference from an object's address at a nonzero offset are clang's error (clang 22.1.8 at each row: fix queue row 421)")]
def test_null_based_pointer_sizes(t : T?) {
    let sm = "struct SM \{ int x; int y; };"
    let rows <- [

        ("{sm} int a[(long)&((struct SM *)0)->y + 1];", "tag:0 int:32:true:int array:1:5"),
        ("{sm} int a[(int)&((struct SM *)0)->y + 1];", "tag:0 int:32:true:int array:1:5"),
        ("{sm} int a[(char *)&((struct SM *)0)->y - (char *)0 + 1];", "tag:0 int:32:true:int array:1:5"),
        ("struct I \{ int a; short b; }; struct N \{ char c; struct I in; }; int a[(long)&((struct N *)0)->in.b + 1];", "tag:0 int:32:true:int int:16:true:short tag:1 int:8:false:char array:1:9"),
        ("struct R \{ int h; int a[4]; }; int a[(long)&((struct R *)0)->a[2] + 1];", "tag:0 int:32:true:int array:1:4 array:1:13"),
        ("{sm} int a[(long)&((struct SM *)0)[1].y + 1];", "tag:0 int:32:true:int array:1:13"),
        ("{sm} int a[(long)&((struct SM *)16)->y + 1];", "tag:0 int:32:true:int array:1:21"),
        ("{sm} int a[(int)(long)&((struct SM *)0x100000000)->y + 1];", "tag:0 int:32:true:int array:1:5"),
        ("int a[(long)((int *)0 + 3) + 1]; int b[(long)((int *)8 - 1) + 1];", "int:32:true:int array:0:13 array:0:5"),
        ("{sm} int a[&((struct SM *)0)->y ? 2 : 3]; int b[!&((struct SM *)0)->x + 1]; int c[!&((struct SM *)0)->y + 1];", "tag:0 int:32:true:int array:1:2 array:1:1"),
        ("{sm} int a[(_Bool)&((struct SM *)0)->x + 1]; int b[(&((struct SM *)0)->y && 1) + 1]; int c[(_Bool)&((struct SM *)0)->y + 2];", "tag:0 int:32:true:int array:1:1 array:1:2 array:1:3"),
        ("{sm} int a[((struct SM *)16 == (struct SM *)16) + 1]; int b[(&((struct SM *)0)->y == (int *)4) + 1]; int c[(&((struct SM *)0)->y > (int *)2) + 1];", "tag:0 int:32:true:int array:1:2"),
        ("int g; int a[(&g == (int *)0) + 1];", "int:32:true:int array:0:1"),
        ("{sm} int a[(long)&(*(struct SM *)0).y + 1];", "error: t.c:1:34: variable length array declaration not allowed at file scope"),
        ("int a[(long)&*(int *)8 + 1];", "error: t.c:1:5: variable length array declaration not allowed at file scope"),
        ("int g; int a[(&g == (int *)4) + 1];", "error: t.c:1:12: variable length array declaration not allowed at file scope"),
        ("int g; int a[(&g != (int *)4) + 1];", "error: t.c:1:12: variable length array declaration not allowed at file scope"),
        ("int a[(int *)16 - (int *)8 + 1]; int b[(char *)16 - (char *)8 + 1]; int c[(int *)16 - (int *)0 + 1];", "int:32:true:int array:0:3 array:0:9 array:0:5"),
        ("{sm} int a[(struct SM *)32 - (struct SM *)0 + 1]; int b[&((struct SM *)0)->y - &((struct SM *)0)->x + 1];", "tag:0 int:32:true:int array:1:5 array:1:2"),
        ("int a[(int *)10 - (int *)8 + 1]; int b[(int *)8 - (int *)10 + 2]; int c[(int *)8 - (int *)13 + 4];", "int:32:true:int array:0:1 array:0:2 array:0:3"),
        ("int g[4]; int a[(int *)((char *)g + 6) - g + 1]; int b[(int *)((char *)g + 10) - (int *)((char *)g + 4) + 2];", "int:32:true:int array:0:4 array:0:2 array:0:3"),
        ("int a[((int *)8 < (int *)16) + 1]; int b[((int *)8 < (int *)8) + 2]; int c[((int *)16 <= (int *)8) + 3]; int d[((int *)8 <= (int *)8) + 4];", "int:32:true:int array:0:2 array:0:3 array:0:5"),
        ("int a[((int *)16 > (int *)8) + 1]; int b[((int *)8 > (int *)8) + 2]; int c[((int *)8 >= (int *)16) + 3]; int d[((int *)8 >= (int *)8) + 4];", "int:32:true:int array:0:2 array:0:3 array:0:5"),
        ("int a[((int *)0 < (int *)16) + 1]; int b[((int *)16 == (int *)8) + 2]; int c[((int *)16 != (int *)8) + 3]; int d[((int *)0 == (int *)16) + 4];", "int:32:true:int array:0:2 array:0:4"),
        ("int g; int a[(&g < (int *)16) + 1];", "error: t.c:1:12: variable length array declaration not allowed at file scope"),
        ("int g; int a[&g - (int *)8 + 1];", "error: t.c:1:12: variable length array declaration not allowed at file scope"),
        ("int g; int a[(int *)8 - &g + 1];", "error: t.c:1:12: variable length array declaration not allowed at file scope"),
        ("typedef void (*fp_t)(void); int a[(long)((fp_t)0 + 1) + 1]; int b[(long)((fp_t)16 + 3) + 1]; int c[(fp_t)16 - (fp_t)8 + 1];", "void func:0::false ptr:1 typedef:fp_t:2 int:32:true:int array:4:2 array:4:20 array:4:9"),
        ("typedef void (*fp_t)(void); int a[((fp_t)8 < (fp_t)16) + 1]; int b[((fp_t)8 >= (fp_t)16) + 2]; int c[((fp_t)0 < (fp_t)16) + 3];", "void func:0::false ptr:1 typedef:fp_t:2 int:32:true:int array:4:2 array:4:4"),
        ("int a[(long)((void *)0 + 3) + 1]; int b[(void *)16 - (void *)8 + 1]; int c[((void *)8 < (void *)16) + 2]; int d[((void *)8 > (void *)8) + 4];", "int:32:true:int array:0:4 array:0:9 array:0:3"),
    ]
    for (row in rows) {
        t |> equal(types_of(row._0), row._1)
    }
}

[test(description = "the attribute table: each attribute's verdict at each kind of declaration, the refused ones only where clang attaches them, either spelling; `weak` refused only on a function or static object the unit never defines")]
def test_attribute_verdicts(t : T?) {
    let F = CAttrSite.FUNCTION
    let S = CAttrSite.STATIC_OBJECT
    let A = CAttrSite.AUTOMATIC
    let D = CAttrSite.TYPEDEF
    let U = CAttrSite.UNION
    let O = CAttrSite.OTHER
    let drop = CAttrVerdict.DROP
    let read = CAttrVerdict.READ
    let refuse = CAttrVerdict.REFUSE
    let rows = [
        ("constructor", F, refuse), ("__constructor__", F, refuse), ("constructor", S, drop), ("constructor", A, drop),
        ("constructor", D, drop), ("constructor", O, drop), ("destructor", F, refuse), ("__destructor__", F, refuse),
        ("destructor", S, drop), ("ifunc", F, refuse), ("ifunc", S, drop), ("naked", F, refuse), ("naked", S, drop),
        ("alias", F, refuse), ("alias", S, refuse), ("alias", A, drop), ("weakref", F, refuse), ("weakref", S, refuse),
        ("weakref", A, drop), ("cleanup", A, refuse), ("__cleanup__", A, refuse), ("cleanup", S, drop), ("cleanup", F, drop),
        ("cleanup", O, drop), ("transparent_union", U, refuse), ("transparent_union", D, drop), ("transparent_union", O, drop),
        ("packed", O, read), ("__packed__", U, read), ("aligned", D, read), ("ms_struct", O, read), ("mode", D, read),
        ("vector_size", D, read), ("ext_vector_type", D, read), ("annotate", F, drop), ("enum_extensibility", O, drop),
        ("flag_enum", O, drop), ("format_arg", F, drop), ("gcc_struct", O, drop), ("no_sanitize", F, drop),
        ("noescape", O, drop), ("overloadable", F, drop), ("returns_twice", F, drop), ("tls_model", S, drop),
        ("unavailable", F, drop), ("cold", F, drop), ("noinline", F, drop), ("weak", F, drop), ("section", S, drop),
        ("used", S, drop), ("unknown_word", F, drop), ("__", F, drop)
    ]
    for (row in rows) {
        t |> equal(c_attribute_verdict(row._0, row._1), row._2, "{row._0} at {row._1}")
    }
    t |> equal(c_attribute_verdict("weak", F, false), refuse)
    t |> equal(c_attribute_verdict("__weak__", S, false), refuse)
    t |> equal(c_attribute_verdict("weak", A, false), drop)
    t |> equal(c_attribute_verdict("weak", O, false), drop)
    t |> equal(c_attribute_verdict("weak", F, true), drop)
    t |> equal(c_attribute_verdict("weak", S, true), drop)
}

[test(description = "an attribute the builder refuses is refused at its name, in the specifiers, after a declarator, on a pointer, around a parenthesised declarator, after a definition's declarator, on a union, after a typedef of a union, `weak` on a name the unit never defines, `overloadable` on a name declared again with another type, `aligned` on a variable an alignment operator reads; the same attributes at a site clang ignores them, and in an own header, type")]
def test_attribute_refusals(t : T?) {
    let tail = ", which acts outside the C-IR, is not typed yet"
    t |> equal(types_of("__attribute__((cold, __constructor__)) void f(void);"), "error: t.c:1:22: the attribute '__constructor__'{tail}")
    t |> equal(types_of("__attribute__((naked, constructor)) void f(void);"), "error: t.c:1:16: the attribute 'naked'{tail}")
    t |> equal(types_of("__attribute__((unknown_attribute(constructor), cold)) void f(void);"), "void func:0::false")
    t |> equal(types_of("extern int w(void) __attribute__((weak));"), "error: t.c:1:35: the attribute 'weak'{tail}")
    t |> equal(types_of("extern int v __attribute__((weak));"), "error: t.c:1:29: the attribute 'weak'{tail}")
    t |> equal(types_of("extern int (__attribute__((weak)) w)(void);"), "error: t.c:1:28: the attribute 'weak'{tail}")
    t |> equal(types_of("extern int * __attribute__((weak)) p;"), "error: t.c:1:29: the attribute 'weak'{tail}")
    t |> equal(types_of("int u(void) __attribute__((weak));"), "error: t.c:1:28: the attribute 'weak'{tail}")
    t |> equal(types_of("__attribute__((weak)) extern int x(void);"), "error: t.c:1:16: the attribute 'weak'{tail}")
    t |> equal(types_of("extern int v __attribute__((weak)) = 1;"), "int:32:true:int")
    t |> equal(types_of("int w(void) __attribute__((weak));\nint w(void) \{ return 0; \}\nint v __attribute__((weak));\n"), "int:32:true:int func:0::false")
    t |> equal(types_of("void f(void) __attribute__((destructor));"), "error: t.c:1:29: the attribute 'destructor'{tail}")
    t |> equal(types_of("void * __attribute__((naked)) f(void);"), "error: t.c:1:23: the attribute 'naked'{tail}")
    t |> equal(types_of("int (__attribute__((ifunc(\"r\"))) f)(void);"), "error: t.c:1:21: the attribute 'ifunc'{tail}")
    t |> equal(types_of("void f(void) __attribute__((constructor)) \{\}"), "error: t.c:1:29: the attribute 'constructor'{tail}")
    t |> equal(types_of("union U \{ int a; \} __attribute__((transparent_union));"), "error: t.c:1:35: the attribute 'transparent_union'{tail}")
    t |> equal(types_of("typedef union \{ int a; \} U __attribute__((transparent_union));"), "error: t.c:1:43: the attribute 'transparent_union'{tail}")
    // clang accepts (the undeclared-name form is clang's error, probe: j2d_cleanup_args)
    t |> equal(types_of("void g(int *p); void f(void) \{ int v __attribute__((cleanup(g))) = 1; \}"), "error: t.c:1:53: the attribute 'cleanup'{tail}")
    t |> equal(types_of("int f(int x __attribute__((weakref(\"y\"))));"), "error: t.c:1:28: the attribute 'weakref'{tail}")
    t |> equal(types_of("void f(int *p); int v __attribute__((constructor, naked, cleanup(f), ifunc(\"r\")));"), "void int:32:true:int ptr:1 func:0:2:false")
    t |> equal(types_of("void g(int *p); void f(void) \{ static int v __attribute__((cleanup(g))) = 1; \}"), "void int:32:true:int ptr:1 func:0:2:false func:0::false")
    t |> equal(types_of("struct S \{ int a; \} __attribute__((transparent_union));"), "tag:0 int:32:true:int")
    t |> equal(types_of("__attribute__((overloadable)) int f(int x);\n__attribute__((overloadable)) int f(double x);"), "error: t.c:1:16: the attribute 'overloadable'{tail}")
    t |> equal(types_of("int f(int x) __attribute__((__overloadable__));\n__attribute__((overloadable)) int f(double x);"), "error: t.c:1:29: the attribute '__overloadable__'{tail}")
    t |> equal(types_of("__attribute__((overloadable)) int f(int x);\n__attribute__((overloadable)) int f(int y);"), "int:32:true:int func:0:0:false")
    t |> equal(types_of("__attribute__((overloadable)) int f(int x) \{ return x; \}\n__attribute__((overloadable)) int f(double x);"), "error: t.c:1:16: the attribute 'overloadable'{tail}")
    t |> equal(types_of("__attribute__((overloadable)) int f(int x) __attribute__((__overloadable__));\nint f(double x) __attribute__((overloadable));"), "error: t.c:1:16: the attribute 'overloadable'{tail}")
    let read = " on a variable an alignment operator reads is not typed yet"
    t |> equal(types_of("int g __attribute__((aligned(64))) = 5;\nint h = __alignof__(g);"), "error: t.c:1:5: `g`: the attribute 'aligned'{read}")
    t |> equal(types_of("void f(void) \{ int * __attribute__((__aligned__(16))) p = 0; int s = __alignof__((p)); \}"), "error: t.c:1:55: `p`: the attribute '__aligned__'{read}")
    t |> equal(types_of("struct S \{ int m; \} s;\nint __attribute__((aligned(8))) g;\nint a = __alignof__(s.m);"), "error: t.c:2:33: `g`: the attribute 'aligned'{read}")
    t |> equal(types_of("int __attribute__((aligned(8))) g __attribute__((__aligned__(16)));\nint a = _Alignof(g);"), "error: t.c:1:33: `g`: the attribute 'aligned'{read}")
    t |> equal(types_of("int g __attribute__((aligned(8)));\nint h;\nint a = __alignof__((h));"), "error: t.c:3:9: an alignment of a member, or of an expression in a unit that spells `aligned` or `_Alignas` is not typed yet")
    t |> equal(types_of("int * __attribute__((aligned(16))) p;\nstatic int g __attribute__((aligned(64)));\nint s = sizeof(g);\nint a = __alignof__(int);"), "int:32:true:int ptr:0 int:64:false:unsigned long")
    t |> equal(types_of("# 1 \"/lib/h.h\" 1\nunion W \{ int a; \} __attribute__((transparent_union));\nvoid f(void) __attribute__((constructor));\n# 2 \"t.c\" 2\nunion W w;\n", false, "/lib/"), "tag:0 int:32:true:int")
}

// each row's text is clang's error, at clang's line:col of the one-line unit
def private rejected_as_clang(t : T?; rows : array<tuple<string; string>>) {
    for (row in rows) {
        t |> equal(types_of(row._0), "error: t.c:{row._1}", row._0)
    }
}

// the first error of unit `text` (named `t.c`) as Dumper C raises it, read by `parser`: the parser's, or the builder's
// of the constructs complete before it (`c_ir_unit_error`)
def private first_error(text : string; parser : CParserKind) : string {
    var p : CParser
    c_parser_open_text(p, text, "t.c")
    let u = c_unit_by(p, parser)
    var r = new CIr
    c_ir_open(*r, target_lp64_linux(), "")
    var err = ""
    try {
        err = c_ir_unit_error(*r, p, u, parser)
    } recover {
        err = "panic"
    }
    delete_tu(r.tu)
    unsafe {
        delete r
    }
    return err
}

[test(description = "a parse error right after an attributed null statement: the builder of the constructs before it places that statement at the end that stands for its `;`, reading no token past the end, with either parser - the parser's error stands (clang's statement-attribute errors there are an open item)")]
def test_prefix_attributed_null_statement(t : T?) {
    for (parser in fixed_array(CParserKind.RD, CParserKind.LR)) {
        for (text in fixed_array("int x; void f(void)\{ if (1) __attribute__((unused)) x = 1; \}", "int x; void f(int a)\{ switch (a) \{ case 1: __attribute__((fallthrough)) x = 1; \} \}")) {
            let err = first_error(text, parser)
            t |> success(starts_with(err, "parser: t.c:1:"), "{parser} {text}: {err}")
        }
    }
}

[test(description = "an attribute on a declaration kind clang errors on - fallthrough on any declaration or outside a switch, weak with internal linkage, weakref in a block, no_sanitize, section and tls_model where clang's subjects exclude them - is clang's error at its name, before a refusal")]
def test_attribute_errors_kinds(t : T?) {
    rejected_as_clang(t, [
        // clang refuses, probe: section_local
        ("void f(void) \{ int v __attribute__((section(\"x\"))) = 5; \}", "1:37: 'section' attribute only applies to functions, global variables, Objective-C methods, and Objective-C properties"),
        // clang refuses, probe: j2b_section_member
        ("struct S \{ int a __attribute__((section(\"xs\"))); \};", "1:33: 'section' attribute only applies to functions, global variables, Objective-C methods, and Objective-C properties"),
        // clang refuses, probe: j2b_section_param
        ("int f(int x __attribute__((section(\"xs\"))));", "1:28: 'section' attribute only applies to functions, global variables, Objective-C methods, and Objective-C properties"),
        // clang refuses, probe: j2b_section_param_spec
        ("int f(__attribute__((section(\"xs\"))) int x);", "1:22: 'section' attribute only applies to functions, global variables, Objective-C methods, and Objective-C properties"),
        // clang refuses, probe: j2b_section_member_spec
        ("struct S \{ __attribute__((section(\"xs\"))) int a; \};", "1:27: 'section' attribute only applies to functions, global variables, Objective-C methods, and Objective-C properties"),
        // clang refuses, probe: j2b_section_typedef
        ("typedef int I __attribute__((section(\"xs\")));", "1:30: 'section' attribute only applies to functions, global variables, Objective-C methods, and Objective-C properties"),
        // clang refuses, probe: no_sanitize_local
        ("void f(void) \{ int v __attribute__((no_sanitize(\"address\"))) = 5; \}", "1:37: 'no_sanitize' attribute only applies to functions, Objective-C methods, and global variables"),
        // clang refuses, probe: j2b_no_sanitize_typedef
        ("typedef int I __attribute__((no_sanitize(\"address\")));", "1:30: 'no_sanitize' attribute only applies to functions, Objective-C methods, and global variables"),
        // clang refuses, probe: j2b_no_sanitize_param
        ("int f(int x __attribute__((no_sanitize(\"address\"))));", "1:28: 'no_sanitize' attribute only applies to functions, Objective-C methods, and global variables"),
        // clang refuses, probe: tls_model_nontls
        ("int t __attribute__((tls_model(\"initial-exec\"))) = 4;", "1:22: 'tls_model' attribute only applies to thread-local variables"),
        // clang refuses, probe: j2b_tls_model_bad_nontls
        ("int g __attribute__((tls_model(\"bogus\"))) = 5;", "1:22: 'tls_model' attribute only applies to thread-local variables"),
        // clang refuses, probe: j2b_tls_model_fn
        ("__attribute__((tls_model(\"local-exec\"))) static int f(int x) \{ return x + 1; \}", "1:16: 'tls_model' attribute only applies to thread-local variables"),
        // clang refuses, probe: j2b_tls_model_auto
        ("void f(void) \{ int g __attribute__((tls_model(\"local-exec\"))) = 5; \}", "1:37: 'tls_model' attribute only applies to thread-local variables"),
        // clang refuses, probe: j2b_tls_model_typedef
        ("typedef int I __attribute__((tls_model(\"local-exec\")));", "1:30: 'tls_model' attribute only applies to thread-local variables"),
        // clang refuses, probe: j2b_tls_model_param
        ("int f(int x __attribute__((tls_model(\"local-exec\"))));", "1:28: 'tls_model' attribute only applies to thread-local variables"),
        // clang refuses, probe: weak_def
        ("__attribute__((weak)) static int f(int x) \{ return x + 1; \}", "1:16: weak declaration cannot have internal linkage"),
        // clang refuses, probe: weak_local
        ("void f(void) \{ int v __attribute__((weak)) = 5; \}", "1:37: weak declaration cannot have internal linkage"),
        // clang refuses, probe: j2b_weak_static_var
        ("static int g __attribute__((weak)) = 5;", "1:29: weak declaration cannot have internal linkage"),
        // clang refuses, probe: j2b_weak_static_local
        ("void f(void) \{ static int g __attribute__((weak)) = 5; \}", "1:44: weak declaration cannot have internal linkage"),
        // clang refuses, probe: j2b_weak_static_proto
        ("static int f(int x) __attribute__((weak));", "1:36: weak declaration cannot have internal linkage"),
        // clang refuses, probe: j2b_weak_after_static
        ("static int f(int x);\nint f(int x) __attribute__((weak));", "2:29: weak declaration cannot have internal linkage"),
        // clang refuses, probe: weakref_local
        ("void f(void) \{ int v __attribute__((weakref(\"x\"))) = 5; \}", "1:37: weakref declaration of 'v' must be in a global context"),
        // clang refuses, probe: j2b_weakref_static_local
        ("void f(void) \{ static int g __attribute__((weakref(\"x\"))) = 5; \}", "1:44: weakref declaration of 'g' must be in a global context"),
        // clang refuses, probe: fallthrough_fn
        ("__attribute__((fallthrough)) static int f(int x) \{ return x + 1; \}", "1:16: 'fallthrough' attribute cannot be applied to a declaration"),
        // clang refuses, probe: j2b_fallthrough_var
        ("int g __attribute__((fallthrough)) = 5;", "1:22: 'fallthrough' attribute cannot be applied to a declaration"),
        // clang refuses, probe: j2b_fallthrough_local
        ("void f(void) \{ int g __attribute__((fallthrough)) = 5; \}", "1:37: 'fallthrough' attribute cannot be applied to a declaration"),
        // clang refuses, probe: j2b_fallthrough_typedef
        ("typedef int I __attribute__((fallthrough));", "1:30: 'fallthrough' attribute cannot be applied to a declaration"),
        // clang refuses, probe: j2b_fallthrough_member
        ("struct S \{ int a __attribute__((fallthrough)); \};", "1:33: 'fallthrough' attribute cannot be applied to a declaration"),
        // clang refuses, probe: j2b_fallthrough_tag
        ("struct S \{ int a; \} __attribute__((fallthrough));", "1:36: 'fallthrough' attribute cannot be applied to a declaration"),
        // clang refuses, probe: j2b_fallthrough_param
        ("int f(int x __attribute__((fallthrough)));", "1:28: 'fallthrough' attribute cannot be applied to a declaration"),
        // clang refuses, probe: fallthrough_wrong
        ("void f(void) \{ __attribute__((fallthrough)); \}", "1:31: fallthrough annotation is outside switch statement"),
        // clang refuses, probe: j2b_fallthrough_in_loop
        ("void f(void) \{ for (int i = 0; i < 2; i++) \{ __attribute__((__fallthrough__)); \} \}", "1:61: fallthrough annotation is outside switch statement"),
        // clang refuses, probe: j2b_ctor_fallthrough (clang's error after a refused attribute stands)
        ("static void f(void) __attribute__((constructor, fallthrough));", "1:49: 'fallthrough' attribute cannot be applied to a declaration")
    ])
}

[test(description = "a fallthrough annotation whose next statement in clang's flow is no switch label - another statement, a plain label, a variable's declaration, the end of the switch, of a loop's body or of a statement expression - is clang's error at the annotation")]
def test_attribute_errors_fallthrough_places(t : T?) {
    rejected_as_clang(t, [
        // clang refuses, probe: j2b_fallthrough_end
        ("int f(int r) \{ switch (r) \{ case 0: r = 1; __attribute__((fallthrough)); \} return r; \}", "1:44: fallthrough annotation does not directly precede switch label"),
        // clang refuses, probe: j2b_fallthrough_nolabel
        ("int f(int r) \{ switch (r) \{ case 0: __attribute__((fallthrough)); r = 1; case 1: r += 3; \} return r; \}", "1:37: fallthrough annotation does not directly precede switch label"),
        // clang refuses, probe: j2d_ft_before_label
        ("int f(int r) \{ switch (r) \{ case 0: r = 1; __attribute__((__fallthrough__)); lab: case 1: r += 3; \} return r; \}", "1:44: fallthrough annotation does not directly precede switch label"),
        // clang refuses, probe: j2d_ft_nested_block_end
        ("int f(int r) \{ switch (r) \{ case 0: \{ r = 1; __attribute__((fallthrough)); \} \} return r; \}", "1:46: fallthrough annotation does not directly precede switch label"),
        // clang refuses, probe: j2d_ft_in_if_nolabel
        ("int f(int r) \{ switch (r) \{ case 0: if (r == 0) \{ __attribute__((fallthrough)); \} r = 1; case 1: r += 3; \} return r; \}", "1:51: fallthrough annotation does not directly precede switch label"),
        // clang refuses, probe: j2d_ft_loop_in_switch
        ("int f(int r) \{ switch (r) \{ case 0: while (r < 1) \{ r++; __attribute__((fallthrough)); \} case 1: r += 3; \} return r; \}", "1:58: fallthrough annotation does not directly precede switch label"),
        // clang refuses, probe: j2d_ft_do0
        ("int f(int r) \{ switch (r) \{ case 0: do \{ r = 1; __attribute__((fallthrough)); \} while (0); case 1: r += 3; \} return r; \}", "1:49: fallthrough annotation does not directly precede switch label"),
        // clang refuses, probe: j2d_ft_loop_case
        ("int f(int r) \{ switch (r) \{ case 0: for (;;) \{ case 1: r += 3; if (r > 5) break; __attribute__((fallthrough)); \} \} return r; \}", "1:82: fallthrough annotation does not directly precede switch label"),
        // clang refuses, probe: j2d_ft_two
        ("int f(int r) \{ switch (r) \{ case 0: r = 1; __attribute__((fallthrough)); __attribute__((fallthrough)); case 1: r += 3; \} return r; \}", "1:44: fallthrough annotation does not directly precede switch label"),
        // clang refuses, probe: j2d_ft_then_decl
        ("int f(int r) \{ switch (r) \{ case 0: r = 1; __attribute__((fallthrough)); int z; case 1: r += 3; \} return r; \}", "1:44: fallthrough annotation does not directly precede switch label"),
        // clang refuses, probe: j2d_ft_then_extern
        ("int f(int r) \{ switch (r) \{ case 0: r = 1; __attribute__((fallthrough)); extern int q; case 1: r += 3; \} return r; \}", "1:44: fallthrough annotation does not directly precede switch label"),
        // clang refuses, probe: j2d_ft_then_static_init
        ("int f(int r) \{ switch (r) \{ case 0: r = 1; __attribute__((fallthrough)); static int z = 4; case 1: r += 3; \} return r; \}", "1:44: fallthrough annotation does not directly precede switch label"),
        // clang refuses, probe: j2d_ft_break_end
        ("int f(int r) \{ switch (r) \{ case 0: r = 1; break; __attribute__((fallthrough)); \} return r; \}", "1:51: fallthrough annotation does not directly precede switch label"),
        // clang refuses, probe: j2d_ft_if0
        ("int f(int r) \{ switch (r) \{ case 0: r = 1; if (0) \{ __attribute__((fallthrough)); \} r = 2; case 1: r += 3; \} return r; \}", "1:53: fallthrough annotation does not directly precede switch label"),
        // clang refuses, probe: j2d_ft_goto_after
        ("int f(int r) \{ switch (r) \{ case 0: r = 1; __attribute__((fallthrough)); goto x; case 1: x: r += 3; \} return r; \}", "1:44: fallthrough annotation does not directly precede switch label"),
        // clang refuses, probe: j2d_ft_stmt_expr
        ("int f(int r) \{ switch (r) \{ case 0: (void)(\{ r = 1; __attribute__((fallthrough)); \}); case 1: r += 3; \} return r; \}", "1:53: fallthrough annotation does not directly precede switch label"),
        // clang refuses, probe: j2d_ft_stmt_expr
        ("int f(int r) \{ switch (r) \{ case 0: (\{ r = 1; __attribute__((fallthrough)); \}); case 1: r += 3; \} return r; \}", "1:47: fallthrough annotation does not directly precede switch label"),
        // clang refuses, probe: j2d_ft_in_label_sub (an attribute after a label is the label's)
        ("int f(int r) \{ switch (r) \{ case 0: r = 1; goto l; l: __attribute__((fallthrough)); case 1: r += 3; \} return r; \}", "1:70: 'fallthrough' attribute cannot be applied to a declaration")
    ])
}

[test(description = "`weakref` and `alias` on a function or a static object the unit declares once and never names outside a `sizeof`, `_Alignof` or `typeof` operand give the program nothing to run, so the declaration converts; read, written, called, its address taken, declared again, with no string target, a non-static `weakref`, an `alias` whose target the unit does not define or is an alias, or a definition stay refused at the attribute's name")]
def test_attribute_unread_references(t : T?) {
    let tail = ", which acts outside the C-IR, is not typed yet"
    let main = "\nint main(void) \{ return 0; \}"
    // probes: j2b_weakref_static_var, j2e_wr_sizeof, j2e_wr_typeof, j2e_wr_alignof, j2e_wr_fn_unused, j2e_wr_fn_sizeof, j2e_al_static, j2e_al_extern, j2e_al_fn, j2e_al_static_fn, j2e_al_obj_to_fn
    for (row in [("static int v __attribute__((weakref(\"x\")));", ""), ("static int v __attribute__((weakref(\"x\")));", "int s = sizeof(v);"),
                 ("static int v __attribute__((__weakref__(\"x\")));", "__typeof__(v) y;"), ("static int v __attribute__((weakref(\"x\")));", "int s = _Alignof(v);"),
                 ("static int f(void) __attribute__((weakref(\"g\")));", ""), ("static int f(void) __attribute__((weakref(\"g\")));", "int s = sizeof(f());"),
                 ("int x = 7;\nstatic int v __attribute__((alias(\"x\")));", ""), ("int x = 7;\nextern int v __attribute__((alias(\"x\")));", ""),
                 ("int g(void) \{ return 6; \}\nint f(void) __attribute__((alias(\"g\")));", ""), ("int g(void) \{ return 6; \}\nstatic int f(void) __attribute__((__alias__(\"g\")));", ""),
                 ("int g(void) \{ return 6; \}\nstatic int v __attribute__((alias(\"g\")));", "")]) {
        let have = types_of("{row._0}\n{row._1}{main}")
        t |> equal(find(have, "error"), -1, "{row._0} {row._1}: {have}")
    }
    // probes: j2e_wr_read, j2e_wr_write, j2e_wr_addr, j2e_wr_addr_static, j2e_wr_fn_call, j2e_wr_fn_addr
    for (row in [("int main(void) \{ return v; \}", "1:29"), ("int main(void) \{ v = 9; return 0; \}", "1:29"), ("int main(void) \{ return &v != 0; \}", "1:29"),
                 ("int *p = &v;", "1:29")]) {
        t |> equal(types_of("static int v __attribute__((weakref(\"x\")));\n{row._0}"), "error: t.c:{row._1}: the attribute 'weakref'{tail}", row._0)
    }
    for (row in [("int main(void) \{ return f(); \}", "1:35"), ("int main(void) \{ return f != 0; \}", "1:35")]) {
        t |> equal(types_of("static int f(void) __attribute__((weakref(\"g\")));\n{row._0}"), "error: t.c:{row._1}: the attribute 'weakref'{tail}", row._0)
    }
    // clang refuses, probes: j2e_wr_extern (internal linkage), j2e_wr_init (a definition), j2e_wr_noarg (no alias), j2e_al_tentative and j2e_al_init (a definition),
    // j2e_al_fn_def (a definition); probes: j2e_al_missing and j2e_al_cycle (clang's code generation errors), j2e_al_to_alias
    for (row in [("int v __attribute__((weakref(\"x\")));", "1:22: the attribute 'weakref'"), ("static int v __attribute__((weakref(\"x\"))) = 3;", "1:29: the attribute 'weakref'"),
                 ("static int v __attribute__((weakref));", "1:29: the attribute 'weakref'"), ("int x = 7;\nint v __attribute__((alias(\"x\")));", "2:22: the attribute 'alias'"),
                 ("int x = 7;\nstatic int v __attribute__((alias(\"x\"))) = 3;", "2:29: the attribute 'alias'"), ("int g(void) \{ return 6; \}\n__attribute__((alias(\"g\"))) int f(void) \{ return 1; \}", "2:16: the attribute 'alias'"),
                 ("static int v __attribute__((alias(\"x\")));", "1:29: the attribute 'alias'"), ("int x = 7;\nstatic int v __attribute__((alias(\"v\")));", "2:29: the attribute 'alias'")]) {
        t |> equal(types_of("{row._0}{main}"), "error: t.c:{row._1}{tail}", row._0)
    }
}

[test(description = "a reference anywhere in the unit to a `weakref` or `alias` name refuses it at the attribute's name, run or not: in an uncalled external, inline, weak, used or recursive function, in an initializer nothing reads, behind an alias, in a function a table, a member, a callback or a section's object names; in a unit with no `main`, a declared or a `static` one alike; an `alias` declaring `main` with external linkage, which the C runtime calls")]
def test_attribute_reference_anywhere(t : T?) {
    let tail = ", which acts outside the C-IR, is not typed yet"
    let w = "static int v __attribute__((weakref(\"x\")));\n"
    let m42 = "\nint main(void) \{ return 42; \}"
    let h = "int h(void) \{ return &v != 0; \}\n"
    // probes (a reference no run reaches, refused by the reference rule, see the record's dead-code exception): j2f_wr_inline_declared, j2g_wr_ext_uncalled,
    // j2g_wr_chain_uncalled, j2g_wr_extern_inline, j2g_wr_used, j2g_wr_addr_init, j2g_wr_addr_static_init_unused, j2g_doubt_addr_dead_main, j2g_doubt_alias_uncalled,
    // j2g_doubt_weak_fn, j2g_doubt_recursive_uncalled, j2g_doubt_section_unread, j2g_doubt_section_plain
    for (row in ["inline int h(void) \{ return &v != 0; \}\nint h(void);{m42}", "{h}{m42}", "{h}int g(void) \{ return h(); \}{m42}", "extern inline int h(void) \{ return &v != 0; \}{m42}",
                 "__attribute__((used)) {h}{m42}", "{h}int (*fp)(void) = h;{m42}", "{h}static int (*fp)(void) = h;{m42}",
                 "{h}int main(void) \{ if (0) \{ int (*p)(void) = h; return p(); \} return 42; \}", "{h}int g(void) __attribute__((alias(\"h\")));{m42}",
                 "__attribute__((weak)) {h}{m42}", "int h(int n) \{ return n ? h(n - 1) : (&v != 0); \}{m42}",
                 "{h}__attribute__((section(\"hk\"))) static int (*fp)(void) = h;{m42}", "{h}__attribute__((section(\"hk\"))) static int k = 3;{m42}"]) {
        t |> equal(types_of("{w}{row}"), "error: t.c:1:29: the attribute 'weakref'{tail}", row)
    }
    // probes: j2g_wr_called_main, j2g_doubt_addr_main, j2g_doubt_addr_callee, j2g_doubt_table, j2g_doubt_member, j2g_doubt_member_runtime, j2g_wr_addr_static_init_used,
    // j2g_wr_addr_init_used, j2g_doubt_alias_called (Dumper A refuses at the weakref, the first), j2g_doubt_case_in_while0, j2g_doubt_goto_while0, j2g_doubt_qsort_cb;
    // j2g_wr_no_main, j2g_main_proto, j2g_static_main (no `main`, a declared or a `static` one)
    for (row in ["inline int h(void) \{ return &v != 0; \}\nint h(void);\nint main(void) \{ return h(); \}", "{h}int main(void) \{ int (*p)(void) = h; return p(); \}",
                 "{h}int g(void) \{ return h(); \}\nint main(void) \{ int (*p)(void) = g; return p(); \}", "{h}static int (*tab[])(void) = \{ h \};\nint main(void) \{ return tab[0](); \}",
                 "{h}struct ops \{ int (*f)(void); \};\nstatic struct ops o = \{ h \};\nint main(void) \{ return o.f(); \}",
                 "{h}struct ops \{ int (*f)(void); \};\nint main(void) \{ struct ops o; o.f = h; return o.f(); \}", "{h}static int (*fp)(void) = h;\nint main(void) \{ return fp(); \}",
                 "{h}int (*fp)(void) = h;\nint main(void) \{ return fp(); \}", "{h}int g(void) __attribute__((alias(\"h\")));\nint main(void) \{ return g(); \}",
                 "int main(int argc, char **argv) \{ int r = 0; switch (argc) \{ while (0) \{ case 1: r = &v != 0; \} \} return r; \}",
                 "int main(void) \{ int r = 0; goto in; while (0) \{ in: r = &v != 0; \} return r; \}",
                 "int cmp(const void *a, const void *b) \{ return (&v != 0) + (a != b); \}\nvoid qsort(void *, unsigned long, unsigned long, int (*)(const void *, const void *));\nint main(void) \{ int a[2] = \{ 2, 1 \}; qsort(a, 2, sizeof(int), cmp); return a[0]; \}",
                 h, "{h}int main(void);", "{h}static int main(void) \{ return 42; \}"]) {
        t |> equal(types_of("{w}{row}"), "error: t.c:1:29: the attribute 'weakref'{tail}", row)
    }
    // `main` an `alias` declares with external linkage is the name the C runtime calls (probes: j2h_s3_alias_main, j2h_s3_alias_main_ext); another external alias
    // name nothing in the unit names converts (j2h_s3_static_alias_ext)
    for (target in ["static int real_main(void)", "int real_main(void)"]) {
        t |> equal(types_of("{target} \{ return 42; \}\nint main(void) __attribute__((alias(\"real_main\")));"), "error: t.c:2:31: the attribute 'alias'{tail}", target)
    }
    // the bounds `__start_<section>` and `__stop_<section>` the linker defines, which the converted program has no value of (probes: j2h_start_scalar, j2g_doubt_section)
    for (row in [("extern int __start_hk;\nint main(void) \{ return __start_hk; \}", "2:25: the section bound '__start_hk'"),
                 ("extern char __start_hk[], __stop_hk[];\nint main(void) \{ return (int)(__stop_hk - __start_hk); \}", "2:31: the section bound '__stop_hk'")]) {
        t |> equal(types_of(row._0), "error: t.c:{row._1}, which the linker defines, is not typed yet", row._0)
    }
    let own = types_of("int __start_hk = 3;\nint main(void) \{ return __start_hk; \}")
    t |> equal(find(own, "error"), -1, own)
    let api = types_of("static int impl(void) \{ return 7; \}\nint api(void) __attribute__((alias(\"impl\")));{m42}")
    t |> equal(find(api, "error"), -1, api)
}

[test(description = "a section the C runtime calls through at startup or exit - `.init_array`, `.fini_array`, `.preinit_array`, `.ctors`, `.dtors`, `.init`, `.fini`, a `.`-suffixed one on the linux target, the `.CRT$X` ones on the msvc target - on a function or a variable of static storage clang emits loses its call in the converted program, so the `section` is refused at its name: at once for an external, a `used` or a block's one, for a file-scope static once the unit names it; another section name is dropped")]
def test_attribute_startup_sections(t : T?) {
    let tail = ", which acts outside the C-IR, is not typed yet"
    let fn = "static void k(void) \{ \}\n"
    let m42 = "\nint main(void) \{ return 42; \}"
    // probes: j2g_doubt_init_array_noweak, j2h_sec_init_array_used, j2h_sec_init_array_prio, j2h_sec_fini_array, j2h_sec_preinit_array, j2h_sec_ctors, j2h_sec_dtors,
    // j2h_sec_init_array_block, j2h_sec_init_fn; j2g_doubt_init_array, j2g_doubt_init_array_ext, j2g_doubt_fini_array, j2g_doubt_ctors, j2g_doubt_init_array_block
    // both refusals of a unit stand at its end, the first in the source reported: the last row's `weakref`, where Dumper A refuses it (probe: j2g_doubt_init_array, Dumper A 3:29)
    for (row in [("{fn}__attribute__((used, section(\".init_array\"))) static void (*fp)(void) = k;", "2:22: the attribute 'section'"),
                 ("{fn}__attribute__((used, section(\".fini_array\"))) static void (*fp)(void) = k;", "2:22: the attribute 'section'"),
                 ("{fn}__attribute__((section(\".preinit_array\"))) void (*fp)(void) = k;", "2:16: the attribute 'section'"),
                 ("{fn}static void (*fp)(void) __attribute__((used, section(\".ctors\"))) = k;", "2:46: the attribute 'section'"),
                 ("{fn}__attribute__((section(\".dtors\"), used)) static void (*fp)(void) = k;", "2:16: the attribute 'section'"),
                 ("{fn}__attribute__((used, section(\".init_array.00101\"))) static void (*fp)(void) = k;", "2:22: the attribute 'section'"),
                 ("{fn}__attribute__((used, section(\".ini\" \"t_array\"))) static void (*fp)(void) = k;", "2:22: the attribute 'section'"),
                 ("__attribute__((section(\".init\"))) void k(void) \{ \}", "1:16: the attribute 'section'"),
                 ("void k(void) __attribute__((section(\".fini\")));\nvoid k(void) \{ \}", "1:29: the attribute 'section'"),
                 ("{fn}int f(void) \{ __attribute__((section(\".init_array\"))) static void (*fp)(void) = k; return 0; \}", "2:30: the attribute 'section'"),
                 ("{fn}__attribute__((used, section(\".ctors.65535\"))) static void (*fp)(void) = k;", "2:22: the attribute 'section'"),
                 ("{fn}__attribute__((section(\".init_array\"))) static void (*fp)(void) = k;\nint g(void) \{ return fp != 0; \}", "2:16: the attribute 'section'"),
                 ("static int v __attribute__((weakref(\"x\")));\nstatic void h(void) \{ (void)(&v != 0); \}\n__attribute__((used, section(\".init_array\"))) static void (*fp)(void) = h;", "1:29: the attribute 'weakref'")]) {
        t |> equal(types_of("{row._0}{m42}"), "error: t.c:{row._1}{tail}", row._0)
    }
    // probe: j2j_sec_ctors_prio (native 7|42) above; msvc's CRT calls its `.CRT$X?` sections, linux runs none (probe: j2j_sec_crt_xcu, native 42)
    t |> equal(types_of("{fn}__attribute__((used, section(\".CRT$XCU\"))) static void (*fp)(void) = k;{m42}", true), "error: t.c:2:22: the attribute 'section'{tail}")
    t |> equal(find(types_of("{fn}__attribute__((used, section(\".CRT$XCU\"))) static void (*fp)(void) = k;{m42}"), "error"), -1)
    // msvc's CRT runs no ELF table: the ELF names are plain sections on the msvc target
    t |> equal(find(types_of("{fn}__attribute__((used, section(\".init_array\"))) static void (*fp)(void) = k;{m42}", true), "error"), -1)
    t |> equal(find(types_of("{fn}__attribute__((used, section(\".CRT$ABC\"))) static void (*fp)(void) = k;{m42}", true), "error"), -1)
    // a file-scope static nothing names and no `used` marks clang does not emit, so no startup call is lost (probe: j2h_sec_init_array)
    for (row in ["{fn}__attribute__((section(\".init_array\"))) static void (*fp)(void) = k;", "{fn}__attribute__((section(\".ctors\"))) static void (*fp)(void) = k;",
                 "__attribute__((section(\".init\"))) static void k(void) \{ \}"]) {
        let have = types_of("{row}{m42}")
        t |> equal(find(have, "error"), -1, "{row}: {have}")
    }
    // probes: j2g_doubt_section_plain, j2h_sec_data_plain, j2h_sec_named
    for (row in ["int g __attribute__((section(\".data.foo\"))) = 3;", "int g __attribute__((section(\"mysec\"))) = 3;", "__attribute__((section(\".text.k\"))) void k(void) \{ \}",
                 "int g __attribute__((section(\".initx\"))) = 3;", "int g __attribute__((section(\".init_arrayx\"))) = 3;"]) {
        let have = types_of("{row}{m42}")
        t |> equal(find(have, "error"), -1, "{row}: {have}")
    }
}

[test(description = "an object its `aligned` - its own, an `aligned` typedef's, the larger - places past what das places it at - a static object past 16, an automatic one or a parameter, an old-style one too, past its type's alignment - is refused once the unit takes its address: under `&`, of a member or an element, or any reference to an array, which decays; at its name, a parameter's at its own attribute, naming fix queue row 295. An object of external linkage counts as one whose address another unit takes. A static object aligned 8 or 16 whose address the unit takes, an object of internal or no linkage whose address the unit never takes, a natural alignment, a `sizeof` operand, a shadowing local and a struct copy convert")]
def test_attribute_aligned_objects(t : T?) {
    let tail = " (fix queue row 295) is not typed yet"
    let static_at = "a static object is placed at"
    let automatic_at = "an automatic object of its type is placed at"
    let m = "\nint main(void) \{ return 0; \}"
    // probes: j2i_p30_aligned_global_addr, j2i_q17_aligned_global_arr, j2i_al_arr_index, j2i_al_member_addr, j2i_al_ptr_escape, j2i_q18_aligned_static_local_lowbits,
    // j2i_al_auto_addr, j2i_p15_aligned_local_addr, j2i_al_typedef_addr, j2i_al_param_addr (native 0 for each address; main and the old head convert another value)
    for (row in [("int big __attribute__((aligned(4096))) = 5;\nint *p = &big;", "1:5: `big`: an alignment of 4096 past the 16 {static_at}"),
                 ("long arr[2] __attribute__((aligned(64))) = \{ 1, 2 \};\nlong f(void) \{ return arr[1]; \}", "1:6: `arr`: an alignment of 64 past the 16 {static_at}"),
                 ("struct P \{ int a, b; \};\nstruct P s __attribute__((aligned(256)));\nint *f(void) \{ return &s.b; \}", "2:10: `s`: an alignment of 256 past the 16 {static_at}"),
                 ("struct P \{ int a[2]; \};\nstruct P s __attribute__((aligned(256)));\nint f(void) \{ return s.a[1]; \}", "2:10: `s`: an alignment of 256 past the 16 {static_at}"),
                 ("int f(void) \{ int x __attribute__((aligned(64))) = 3; int *p = &x; return *p; \}", "1:19: `x`: an alignment of 64 past the 4 {automatic_at}"),
                 ("int f(void) \{ static char sb __attribute__((aligned(256))); return (int)(long)&sb; \}", "1:27: `sb`: an alignment of 256 past the 16 {static_at}"),
                 ("int f(void) \{ char buf[3] __attribute__((aligned(64))) = \{ 1, 2, 3 \}; return buf[2]; \}", "1:20: `buf`: an alignment of 64 past the 1 {automatic_at}"),
                 ("typedef int ai __attribute__((aligned(64)));\nai x;\nint *p = &x;", "2:4: `x`: an alignment of 64 past the 16 {static_at}"),
                 ("int f(char c, int p __attribute__((aligned(64)))) \{ return (int)(long)&p + c; \}", "1:36: `p`: an alignment of 64 past the 4 {automatic_at}"),
                 // probes: j2j_al_kr_param_addr, j2j_al_kr_param_two (an old-style parameter; native 3 and 7, the old head 55 for the second)
                 ("int f(a) int a __attribute__((aligned(64))); \{ return (int)(long)&a + a; \}", "1:31: `a`: an alignment of 64 past the 4 {automatic_at}"),
                 ("int f(a, b) int a; int b __attribute__((aligned(128))); \{ int *p = &b; return (int)(long)p + a + b; \}", "1:41: `b`: an alignment of 128 past the 4 {automatic_at}"),
                 // row292 fixture typedef_over and own_over (native 0 for each address, Dumper A at the base printed another value past 16)
                 ("typedef struct \{ char c[32]; \} T32 __attribute__((aligned(32)));\nT32 v;\nT32 *w = &v;", "2:5: `v`: an alignment of 32 past the 16 {static_at}"),
                 ("int f(void) \{ static int s __attribute__((aligned(32))); return (int)(long)&s; \}", "1:26: `s`: an alignment of 32 past the 16 {static_at}"),
                 ("typedef struct \{ char c[8]; \} T8 __attribute__((aligned(8)));\nint f(void) \{ T8 v; T8 *w = &v; return w->c[0]; \}", "2:18: `v`: an alignment of 8 past the 1 {automatic_at}"),
                 ("typedef int I16 __attribute__((aligned(16)));\nint f(I16 v) \{ return (int)(long)&v; \}", "2:11: `v`: an alignment of 16 past the 4 {automatic_at}"),
                 // audit probe p/mtu (native 0 0, Dumper C at 1f78674f 0 32 / 32 0): another unit may take the address of an object of external linkage
                 ("int big __attribute__((aligned(64))) = 5;\nint f(void) \{ return big; \}", "1:5: `big`: an alignment of 64 past the 16 {static_at}"),
                 ("typedef int ai __attribute__((aligned(64)));\nai x;\nint f(void) \{ return x + 1; \}", "2:4: `x`: an alignment of 64 past the 16 {static_at}")]) {
        t |> equal(types_of("{row._0}{m}"), "error: t.c:{row._1}{tail}", row._0)
    }
    // row292 fixture aligned_objects and gcc_torture 20050215-1 (native 0 for each address, as the converted program prints on four tiers)
    for (row in ["typedef struct \{ char c[8]; \} V __attribute__((aligned(8)));\nV v;\nV *w = &v;",
                 "typedef int ai __attribute__((aligned(16)));\nai x;\nint *p = &x;",
                 "int g __attribute__((aligned(16)));\nint *p = &g;",
                 "char g[3] __attribute__((aligned(8), aligned(16)));\nchar *p = g;",
                 "typedef struct \{ char c[8]; \} V __attribute__((aligned(8)));\ntypedef V VA[2];\nVA x;\nV *p = x;",
                 "int f(void) \{ static int s __attribute__((aligned(16))); return (int)(long)&s; \}",
                 "_Thread_local int t __attribute__((aligned(16)));\nint *f(void) \{ return &t; \}"]) {
        let got = types_of("{row}{m}")
        t |> equal(find(got, "error"), -1, "{row}: {got}")
    }
    // probes: j2i_al_global_noaddr, j2i_al_auto_noaddr, j2i_al_block_static_noaddr, j2i_al_struct_copy, j2i_al_natural, j2i_al_sizeof_addr, j2i_al_shadow,
    // j2i_al_typedef_noaddr, j2i_al_param_noaddr, j2i_al_arr_sizeof: converted output = native
    for (row in ["static int big __attribute__((aligned(4096))) = 5;\nint f(void) \{ big += 2; return big; \}",
                 "int f(void) \{ int x __attribute__((aligned(64))) = 3; x *= 5; return x; \}",
                 "int f(void) \{ static char sb __attribute__((aligned(256))) = 4; return ++sb; \}",
                 "struct P \{ int a, b; \};\nstatic struct P s __attribute__((aligned(256)));\nint f(void) \{ struct P t = s; return t.a; \}",
                 "int four __attribute__((aligned(4))) = 3;\nint one __attribute__((aligned(1))) = 4;\nint *p = &four, *q = &one;",
                 "static int x __attribute__((aligned(64))) = 3;\nunsigned long f(void) \{ return sizeof(&x); \}",
                 "static int arr[4] __attribute__((aligned(64)));\nunsigned long f(void) \{ return sizeof arr / sizeof arr[0]; \}",
                 "static int x __attribute__((aligned(64))) = 3;\nint f(void) \{ int x = 4; int *p = &x; return *p; \}",
                 "typedef int ai __attribute__((aligned(64)));\nstatic ai x;\nint f(void) \{ return x + 1; \}",
                 "int f(char c, int p __attribute__((aligned(64)))) \{ return c + p * 3; \}",
                 // probes: j2j_al_kr_param_value, j2j_al_kr_param_natural
                 "int f(a) int a __attribute__((aligned(64))); \{ return a + 1; \}", "int f(a) int a __attribute__((aligned(4))); \{ return (int)(long)&a + a; \}"]) {
        let got = types_of("{row}{m}")
        t |> equal(find(got, "error"), -1, "{row}: {got}")
    }
}

[test(description = "a `#pragma clang section` placing a function definition or an object of static storage in a section the C runtime calls through is refused at the name as the `section` attribute is: an object's kind picks the pragma's section - `bss` for a zero one, `data` for another, `rodata` or `relro` for a `const` one by its relocation - per kind the first tentative or real definition's pragma up to the real definition counts, an `extern` declaration's or a later tentative's not reaching it, and the kind is the definition's; a reset, a plain name, an explicit `section`, a prototype, another kind's section, an unnamed static and linux's `.CRT$` names convert")]
def test_attribute_pragma_sections(t : T?) {
    let tail = "` gives it, which acts outside the C-IR, is not typed yet"
    let k = "static void k(void) \{ \}\n"
    let m42 = "\nint main(void) \{ return 42; \}"
    // probes: j2i_p24_section_pragma_clang, j2i_r02_pragma_section_fini, j2i_r03_pragma_section_text_init, j2i_pr_bss_zero, j2i_pr_static_ref, j2i_pr_block_static,
    // j2i_pr_const_relro (native runs the function or crashes; main converts without it)
    for (row in [("{k}#pragma clang section data=\".init_array\"\nvoid (*fp)(void) = k;\n#pragma clang section data=\"\"{m42}", "3:8: `fp`: the section '.init_array"),
                 ("{k}#pragma clang section data=\".fini_array\"\nvoid (*fp)(void) = k;{m42}", "3:8: `fp`: the section '.fini_array"),
                 ("#pragma clang section text=\".init\"\nvoid hook(void) \{ \}\n#pragma clang section text=\"\"{m42}", "2:6: `hook`: the section '.init"),
                 ("#pragma clang section bss=\".init_array\"\nvoid (*fp)(void);{m42}", "2:8: `fp`: the section '.init_array"),
                 ("{k}#pragma clang section data=\".init_array\"\nstatic void (*fp)(void) = k;\n#pragma clang section data=\"\"\nint main(void) \{ return fp != 0; \}", "3:15: `fp`: the section '.init_array"),
                 ("{k}#pragma clang section data=\".init_array\"\nint main(void) \{ static void (*fp)(void) = k; return fp != 0; \}", "3:32: `fp`: the section '.init_array"),
                 ("{k}#pragma clang section relro=\".init_array\"\nvoid (*const fp)(void) = k;{m42}", "3:14: `fp`: the section '.init_array"),
                 // probes: j2j_pr_tentative_then_def, j2j_pr_static_tentative_then_def, j2j_pr_extern_def_under, j2j_pr_text_def_then_proto (native runs it or crashes)
                 ("{k}#pragma clang section data=\".init_array\"\nvoid (*fp)(void);\n#pragma clang section data=\"\"\nvoid (*fp)(void) = k;{m42}", "3:8: `fp`: the section '.init_array"),
                 ("{k}#pragma clang section data=\".init_array\"\nstatic void (*fp)(void);\n#pragma clang section data=\"\"\nstatic void (*fp)(void) = k;\nint main(void) \{ return fp != 0; \}", "3:15: `fp`: the section '.init_array"),
                 ("{k}extern void (*fp)(void);\n#pragma clang section data=\".init_array\"\nvoid (*fp)(void) = k;\n#pragma clang section data=\"\"{m42}", "4:8: `fp`: the section '.init_array"),
                 ("#pragma clang section text=\".init\"\nvoid hook(void) \{ \}\n#pragma clang section text=\"\"\nvoid hook(void);{m42}", "2:6: `hook`: the section '.init")]) {
        t |> equal(types_of(row._0), "error: t.c:{row._1}' a `#pragma clang section{tail}", row._0)
    }
    // probes: j2j_pr_preinit_array, j2j_pr_ctors, j2j_pr_dtors, j2j_pr_ctors_prio, j2j_pr_init_array_prio, j2j_pr_text_fini (native runs it or crashes); msvc's `.CRT$XCU`
    for (sec in [".preinit_array", ".ctors", ".dtors", ".ctors.65535", ".init_array.101"]) {
        t |> equal(types_of("{k}#pragma clang section data=\"{sec}\"\nvoid (*fp)(void) = k;{m42}"), "error: t.c:3:8: `fp`: the section '{sec}' a `#pragma clang section{tail}", sec)
    }
    // probe: j2j_pr_def_under_then_tentative (native 7|42): a tentative after the definition changes neither its section nor its kind
    t |> equal(types_of("{k}#pragma clang section data=\".init_array\"\nvoid (*fp)(void) = k;\n#pragma clang section data=\"\"\nvoid (*fp)(void);{m42}"), "error: t.c:3:8: `fp`: the section '.init_array' a `#pragma clang section{tail}")
    t |> equal(types_of("#pragma clang section text=\".fini\"\nvoid hook(void) \{ \}{m42}"), "error: t.c:2:6: `hook`: the section '.fini' a `#pragma clang section{tail}")
    t |> equal(types_of("{k}#pragma clang section data=\".CRT$XCU\"\nvoid (*fp)(void) = k;{m42}", true), "error: t.c:3:8: `fp`: the section '.CRT$XCU' a `#pragma clang section{tail}")
    t |> equal(find(types_of("{k}#pragma clang section data=\".init_array\"\nvoid (*fp)(void) = k;{m42}", true), "error"), -1)
    // probes: j2i_pr_bss_data_obj, j2i_pr_reset, j2i_pr_text_proto_only, j2i_pr_static_unref, j2i_pr_attr_overrides, j2i_pr_plain, j2i_pr_const_rodata_only,
    // j2i_pr_extern_then_def (clang leaves the definition in .data): converted output = native
    for (row in ["{k}#pragma clang section bss=\".init_array\"\nvoid (*fp)(void) = k;{m42}", "{k}#pragma clang section data=\".init_array\"\n#pragma clang section data=\"\"\nvoid (*fp)(void) = k;{m42}",
                 "#pragma clang section text=\".init\"\nvoid hook(void);\n#pragma clang section text=\"\"\nvoid hook(void) \{ \}{m42}", "{k}#pragma clang section data=\".init_array\"\nstatic void (*fp)(void) = k;{m42}",
                 "{k}#pragma clang section data=\".init_array\"\n__attribute__((section(\"hk\"))) void (*fp)(void) = k;{m42}",
                 "#pragma clang section data=\".mydata\" bss=\".mybss\" text=\".mytext\"\nint g = 40;\nint z;\nint add(int a) \{ return a + g + z; \}{m42}",
                 "{k}#pragma clang section rodata=\".init_array\"\nvoid (*const fp)(void) = k;{m42}",
                 "{k}#pragma clang section data=\".init_array\"\nextern void (*fp)(void);\n#pragma clang section data=\"\"\nvoid (*fp)(void) = k;{m42}",
                 // probes: j2j_pr_tentative_bss_then_def (the definition's kind is data), j2j_pr_first_kind_wins, j2j_pr_def_then_tentative, j2j_pr_crt_xcu (linux runs no `.CRT$`)
                 "{k}#pragma clang section data=\".CRT$XCU\"\nvoid (*fp)(void) = k;{m42}",
                 // probes: j2j_pr_zero_def_then_tentative_bss, j2j_pr_after_def
                 "void (*fp)(void) = 0;\n#pragma clang section bss=\".init_array\"\nvoid (*fp)(void);\n#pragma clang section bss=\"\"{m42}", "{k}void (*fp)(void) = k;\n#pragma clang section data=\".init_array\"{m42}",
                 "{k}#pragma clang section bss=\".init_array\"\nvoid (*fp)(void);\n#pragma clang section bss=\"\"\nvoid (*fp)(void) = k;{m42}",
                 "{k}#pragma clang section data=\".data.mine\"\nvoid (*fp)(void);\n#pragma clang section data=\".init_array\"\nvoid (*fp)(void) = k;\n#pragma clang section data=\"\"{m42}",
                 "{k}void (*fp)(void) = k;\n#pragma clang section data=\".init_array\"\nvoid (*fp)(void);\n#pragma clang section data=\"\"{m42}"]) {
        let got = types_of(row)
        t |> equal(find(got, "error"), -1, "{row}: {got}")
    }
}

[test(description = "an attribute on any declaration of a file-scope name before its definition is the name's: `used` on another declaration makes a static in a startup section emitted, the latest declaration's `section` is the one clang emits it in, `constructor` and `aligned` on an earlier declaration act; one after the definition clang drops, warning that it must precede it or that its section does not match, so it converts, a kind the definition has as well - `destructor`, `unavailable`, `weak`, `used`, `constructor`, `section`, `aligned` alike; `main` as an `alias` of an `alias` is refused at the chain's first")]
def test_attribute_redeclarations_merged(t : T?) {
    let tail = ", which acts outside the C-IR, is not typed yet"
    let k = "static void k(void) \{ \}\n"
    let m42 = "\nint main(void) \{ return 42; \}"
    // probes: j2i_r04_used_on_earlier_decl, j2i_r06_fn_used_proto, j2i_m_used_later_decl, j2i_m_section_later_startup, j2i_r07_used_tentative_then_def,
    // j2i_d_section_after_tentative, j2i_m_ctor_later_decl, j2i_d_dtor_before_def, j2i_p10_alias_alias_main, j2i_f6_alias_chain_ext
    for (row in [("{k}static void (*fp)(void) __attribute__((used));\n__attribute__((section(\".init_array\"))) static void (*fp)(void) = k;{m42}", "3:16: the attribute 'section'"),
                 ("static void k(void) __attribute__((used));\n__attribute__((section(\".init\"))) static void k(void) \{ \}{m42}", "2:16: the attribute 'section'"),
                 ("{k}static void (*fp)(void) __attribute__((section(\".init_array\")));\nstatic void (*fp)(void) __attribute__((used));\nstatic void (*fp)(void) = k;{m42}", "2:40: the attribute 'section'"),
                 ("{k}void (*gp)(void) __attribute__((section(\".data.y\")));\nvoid (*gp)(void) __attribute__((section(\".init_array\"))) = k;{m42}", "3:33: the attribute 'section'"),
                 ("{k}void (*fp)(void);\nvoid (*fp)(void) __attribute__((section(\".init_array\")));\nvoid (*fp)(void) = k;{m42}", "3:33: the attribute 'section'"),
                 ("static void init(void);\nstatic void init(void) __attribute__((constructor));\nstatic void init(void) \{ \}{m42}", "2:39: the attribute 'constructor'"),
                 ("static void d(void) __attribute__((destructor));\nstatic void d(void) \{ \}{m42}", "1:36: the attribute 'destructor'"),
                 ("int real_main(void) \{ return 42; \}\nint mid(void) __attribute__((alias(\"real_main\")));\nint main(void) __attribute__((alias(\"mid\")));", "2:30: the attribute 'alias'"),
                 ("int real_main(void) \{ return 42; \}\nint mid(void) __attribute__((alias(\"real_main\")));\nint top(void) __attribute__((alias(\"mid\")));\nint main(void) __attribute__((alias(\"top\")));", "2:30: the attribute 'alias'")]) {
        t |> equal(types_of(row._0), "error: t.c:{row._1}{tail}", row._0)
    }
    // probes: j2i_m_aligned_extern_first, j2i_m_aligned_tentative_first: an earlier declaration's `aligned` is the object's
    let aligned = ": an alignment of 4096 past the 16 a static object is placed at (fix queue row 295) is not typed yet"
    t |> equal(types_of("extern int big;\nint *p = &big;\nint big __attribute__((aligned(4096))) = 5;{m42}"), "error: t.c:3:5: `big`{aligned}")
    t |> equal(types_of("int big __attribute__((aligned(4096)));\nint big = 5;\nint *p = &big;{m42}"), "error: t.c:1:5: `big`{aligned}")
    // probes: j2i_q11_dtor_after_def, j2i_d_after_def_all, j2i_d_aligned_after_def, j2i_d_used_after_def_static, j2i_r05_section_on_later_decl, j2i_m_section_later_plain,
    // j2i_f6_alias_mid_unused: converted output = native
    for (row in ["static void d(void) \{ \}\nstatic void d(void) __attribute__((destructor));{m42}",
                 "int f(void) \{ return 42; \}\nint f(void) __attribute__((unavailable));\nint g(void) \{ return 1; \}\nint g(void) __attribute__((weak, used, constructor, section(\".init_array\"), deprecated));\nint main(void) \{ return f() + g(); \}",
                 "int big = 5;\nint big __attribute__((aligned(4096)));\nint *p = &big;{m42}",
                 "{k}__attribute__((section(\".init_array\"))) static void (*fp)(void) = k;\nstatic void (*fp)(void) __attribute__((used));{m42}",
                 "{k}__attribute__((used)) static void (*fp)(void) = k;\nstatic void (*fp)(void) __attribute__((section(\".init_array\")));{m42}",
                 "{k}void (*fp)(void) __attribute__((section(\".init_array\")));\nvoid (*fp)(void) __attribute__((section(\".data.x\"))) = k;{m42}",
                 "int real_main(void) \{ return 0; \}\nint mid(void) __attribute__((alias(\"real_main\")));{m42}",
                 // probes: j2j_d_aligned_natural_def_then_more (clang -S keeps 4), j2j_d_section_def_then_startup, j2j_d_used_def_then_section (native 42): a kind the definition has too
                 "int big __attribute__((aligned(4))) = 5;\nint big __attribute__((aligned(4096)));\nint *p = &big;{m42}",
                 "{k}__attribute__((section(\".data.x\"))) void (*fp)(void) = k;\nextern void (*fp)(void) __attribute__((section(\".init_array\")));{m42}",
                 "{k}__attribute__((used, section(\".data.x\"))) static void (*fp)(void) = k;\nstatic void (*fp)(void) __attribute__((section(\".init_array\")));{m42}"]) {
        let got = types_of(row)
        t |> equal(find(got, "error"), -1, "{row}: {got}")
    }
}

[test(description = "a reference to a `weakref` or `alias` name no run reaches is a reference all the same, so the attribute is refused at its name: in an arm or operand a constant condition skips, after a `return` or `break`, in a `case` a constant switch skips, under a label no `goto` names, in a static function or object nothing names; char, unsigned and enumerator conditions alike")]
def test_attribute_reference_dead_code(t : T?) {
    let w = "static int v __attribute__((weakref(\"x\")));\n"
    let tail = "error: t.c:1:29: the attribute 'weakref', which acts outside the C-IR, is not typed yet"
    // probes (the record's dead-code exception): j2e_wr_dead_read, j2f_wr_dead_ifelse, j2f_wr_dead_while, j2f_wr_dead_for0, j2f_wr_dead_and, j2f_wr_dead_or, j2f_wr_dead_cond,
    // j2f_wr_dead_return, j2f_wr_dead_break, j2f_wr_dead_switch, j2f_wr_dead_sizeof_cond, j2f_wr_dead_do0, j2f_wr_dead_ifdecl, j2f_wr_dead_label, j2f_wr_dead_goto_label,
    // j2f_wr_dead_after_block; reached ones (S2): j2h_s2_char_switch, j2h_s2_char_eq, j2h_s2_enum_on
    for (row in ["if (0) return v;", "if (1) \{ \} else return v;", "while (0) v = 1;", "for (; 0; ) v = 1;", "if (0 && v) return 1;", "if (1 || v) return 0;", "return 0 ? v : 0;",
                 "return 0; v = 1;", "for (;;) \{ break; v = 1; \}", "switch (1) \{ case 0: v = 1; break; default: break; \}", "switch (1) \{ case 1: break; default: v = 1; \}",
                 "if (sizeof(int) == 1) v = 1;", "do \{ \} while (0 && v);", "if (0) \{ int y = v; \}", "if (0) \{ l: v = 1; \}", "goto m; if (0) \{ l: v = 1; \} m:;",
                 "\{ return 0; \} v = 1;", "switch ((char)-1) \{ case 255: return &v != 0; \}", "if ((unsigned)-1 > 0 && (char)200 == 200) return &v != 0;", "if (ON) return &v != 0;"]) {
        t |> equal(types_of("{w}enum \{ OFF, ON \};\nint main(void) \{ {row} return 0; \}"), tail, row)
    }
    // probes: j2f_wr_dead_static_fn, j2f_wr_dead_inline_fn, j2f_wr_dead_chain_static, j2f_wr_dead_static_init, j2f_wr_dead_enum_cond, j2f_wr_inline_extern; j2f_wr_live_if1,
    // j2f_wr_live_goto_label, j2f_wr_dead_called_static, j2f_wr_live_static_init, j2f_wr_sh_ended, j2f_wr_live_switch, j2f_wr_inline_called, j2f_wr_inline_declared; S1:
    // j2h_s1_tls_fp, j2h_s1_tls_block, j2h_s1_c11_tls, j2h_s1_extern_tls, j2h_s1_tls_struct; an initializer list's items: j2h_rule_init_items
    for (row in ["static int *tab[] = \{ 0, &v \};", "struct w \{ int a; int *p; \};\nstatic struct w o = \{ .p = &v \};", "static int h(void) \{ return v; \}", "static inline int h(void) \{ return v; \}", "static int h(void) \{ return v; \}\nstatic int k(void) \{ return h(); \}",
                 "static int *p = &v;", "int main(void) \{ if (OFF) v = 1; return 0; \}", "inline int h(void) \{ return v; \}",
                 "int main(void) \{ if (1) return &v != 0; return 0; \}", "int main(void) \{ goto l; if (0) \{ l: return &v != 0; \} return 0; \}",
                 "static int h(void) \{ return &v != 0; \}\nint main(void) \{ return h(); \}", "static int *p = &v;\nint main(void) \{ return p != 0; \}",
                 "int main(void) \{ \{ int v = 3; \} return v; \}", "int main(void) \{ switch (1) \{ case 1: v = 1; \} return 0; \}",
                 "inline int h(void) \{ return &v != 0; \}\nint main(void) \{ return h(); \}", "inline int h(void) \{ return &v != 0; \}\nint h(void);",
                 "static int h(void) \{ return &v != 0; \}\nstatic __thread int (*fp)(void) = h;\nint main(void) \{ return fp(); \}",
                 "static int h(void) \{ return &v != 0; \}\nint main(void) \{ static __thread int (*fp)(void) = h; return fp(); \}",
                 "static int h(void) \{ return &v != 0; \}\nstatic _Thread_local int (*fp)(void) = h;\nint main(void) \{ return fp(); \}",
                 "static int h(void) \{ return &v != 0; \}\nextern __thread int (*fp)(void);\n__thread int (*fp)(void) = h;\nint main(void) \{ return fp(); \}",
                 "static int h(void) \{ return &v != 0; \}\nstruct ops \{ int (*f)(void); \};\nstatic __thread struct ops o = \{ h \};\nint main(void) \{ return o.f(); \}"]) {
        t |> equal(types_of("{w}enum \{ OFF \};\n{row}"), tail, row)
    }
}

[test(description = "a block's declaration of the name - a parameter, a nested block's object, a `for` header's, a block's `static` or enumerator - shadows the `weakref`, and a member, label or tag of the name is no reference, so the declaration converts")]
def test_attribute_reference_shadow(t : T?) {
    // probes: j2e_wr_shadow, j2f_wr_sh_param, j2f_wr_sh_nested, j2f_wr_sh_for, j2f_wr_sh_static_local, j2f_wr_sh_enum, j2f_wr_sh_member, j2f_wr_sh_label, j2f_wr_sh_tag,
    // j2f_wr_sh_extern_local
    for (row in ["int main(void) \{ int v = 3; return v; \}", "static int h(int v) \{ return v; \}\nint main(void) \{ return h(3); \}",
                 "int main(void) \{ \{ \{ int v = 3; return v; \} \} \}", "int main(void) \{ for (int v = 0; v < 1; v++) return v; return 0; \}",
                 "int main(void) \{ static int v = 5; return v; \}", "int main(void) \{ enum \{ v = 3 \}; return v; \}",
                 "struct S \{ int v; \};\nint main(void) \{ struct S s = \{ 3 \}; return s.v; \}", "int main(void) \{ goto v; v: return 0; \}",
                 "struct v \{ int a; \};\nint main(void) \{ struct v s = \{ 3 \}; return s.a; \}", "int main(void) \{ \{ extern int v; \} return 0; \}"]) {
        let have = types_of("static int v __attribute__((weakref(\"x\")));\n{row}")
        t |> equal(find(have, "error"), -1, "{row}: {have}")
    }
    // probes: j2f_wr_sh_fn_param, j2f_al_sh_local
    for (unit in ["static int f(void) __attribute__((weakref(\"g\")));\nstatic int h(int f) \{ return f; \}\nint main(void) \{ return h(3); \}",
                  "int x = 7;\nextern int v __attribute__((alias(\"x\")));\nint main(void) \{ int v = 3; return v; \}"]) {
        let have = types_of(unit)
        t |> equal(find(have, "error"), -1, have)
    }
}

[test(description = "a declaration of a `weakref` or `alias` name clang accepts again - a tentative object, an `extern` one, a prototype before or after - converts while unused; another definition of it, or the attribute after a tentative definition or a definition, is clang's error at the later name; an `alias` to an `alias` follows the chain")]
def test_attribute_reference_redeclared(t : T?) {
    // probes: j2e_wr_twice, j2e_wr_fn_redecl, j2f_wr_rd_extern_after, j2f_wr_rd_fn_first, j2f_wr_rd_fn_extern, j2f_wr_rd_fn_plain, j2f_wr_rd_fn_two_redecl, j2f_al_rd_twice,
    // j2f_al_rd_extern_after, j2f_al_rd_extern_first, j2f_al_rd_fn, j2f_al_rd_fn_first, j2e_al_to_alias, j2f_al_chain3, j2f_al_chain_fn, j2f_al_to_weakref_target
    let wv = "static int v __attribute__((weakref(\"x\")));"
    let wf = "static int f(void) __attribute__((weakref(\"g\")));"
    let av = "int x = 7;\nstatic int v __attribute__((alias(\"x\")));"
    for (row in ["{wv}\nstatic int v;", "{wv}\nextern int v;", "{wf}\nstatic int f(void);", "static int f(void);\n{wf}", "{wf}\nextern int f(void);", "{wf}\nint f(void);",
                 "{wf}\nstatic int f(void);\nstatic int f(void);", "{av}\nstatic int v;", "int x = 7;\nextern int v __attribute__((alias(\"x\")));\nextern int v;",
                 "int g(void) \{ return 6; \}\nint f(void) __attribute__((alias(\"g\")));\nint f(void);", "int g(void) \{ return 6; \}\nint f(void);\nint f(void) __attribute__((alias(\"g\")));", "int x = 7;\nextern int v;\nextern int v __attribute__((alias(\"x\")));",
                 "{av}\nstatic int u __attribute__((alias(\"v\")));", "{av}\nstatic int u __attribute__((alias(\"v\")));\nstatic int s __attribute__((alias(\"u\")));",
                 "int g(void) \{ return 6; \}\nint h(void) __attribute__((alias(\"g\")));\nint f(void) __attribute__((alias(\"h\")));",
                 "int x = 7;\nstatic int w __attribute__((weakref(\"x\")));\nstatic int v __attribute__((alias(\"x\")));"]) {
        let have = types_of("{row}\nint main(void) \{ return 0; \}")
        t |> equal(find(have, "error"), -1, "{row}: {have}")
    }
    // probes: j2f_wr_rd_used_after, j2f_wr_rd_fn_used_after, j2f_wr_rd_fn_used_first, j2f_al_chain_used_end, j2f_al_chain_used_mid, j2f_al_extern_local_use;
    // j2f_al_chain_weakref, j2f_al_chain_missing, j2f_al_chain_cycle3 (clang's code generation errors)
    let tail = ", which acts outside the C-IR, is not typed yet"
    for (row in [("{wv}\nstatic int v;\nint main(void) \{ return v; \}", "1:29: the attribute 'weakref'"), ("{wf}\nstatic int f(void);\nint main(void) \{ return f(); \}", "1:35: the attribute 'weakref'"),
                 ("static int f(void);\nint main(void) \{ return f(); \}\n{wf}", "3:35: the attribute 'weakref'"),
                 ("{av}\nstatic int u __attribute__((alias(\"v\")));\nint main(void) \{ return u; \}", "3:29: the attribute 'alias'"),
                 ("{av}\nstatic int u __attribute__((alias(\"v\")));\nint main(void) \{ return v; \}", "2:29: the attribute 'alias'"),
                 ("{av}\nint main(void) \{ \{ extern int v; return v; \} \}", "2:29: the attribute 'alias'"),
                 ("int x = 7;\nstatic int w __attribute__((weakref(\"x\")));\nstatic int v __attribute__((alias(\"w\")));\nint main(void) \{ return 0; \}", "3:29: the attribute 'alias'"),
                 ("static int w __attribute__((alias(\"x\")));\nstatic int v __attribute__((alias(\"w\")));\nint main(void) \{ return 0; \}", "1:29: the attribute 'alias'"),
                 ("static int u __attribute__((alias(\"v\")));\nstatic int w __attribute__((alias(\"u\")));\nstatic int v __attribute__((alias(\"w\")));\nint main(void) \{ return 0; \}", "1:29: the attribute 'alias'")]) {
        t |> equal(types_of(row._0), "error: t.c:{row._1}{tail}", row._0)
    }
    // clang refuses, probes: j2f_wr_rd_both, j2f_wr_rd_def_after, j2f_wr_rd_fn_both, j2f_wr_rd_fn_def, j2f_wr_rd_plain_first, j2f_wr_rd_init_first, j2f_al_rd_both,
    // j2f_al_rd_tentative_first, j2f_al_rd_def_after, j2f_al_rd_fn_def_after
    rejected_as_clang(t, [("{wv}\n{wv}", "2:12: redefinition of 'v'"), ("{wv}\nstatic int v = 3;", "2:12: redefinition of 'v'"), ("{wf}\n{wf}", "2:12: redefinition of 'f'"),
                          ("{wf}\nstatic int f(void) \{ return 1; \}", "2:12: redefinition of 'f'"), ("static int v;\n{wv}", "2:12: alias definition of 'v' after tentative definition"),
                          ("static int v = 3;\n{wv}", "2:12: redefinition of 'v'"), ("int x = 7;\nextern int v __attribute__((alias(\"x\")));\nextern int v __attribute__((alias(\"x\")));", "3:12: redefinition of 'v'"),
                          ("int x = 7;\nstatic int v;\nstatic int v __attribute__((alias(\"x\")));", "3:12: alias definition of 'v' after tentative definition"),
                          ("{av}\nstatic int v = 3;", "3:12: redefinition of 'v'"), ("int g(void) \{ return 6; \}\nint f(void) __attribute__((alias(\"g\")));\nint f(void) \{ return 1; \}", "3:5: redefinition of 'f'")])
}

[test(description = "a `mode` clang rejects by its argument - none, a literal, a machine mode clang does not know - on a variable, a typedef, a parameter or a member is clang's error at the attribute's name, before the type's refusal; on a function or a tag it is not, clang's subject error coming first; a known mode, `__x__`-spelled, a vector one, `byte`, `word`, `pointer`, `unwind_word`, is not")]
def test_attribute_errors_mode(t : T?) {
    rejected_as_clang(t, [
        // clang refuses, probe: mode_bad
        ("typedef int X __attribute__((mode(bogus)));", "1:30: unknown machine mode 'bogus'"),
        // clang refuses, probe: j2e_mode_bad_spelled
        ("typedef int X __attribute__((__mode__(__bogus__)));", "1:30: unknown machine mode '__bogus__'"),
        // clang refuses, probe: j2e_mode_bad_param
        ("int f(int x __attribute__((mode(bogus)))) \{ return x; \}", "1:28: unknown machine mode 'bogus'"),
        // clang refuses, probe: j2e_mode_bad_member
        ("struct S \{ int x __attribute__((mode(bogus))); \};", "1:33: unknown machine mode 'bogus'"),
        // clang refuses, probe: j2e_mode_literal
        ("typedef int X __attribute__((mode(1)));", "1:30: 'mode' attribute requires an identifier"),
        // clang refuses, probe: j2e_mode_string
        ("typedef int X __attribute__((mode(\"QI\")));", "1:30: 'mode' attribute requires an identifier"),
        // clang refuses, probe: j2e_mode_noarg
        ("typedef int X __attribute__((mode));", "1:30: 'mode' attribute takes one argument"),
        // clang refuses, probe: j2e_mode_bad_var
        ("int v __attribute__((mode(bogus)));", "1:22: unknown machine mode 'bogus'"),
        // clang refuses, probe: j2e_mode_bad_spec
        ("typedef int __attribute__((mode(bogus))) X;", "1:28: unknown machine mode 'bogus'"),
        // clang refuses, probe: j2e_mode_bad_local
        ("int main(void) \{ int q __attribute__((mode(bogus))) = 3; return q; \}", "1:39: unknown machine mode 'bogus'"),
        // clang refuses, probe: j2e_mode_bad_ptr
        ("typedef int *X __attribute__((mode(bogus)));", "1:31: unknown machine mode 'bogus'"),
        // clang refuses, probe: j2e_mode_bad_paren
        ("typedef int (__attribute__((mode(bogus))) X);", "1:29: unknown machine mode 'bogus'"),
        // clang refuses, probe: j2e_mode_bad_arr
        ("typedef int X[2] __attribute__((mode(bogus)));", "1:33: unknown machine mode 'bogus'"),
        // clang refuses, probe: j2e_mode_bad_fp_param
        ("void g(int (*fp)(void) __attribute__((mode(bogus))));", "1:39: unknown machine mode 'bogus'"),
        // clang refuses, probe: j2e_mode_bad_old_style
        ("int f(x) int x __attribute__((mode(bogus))); \{ return x; \}", "1:31: unknown machine mode 'bogus'")
    ])
    let subject = "'mode' attribute only applies to variables, enums, typedefs, and non-static data members"
    rejected_as_clang(t, [
        // clang refuses, probe: j2e_mode_bad_fn_spec
        ("int __attribute__((mode(bogus))) f(void);", "1:20: {subject}"),
        // clang refuses, probe: j2e_mode_bad_fn_def
        ("__attribute__((mode(bogus))) int f(void) \{ return 0; \}", "1:16: {subject}"),
        // clang refuses, probe: j2e_mode_bad_fn_paren
        ("int (__attribute__((mode(bogus))) f)(void);", "1:21: {subject}"),
        // clang refuses, probe: j2e_mode_fn_known (a known mode)
        ("int __attribute__((mode(DI))) f(void), g;", "1:20: {subject}"),
        // clang refuses, probe: j2e_mode_twoargs
        ("typedef int X __attribute__((mode(QI, 1)));", "1:30: 'mode' attribute takes one argument"),
        // clang refuses, probe: j2e_mode_twoargs (a parenthesised second argument, two literals)
        ("typedef int X __attribute__((mode(QI, (1))));", "1:30: 'mode' attribute takes one argument"),
        ("typedef int X __attribute__((mode(1, 2)));", "1:30: 'mode' attribute takes one argument")
    ])
    // clang refuses with its subject error first, the refusal at the attribute, probes: j2e_mode_bad_fn, j2e_mode_bad_tag; with an undeclared name, probe: j2e_mode_undecl_arg
    for (text in ["int f(void) __attribute__((mode(bogus)));", "struct S \{ int a; \} __attribute__((mode(bogus)));", "typedef int X __attribute__((mode(QI, HI)));"]) {
        t |> equal(find(types_of(text), "unknown machine mode"), -1, text)
        t |> equal(find(types_of(text), "takes one argument"), -1, text)
    }
    // probe: j2e_mode_names (clang's verdict on each name under `typedef long double X`)
    let unknown = ["KI", "II", "ZI", "QX", "Qi", "qi", "libgcc_cmp_return", "V3SI", "V0SI", "VSI", "V4", "V4II", "QI__", "__QI", "_QI_", "BI", "OI"]
    let known = ["QI", "HI", "SI", "DI", "TI", "XI", "QF", "HF", "SF", "DF", "XF", "KF", "TF", "IF", "QC", "TC", "IC", "KC", "byte", "word", "pointer", "unwind_word",
                 "V4SI", "V16QI", "V4SF", "V4byte", "V04SI", "V18446744073709551616SI", "__QI__", "__V4SI__", "__unwind_word__"]
    for (name in unknown) {
        t |> equal(types_of("typedef int X __attribute__((mode({name})));"), "error: t.c:1:30: unknown machine mode '{name}'", name)
    }
    for (name in known) {
        t |> equal(find(types_of("typedef int X __attribute__((mode({name})));"), "unknown machine mode"), -1, name)
    }
}

[test(description = "a `vector_size` clang rejects - a wrong argument count, an element type of no integer or floating type, a size no integer constant, negative, zero, too large or no multiple of the element's - is clang's error at clang's place, before the type's refusal")]
def test_attribute_errors_vector_size(t : T?) {
    // clang accepts: the type stays refused at the declared name, as Dumper A refuses its spelling
    for (row in [("typedef int v4 __attribute__((vector_size(16)));", "1:13"), ("typedef int v3ok __attribute__((vector_size(12)));", "1:13"),
                 ("typedef char vb __attribute__((vector_size(1 << 30)));", "1:14"), ("typedef long double vl __attribute__((vector_size(32)));", "1:21"),
                 ("typedef long double vl __attribute__((vector_size(8)));", "1:21"),
                 ("typedef int vx __attribute__((vector_size(sizeof(int) * 4)));", "1:13")]) {
        t |> equal(types_of(row._0), "error: t.c:{row._1}: the attribute 'vector_size', which changes a type, is not typed yet", row._0)
    }
    rejected_as_clang(t, [
        // clang refuses, probe: vector_size_bad
        ("typedef int v3 __attribute__((vector_size(6)));", "1:31: vector size not an integral multiple of component size"),
        // clang refuses, probe: j2d_vs_zero
        ("typedef int v0 __attribute__((vector_size(0)));", "1:31: zero vector size"),
        // clang refuses, probe: j2d_vs_nonconst
        ("int n = 8; typedef int vn __attribute__((vector_size(n)));", "1:42: vector_size attribute requires an integer constant"),
        // clang refuses, probe: j2d_vs_float_size
        ("typedef int vf __attribute__((vector_size(8.0)));", "1:31: vector_size attribute requires an integer constant"),
        // clang refuses, probe: j2d_vs_str
        ("typedef int vu __attribute__((vector_size(\"8\")));", "1:31: vector_size attribute requires an integer constant"),
        // clang refuses, probe: j2d_vs_bad_elem
        ("struct P \{ int a; \}; typedef struct P vs __attribute__((vector_size(8)));", "1:57: invalid vector element type 'struct P'"),
        // clang refuses, probe: j2d_vs_bad_elem (union)
        ("union U \{ int a; \}; typedef union U vu2 __attribute__((vector_size(8)));", "1:56: invalid vector element type 'union U'"),
        // clang refuses, probe: j2d_vs_neg
        ("typedef int vneg __attribute__((vector_size(-8)));", "1:45: vector must have non-negative size"),
        // clang refuses, probe: j2d_vs_negbin
        ("typedef int vneg __attribute__((vector_size(0 - 8)));", "1:47: vector must have non-negative size"),
        // clang refuses, probe: j2d_vs_var
        ("int v __attribute__((vector_size(6)));", "1:22: vector size not an integral multiple of component size"),
        // clang refuses, probe: j2d_vs_spec
        ("typedef __attribute__((vector_size(6))) int v3;", "1:24: vector size not an integral multiple of component size"),
        // clang refuses, probe: j2d_vs_noarg
        ("typedef int vz __attribute__((vector_size));", "1:31: 'vector_size' attribute takes one argument"),
        // clang refuses, probe: j2d_vs_twoargs
        ("typedef int vu __attribute__((vector_size(8, 8)));", "1:31: 'vector_size' attribute takes one argument"),
        // clang refuses, probe: j2d_vs_toolarge61
        ("typedef char vb __attribute__((vector_size(1LL << 61)));", "1:32: vector size too large"),
        // clang refuses, probe: j2d_vs_toolargeu
        ("typedef char vb __attribute__((vector_size(1ULL << 60)));", "1:32: vector size too large"),
        // clang refuses, probe: j2d_vs_toolarge (elements)
        ("typedef char vbig __attribute__((vector_size(4294967296LL * 2)));", "1:34: vector size too large"),
        // clang refuses, probe: j2d_vs_bool
        ("typedef _Bool vb __attribute__((vector_size(8)));", "1:33: invalid vector element type '_Bool'"),
        // clang refuses, probe: j2d_vs_void
        ("typedef void vv __attribute__((vector_size(8)));", "1:32: invalid vector element type 'void'"),
        // clang refuses, probe: j2d_vs_enum
        ("enum E \{ EA \}; typedef enum E ve __attribute__((vector_size(8)));", "1:49: invalid vector element type 'enum E'"),
        // clang refuses, probe: j2d_vs_tdstruct
        ("typedef struct \{ int a; \} S_t; typedef S_t vs __attribute__((vector_size(8)));", "1:62: invalid vector element type 'S_t'"),
        // clang refuses, probe: j2d_vs_tdint
        ("typedef int I; typedef I vi __attribute__((vector_size(6)));", "1:44: vector size not an integral multiple of component size"),
        // clang refuses under -mlong-double-64, long double 8 bytes: record row367-fce86e7d native_checks/vs_ld.c
        ("typedef long double vl __attribute__((vector_size(12)));", "1:39: vector size not an integral multiple of component size"),
        // clang refuses, probe: j2d_vs_ld_bad (float)
        ("typedef float vfl __attribute__((vector_size(6)));", "1:34: vector size not an integral multiple of component size"),
        // clang refuses, probe: j2d_vs_member
        ("struct T \{ int a __attribute__((vector_size(6))); \};", "1:33: vector size not an integral multiple of component size"),
        // clang refuses, probe: j2d_vs_order (type attributes before declaration attributes)
        ("int v __attribute__((aligned(3), vector_size(6)));", "1:34: vector size not an integral multiple of component size"),
        // clang refuses, probe: j2d_vs_undecl
        ("typedef int vu __attribute__((vector_size(nosuch)));", "1:43: use of undeclared identifier 'nosuch'"),
        // clang refuses, probe: j2d_vs_local
        ("void f(void) \{ int v __attribute__((vector_size(6))); \}", "1:37: vector size not an integral multiple of component size"),
        // clang refuses, probe: j2d_vs_param
        ("void f(int v __attribute__((vector_size(6))));", "1:29: vector size not an integral multiple of component size"),
        // clang refuses, probe: j2d_vs_paren
        ("typedef int (vq) __attribute__((vector_size(6)));", "1:33: vector size not an integral multiple of component size")
    ])
}

[test(description = "a typedef name declared again in its scope names the same type (C11 6.7p3): the same canonical type again - written the same, through another typedef name, with its qualifiers in another order, an array of the same size - is taken at file and block scope, an inner scope's shadows; another type is clang's redefinition error at the second name, its types spelled as clang spells them (logs_db/s17 u2_*)")]
def test_typedef_redefinitions(t : T?) {
    rejected_as_clang(t, [
        ("typedef int T; typedef long T;", "1:29: typedef redefinition with different types ('long' vs 'int')"),
        ("typedef int A[3]; typedef int A[4];", "1:31: typedef redefinition with different types ('int[4]' vs 'int[3]')"),
        ("typedef int A[]; typedef int A[3];", "1:30: typedef redefinition with different types ('int[3]' vs 'int[]')"),
        ("typedef int *P; typedef long *P;", "1:31: typedef redefinition with different types ('long *' vs 'int *')"),
        ("void f(void)\{ typedef int T; typedef long T; \}", "1:43: typedef redefinition with different types ('long' vs 'int')"),
        ("typedef int T; typedef T U; typedef long U;", "1:42: typedef redefinition with different types ('long' vs 'T' (aka 'int'))"),
        ("typedef char T; typedef signed char T;", "1:37: typedef redefinition with different types ('signed char' vs 'char')"),
        ("typedef struct S S; typedef struct S2 S;", "1:39: typedef redefinition with different types ('struct S2' vs 'struct S')"),
        ("typedef int T, *T;", "1:17: typedef redefinition with different types ('int *' vs 'int')")
    ])
    for (text in [
            "typedef int T; typedef int T;", "typedef int T; typedef T U; typedef int U;",
            "typedef const int C; typedef int const C;", "typedef int A[3]; typedef int A[3];",
            "typedef int T; typedef signed T;", "typedef unsigned T; typedef unsigned int T;",
            "typedef int *P; typedef int *P;", "typedef struct S S; typedef struct S S;",
            "void f(void)\{ typedef int T; typedef int T; \}", "typedef int T; void f(void)\{ typedef long T; \}",
            "typedef int (*F)(int); typedef int (*F)(int);", "typedef long T; typedef long int T;",
            "typedef int T; typedef const T C; typedef const int C;",
            "typedef int T; void g(void)\{ typedef long T; typedef long T; \}", "typedef int T, T;"]) {
        let got = types_of(text)
        t |> success(!starts_with(got, "error") && !starts_with(got, "parse error"), "{text}: {got}")
    }
    for (row in [
            ("typedef int T; typedef volatile int T;", "1:37", "('volatile int' vs 'int')"),
            ("typedef int (*F)(int); typedef int (*F)(long);", "1:38", "('int (*)(long)' vs 'int (*)(int)')")]) {
        let got = types_of(row._0)
        t |> success(starts_with(got, "error: t.c:{row._1}: "), "{row._0}: clang {row._1} typedef redefinition with different types {row._2}; got {got}")
    }
}

[test(description = "a declarator's name binds after its trailing attributes, a parameter's too: an `aligned`/`vector_size` argument naming it reads the outer typedef or nothing - clang's error at it, or the typedef's size - while an earlier parameter or declarator is bound; each row clang 22.1.8's verdict (logs_db/s17)")]
def test_attribute_binding(t : T?) {
    rejected_as_clang(t, [
        ("void f ( int n __attribute__((aligned(sizeof n))) ) ;", "1:46: use of undeclared identifier 'n'"),
        ("void f ( char c __attribute__((aligned(sizeof n))) , int n ) ;", "1:47: use of undeclared identifier 'n'"),
        ("void * f ( int n ) __attribute__((aligned(sizeof n))) ;", "1:50: use of undeclared identifier 'n'"),
        ("typedef int T __attribute__((aligned(sizeof(T)))) ;", "1:45: use of undeclared identifier 'T'"),
        ("int x __attribute__((vector_size(sizeof(x))));", "1:41: use of undeclared identifier 'x'"),
        ("void f(int x __attribute__((vector_size(sizeof(x)))));", "1:48: use of undeclared identifier 'x'"),
        ("typedef struct \{ char c[3]; \} T; void f(int T __attribute__((aligned(sizeof(T)))));", "1:62: requested alignment is not a power of 2"),
        ("typedef struct \{ char c[3]; \} T; void f(int a, int T __attribute__((aligned(sizeof(T)))), int y);", "1:69: requested alignment is not a power of 2")
    ])
    for (text in [
            "void f ( int n , char c __attribute__((aligned(sizeof n))) ) ;",
            "typedef int n ; void f ( int n , char c __attribute__((aligned(sizeof n))) ) ;",
            "typedef int n ; void f ( char c __attribute__((aligned(sizeof(n)))) , int n ) ;",
            "void f ( int n , __attribute__((aligned(sizeof n))) char c ) ;",
            "void f ( int n __attribute__((unused)) , char c __attribute__((aligned(sizeof n))) ) ;",
            "typedef int T ; void f ( T x __attribute__((aligned(sizeof(T)))) ) ;",
            "typedef int T ; void f ( void ) \{ int __attribute__((aligned(sizeof(T)))) T ; T = 1 ; \}",
            "typedef int T ; void f ( void ) \{ int T , c __attribute__((aligned(sizeof T))) ; \}",
            "typedef struct \{ char c[3]; \} T; void f(int T, int a __attribute__((aligned(sizeof(T)))));"]) {
        t |> success(!starts_with(types_of(text), "error") && !starts_with(types_of(text), "parse error"), text)
    }
    t |> equal(types_of("typedef int T ; void f ( void ) \{ int T __attribute__((aligned(sizeof T))) ; \}"), "parse error: t.c:1:70: expected parentheses around type name in sizeof expression", "clang 1:70: expected parentheses around type name in sizeof expression")
}

[test(description = "a name no declaration in scope binds, outside a call's callee, is clang's undeclared identifier at it wherever it stands: an initializer, a statement expression, an array size, sizeof, an assignment, an enumerator, a case value, a static assertion")]
def test_undeclared_identifiers(t : T?) {
    rejected_as_clang(t, [
        // clang refuses, probe: j2d_undeclared_sites
        ("int x = y;", "1:9: use of undeclared identifier 'y'"),
        // clang refuses, probe: j2d_undeclared_sites
        ("int f(void) \{ return y; \}", "1:22: use of undeclared identifier 'y'"),
        // clang refuses, probe: j2d_undeclared_sites
        ("int f(void) \{ return (\{ y; \}); \}", "1:25: use of undeclared identifier 'y'"),
        // clang refuses, probe: j2d_undeclared_sites
        ("int a[y];", "1:7: use of undeclared identifier 'y'"),
        // clang refuses, probe: j2d_undeclared_sites
        ("int f(void) \{ int a[y]; return 0; \}", "1:21: use of undeclared identifier 'y'"),
        // clang refuses, probe: j2d_undeclared_sites
        ("int f(void) \{ return sizeof(y); \}", "1:29: use of undeclared identifier 'y'"),
        // clang refuses, probe: j2d_undeclared_sites
        ("int f(void) \{ y = 3; return 0; \}", "1:15: use of undeclared identifier 'y'"),
        // clang refuses, probe: j2d_undeclared_sites
        ("int f(void) \{ return y + 1; \}", "1:22: use of undeclared identifier 'y'"),
        // clang refuses, probe: j2d_undeclared_sites
        ("enum \{ A = y \};", "1:12: use of undeclared identifier 'y'"),
        // clang refuses, probe: j2d_undeclared_sites
        ("int f(void) \{ switch (1) \{ case y: return 1; \} return 0; \}", "1:33: use of undeclared identifier 'y'"),
        // clang refuses, probe: j2d_undeclared_sites
        ("_Static_assert(y, \"x\");", "1:16: use of undeclared identifier 'y'"),
        // clang refuses, probe: j2d_undeclared_sites
        ("struct S \{ int a[y]; \};", "1:18: use of undeclared identifier 'y'")
    ])
    // clang refuses, probe: j2d_undeclared_sites
    t |> equal(types_of("int f(void) \{ return y(1); \}"), "error: t.c:1:22: call to undeclared function 'y'; ISO C99 and later do not support implicit function declarations")
    // after an own header the libc header of its name may declare the name, which clang then accepts: refused, naming it (probes: j2g_doubt_atexit, j2h_libc_*_inc)
    let lib = "# 1 \"/lib/h.h\" 1\nint puts(const char *);\n# 2 \"t.c\" 2\n"
    t |> equal(types_of("{lib}int f(void) \{ return atexit(0); \}", false, "/lib/"), "error: t.c:2:22: the identifier 'atexit', which no own header declares, is not typed yet")
    t |> equal(types_of("{lib}int f(void) \{ return environ != 0; \}", false, "/lib/"), "error: t.c:2:22: the identifier 'environ', which no own header declares, is not typed yet")
}

[test(description = "a use of a name an `unavailable` attribute marks - a call, its address, inside sizeof or typeof, a variable, a static initializer, after a redeclaration that adds or inherits it - is clang's error at the use, with the attribute's message; a use inside a function marked so, before the mark, or of a block's object, parameter or enumerator that shadows the name, or a member of the name, still types; a block `static`'s mark lasts for its function")]
def test_attribute_errors_unavailable(t : T?) {
    rejected_as_clang(t, [
        // clang refuses, probe: j2d_unavailable_uses
        ("int g(void) __attribute__((unavailable)); int main(void) \{ return g(); \}", "1:67: 'g' is unavailable"),
        // clang refuses, probe: j2d_unavailable_uses
        ("int g(void) __attribute__((unavailable)); int main(void) \{ int (*p)(void) = &g; return 0; \}", "1:78: 'g' is unavailable"),
        // clang refuses, probe: j2d_unavailable_uses
        ("int g(void) __attribute__((unavailable)); int main(void) \{ return sizeof(g()); \}", "1:74: 'g' is unavailable"),
        // clang refuses, probe: j2d_unavailable_uses
        ("int v __attribute__((unavailable)); int main(void) \{ return v; \}", "1:61: 'v' is unavailable"),
        // clang refuses, probe: j2d_unavailable_uses
        ("int g(void) __attribute__((unavailable(\"gone\"))); int main(void) \{ return g(); \}", "1:75: 'g' is unavailable: gone"),
        // clang refuses, probe: j2d_unavailable_uses
        ("int g(void) __attribute__((unavailable(\"a\" \"b\"))); int main(void) \{ return g(); \}", "1:76: 'g' is unavailable: ab"),
        // clang refuses, probe: j2d_unavailable_uses
        ("int g(void) __attribute__((unavailable(\"a\\\"b\"))); int main(void) \{ return g(); \}", "1:75: 'g' is unavailable: a\"b"),
        // clang refuses, probe: j2d_unavailable_uses
        ("int g(void) __attribute__((unavailable)); static int (*p)(void) = g; int main(void) \{ return 0; \}", "1:67: 'g' is unavailable"),
        // clang refuses, probe: j2d_unavailable_uses
        ("int g(void) __attribute__((unavailable)); int main(void) \{ typeof(g) *p = 0; return 0; \}", "1:67: 'g' is unavailable"),
        // clang refuses, probe: j2d_unavailable_uses
        ("int g(void); int g(void) __attribute__((unavailable)); int main(void) \{ return g(); \}", "1:80: 'g' is unavailable"),
        // clang refuses, probe: j2d_unavailable_uses
        ("int g(void) __attribute__((unavailable)); int g(void) \{ return 1; \} int main(void) \{ return g(); \}", "1:93: 'g' is unavailable"),
        // clang refuses, probe: j2d_unavailable_uses
        ("int g(void) __attribute__((__unavailable__)); int main(void) \{ return g(); \}", "1:71: 'g' is unavailable"),
        // clang refuses, probe: j2d_unavailable_uses
        ("int g(void) __attribute__((unavailable)); int main(void) \{ if (0) return g(); return 0; \}", "1:74: 'g' is unavailable"),
        // clang refuses, probe: j2d_unavailable_uses
        ("int g(void) __attribute__((unavailable)); int h(void) \{ return g(); \}", "1:64: 'g' is unavailable"),
        // clang refuses, probe: j2d_unavailable_uses
        ("int main(void) \{ int v __attribute__((unavailable)) = 1; return v; \}", "1:65: 'v' is unavailable"),
        // clang refuses, probe: j2d_unavailable_uses
        ("int main(void) \{ extern int g __attribute__((unavailable)); return g; \}", "1:68: 'g' is unavailable"),
        // clang refuses, probe: j2h_unav_static_marked
        ("int main(void) \{ static int v __attribute__((unavailable)) = 1; return v; \}", "1:72: 'v' is unavailable"),
        // clang refuses, probe: j2h_unav_static_then_use
        ("int f(void) __attribute__((unavailable)); int main(void) \{ \{ static int f = 42; (void)f; \} return f(); \}", "1:99: 'f' is unavailable")
    ])
    for (text in ["int g(void) __attribute__((unavailable)); int main(void) \{ return 0; \}",
                  "int g(void) __attribute__((unavailable)); int h(void) __attribute__((unavailable)); int h(void) \{ return g(); \}",
                  "int g(void); int f(void) \{ return g(); \} int g(void) __attribute__((unavailable));",
                  "int v __attribute__((unavailable)); int main(void) \{ \{ int v = 3; return v; \} \}",
                  "void f(void) \{ int v __attribute__((unavailable)) = 1; \} int main(void) \{ int v = 1; return v; \}",
                  // probes: j2h_unav_static_local, j2h_unav_param, j2h_unav_local, j2h_unav_enum, j2h_unav_member, j2h_unav_static_marked_other
                  "int f(void) __attribute__((unavailable)); int main(void) \{ static int f = 42; return f; \}",
                  "int f(void) __attribute__((unavailable)); static int g(int f) \{ return f; \} int main(void) \{ return g(42); \}",
                  "int f(void) __attribute__((unavailable)); int main(void) \{ int f = 42; return f; \}",
                  "int f(void) __attribute__((unavailable)); int main(void) \{ enum \{ f = 42 \}; return f; \}",
                  "int f(void) __attribute__((unavailable)); struct S \{ int f; \}; int main(void) \{ struct S s = \{ 42 \}; return s.f; \}",
                  "static int g(void) \{ static int v __attribute__((unavailable)) = 1; return 0; \} int v = 42; int main(void) \{ return v + g(); \}"]) {
        t |> equal(starts_with(types_of(text), "error"), false, text)
    }
}

[test(description = "a `cleanup` clang rejects on a block's automatic object - an argument no function, a function of other than one parameter, a parameter a pointer to the object does not assign to, a wrong argument count, a name no declaration binds at any declaration - is clang's error at clang's place before the table's refusal; the ones clang accepts keep the refusal")]
def test_attribute_errors_cleanup(t : T?) {
    rejected_as_clang(t, [
        // clang refuses, probe: j2d_cleanup_args
        ("static void done(double *p) \{ \} int main(void) \{ int v __attribute__((cleanup(done))) = 3; return v; \}", "1:79: 'cleanup' function 'done' parameter has type 'double *' which is incompatible with type 'int *'"),
        // clang refuses, probe: j2d_cleanup_args
        ("static void done(long *p) \{ \} int main(void) \{ int v __attribute__((cleanup(done))) = 3; return v; \}", "1:77: 'cleanup' function 'done' parameter has type 'long *' which is incompatible with type 'int *'"),
        // clang refuses, probe: j2d_cleanup_args
        ("static void done(int *p) \{ \} int main(void) \{ char v __attribute__((cleanup(done))) = 3; return v; \}", "1:77: 'cleanup' function 'done' parameter has type 'int *' which is incompatible with type 'char *'"),
        // clang refuses, probe: j2d_cleanup_args
        ("static void done(unsigned *p) \{ \} int main(void) \{ int v __attribute__((cleanup(done))) = 3; return v; \}", "1:81: 'cleanup' function 'done' parameter has type 'unsigned int *' which is incompatible with type 'int *'"),
        // clang refuses, probe: j2d_cleanup_args
        ("static void done(unsigned char *p) \{ \} int main(void) \{ char v __attribute__((cleanup(done))) = 3; return v; \}", "1:87: 'cleanup' function 'done' parameter has type 'unsigned char *' which is incompatible with type 'char *'"),
        // clang refuses, probe: j2d_cleanup_args
        ("struct S \{ int a; \}; static void done(struct S *p) \{ \} int main(void) \{ int v __attribute__((cleanup(done))) = 3; return v; \}", "1:102: 'cleanup' function 'done' parameter has type 'struct S *' which is incompatible with type 'int *'"),
        // clang refuses, probe: j2d_cleanup_args
        ("static void done(void **p) \{ \} int main(void) \{ int *v __attribute__((cleanup(done))) = 0; return 0; \}", "1:79: 'cleanup' function 'done' parameter has type 'void **' which is incompatible with type 'int **'"),
        // clang refuses, probe: j2d_cleanup_args
        ("static void done(int p) \{ \} int main(void) \{ int v __attribute__((cleanup(done))) = 3; return v; \}", "1:75: 'cleanup' function 'done' parameter has type 'int' which is incompatible with type 'int *'"),
        // clang refuses, probe: j2d_cleanup_args
        ("static void done(int *p, int q) \{ \} int main(void) \{ int v __attribute__((cleanup(done))) = 3; return v; \}", "1:83: 'cleanup' function 'done' must take 1 parameter"),
        // clang refuses, probe: j2d_cleanup_args
        ("static void done(void) \{ \} int main(void) \{ int v __attribute__((cleanup(done))) = 3; return v; \}", "1:74: 'cleanup' function 'done' must take 1 parameter"),
        // clang refuses, probe: j2d_cleanup_args
        ("static void done(); int main(void) \{ int v __attribute__((cleanup(done))) = 3; return v; \}", "1:67: 'cleanup' function 'done' must take 1 parameter"),
        // clang refuses, probe: j2d_cleanup_args
        ("int main(void) \{ int v __attribute__((cleanup(main))) = 3; return v; \}", "1:47: 'cleanup' function 'main' must take 1 parameter"),
        // clang refuses, probe: j2d_cleanup_args
        ("int g; int main(void) \{ int v __attribute__((cleanup(g))) = 3; return v; \}", "1:54: 'cleanup' argument 'g' is not a function"),
        // clang refuses, probe: j2d_cleanup_args
        ("static void (*fp)(int *); int main(void) \{ int v __attribute__((cleanup(fp))) = 3; return v; \}", "1:73: 'cleanup' argument 'fp' is not a function"),
        // clang refuses, probe: j2d_cleanup_args
        ("enum \{ E1 \}; int main(void) \{ int v __attribute__((cleanup(E1))) = 3; return v; \}", "1:60: 'cleanup' argument 'E1' is not a function"),
        // clang refuses, probe: j2d_cleanup_args
        ("int main(void) \{ int v __attribute__((cleanup(3))) = 3; return v; \}", "1:47: 'cleanup' argument is not a function"),
        // clang refuses, probe: j2d_cleanup_args
        ("int main(void) \{ int v __attribute__((cleanup(\"x\"))) = 3; return v; \}", "1:47: 'cleanup' argument is not a function"),
        // clang refuses, probe: j2d_cleanup_args
        ("static void done(int *p) \{ \} int main(void) \{ int v __attribute__((cleanup((done)))) = 3; return v; \}", "1:76: 'cleanup' argument is not a function"),
        // clang refuses, probe: j2d_cleanup_args
        ("static void done(int *p) \{ \} int main(void) \{ int v __attribute__((cleanup(done, done))) = 3; return v; \}", "1:68: 'cleanup' attribute takes one argument"),
        // clang refuses, probe: j2d_cleanup_args
        ("static void done(int *p) \{ \} int main(void) \{ int v __attribute__((cleanup)) = 3; return v; \}", "1:68: 'cleanup' attribute takes one argument"),
        // clang refuses, probe: j2d_cleanup_args
        ("int main(void) \{ int v __attribute__((cleanup(nosuch))) = 3; return v; \}", "1:47: use of undeclared identifier 'nosuch'"),
        // clang refuses, probe: j2d_cleanup_args
        ("static void done(int *p) \{ \} int v __attribute__((cleanup(nosuch))) = 3; int main(void) \{ return v; \}", "1:59: use of undeclared identifier 'nosuch'"),
        // clang refuses, probe: j2d_cleanup_args
        ("int v __attribute__((cleanup(a, b))) = 3; int main(void) \{ return v; \}", "1:30: use of undeclared identifier 'a'"),
        // clang refuses, probe: j2d_cleanup_args
        ("static void done(int *p) \{ \} int main(void) \{ int v __attribute__((aligned(3), cleanup(nosuch))) = 3; return v; \}", "1:88: use of undeclared identifier 'nosuch'"),
        // clang refuses, probe: j2d_cleanup_args
        ("int g; int main(void) \{ int v __attribute__((aligned(3), cleanup(g))) = 3; return v; \}", "1:46: requested alignment is not a power of 2")
    ])
    for (text in [
        "static void done(int *p) \{ \} int main(void) \{ int v __attribute__((cleanup(done))) = 3; return v; \}",
        "static void done(const int *p) \{ \} int main(void) \{ int v __attribute__((cleanup(done))) = 3; return v; \}",
        "static void done(void *p) \{ \} int main(void) \{ int v __attribute__((cleanup(done))) = 3; return v; \}",
        "static void done(int **p) \{ \} int main(void) \{ int *v __attribute__((cleanup(done))) = 0; return 0; \}",
        "static void done(int *p, ...) \{ \} int main(void) \{ int v __attribute__((cleanup(done))) = 3; return v; \}",
        "static int done(int *p) \{ return 0; \} int main(void) \{ int v __attribute__((cleanup(done))) = 3; return v; \}",
        "typedef int I; static void done(I *p) \{ \} int main(void) \{ int v __attribute__((cleanup(done))) = 3; return v; \}",
        "static void done(int *p) \{ \} int main(void) \{ const int v __attribute__((cleanup(done))) = 3; return v; \}",
        "enum E \{ EA \}; static void done(enum E *p) \{ \} int main(void) \{ unsigned v __attribute__((cleanup(done))) = 3; return v; \}",
        "static void done(int (*p)[]) \{ \} int main(void) \{ int v[2] __attribute__((cleanup(done))); return 0; \}",
        "static void done(int *p) \{ \} int main(void) \{ static int v __attribute__((cleanup(done))) = 3; return v; \}",
        "static void done(int *p) \{ \} int v __attribute__((cleanup(3))) = 3;"
    ]) {
        t |> equal(find(types_of(text), "the attribute 'cleanup', which acts outside the C-IR") >= 0 || !starts_with(types_of(text), "error"), true, text)
    }
}

[test(description = "an attribute argument clang rejects - a non-string where clang's parser wants a string literal, a wrong argument count, an alignment no power of two, an unknown TLS model, a nonnull or format index out of the parameters - is clang's error at clang's place")]
def test_attribute_errors_arguments(t : T?) {
    rejected_as_clang(t, [
        // clang refuses, probe: aligned_np2
        ("int g __attribute__((aligned(3))) = 5;", "1:22: requested alignment is not a power of 2"),
        // clang refuses, probe: j2b_aligned_zero
        ("int g __attribute__((__aligned__(0))) = 5;", "1:22: requested alignment is not a power of 2"),
        // clang refuses, probe: j2b_aligned_np2_local
        ("void f(void) \{ int g __attribute__((aligned(6))) = 5; \}", "1:37: requested alignment is not a power of 2"),
        // clang refuses, probe: j2b_aligned_np2_member
        ("struct S \{ int a __attribute__((aligned(3))); \};", "1:33: requested alignment is not a power of 2"),
        // clang refuses, probe: j2b_aligned_np2_param
        ("int f(int x __attribute__((aligned(3))));", "1:28: requested alignment is not a power of 2"),
        // clang refuses, probe: j2b_aligned_np2_tag
        ("struct S \{ int a; \} __attribute__((aligned(3)));", "1:36: requested alignment is not a power of 2"),
        // clang refuses, probe: aligned_str
        ("int g __attribute__((aligned(\"x\"))) = 5;", "1:30: 'aligned' attribute requires integer constant"),
        // clang refuses, probe: illformed_noarg
        ("int g __attribute__((aligned(1, 2))) = 5;", "1:22: 'aligned' attribute takes no more than 1 argument"),
        // clang refuses, probe: j2b_aligned_two_str
        ("int g __attribute__((aligned(\"x\", 2))) = 5;", "1:22: 'aligned' attribute takes no more than 1 argument"),
        // clang refuses, probe: j2b_two_errors (clang's parser reads every argument first)
        ("int g __attribute__((aligned(3), section(1))) = 5;", "1:42: expected string literal as argument of 'section' attribute"),
        // clang refuses, probe: j2b_two_parse_errors
        ("int g __attribute__((section(1), annotate(2))) = 5;", "1:30: expected string literal as argument of 'section' attribute"),
        // clang refuses, probe: j2b_after_string_spec_sema
        ("__attribute__((aligned(3))) int g __attribute__((section(1))) = 5;", "1:58: expected string literal as argument of 'section' attribute"),
        // clang refuses, probe: j2b_spec_then_after_errors
        ("__attribute__((section(1))) int g __attribute__((aligned(3))) = 5;", "1:24: expected string literal as argument of 'section' attribute"),
        // clang refuses, probe: j2b_two_sema_errors
        ("int g __attribute__((aligned(3), section)) = 5;", "1:22: requested alignment is not a power of 2"),
        // clang refuses, probe: annot_badarg
        ("__attribute__((annotate(3))) static int f(int x) \{ return x + 1; \}", "1:25: expected string literal as argument of 'annotate' attribute"),
        // clang refuses, probe: j2b_annot_ident_local
        ("void f(void) \{ int g __attribute__((annotate(g))) = 5; \}", "1:46: expected string literal as argument of 'annotate' attribute"),
        // clang refuses, probe: j2b_annot_noarg
        ("__attribute__((annotate)) static int f(int x) \{ return x + 1; \}", "1:16: 'annotate' attribute takes at least 1 argument"),
        // clang refuses, probe: j2b_annot_noarg_member
        ("struct S \{ int a __attribute__((annotate)); \};", "1:33: 'annotate' attribute takes at least 1 argument"),
        // clang refuses, probe: section_badarg
        ("int g __attribute__((section(3))) = 5;", "1:30: expected string literal as argument of 'section' attribute"),
        // clang refuses, probe: j2b_section_ident
        ("int g __attribute__((__section__(g))) = 5;", "1:34: expected string literal as argument of 'section' attribute"),
        // clang refuses, probe: j2b_section_noarg
        ("int g __attribute__((section)) = 5;", "1:22: 'section' attribute takes one argument"),
        // clang refuses, probe: tls_model_bad
        ("__thread int t __attribute__((tls_model(\"bogus\"))) = 4;", "1:41: tls_model must be \"global-dynamic\", \"local-dynamic\", \"initial-exec\" or \"local-exec\""),
        // clang refuses, probe: j2b_tls_model_ident
        ("__thread int g __attribute__((tls_model(g))) = 5;", "1:41: expected string literal as argument of 'tls_model' attribute"),
        // clang refuses, probe: format_badidx
        ("static void lg(const char *f, ...) __attribute__((format(printf, 3, 4)));", "1:51: 'format' attribute parameter 2 is out of bounds"),
        // clang refuses, probe: j2b_format_idx0
        ("static void lg(const char *f, ...) __attribute__((format(printf, 0, 2)));", "1:51: 'format' attribute parameter 2 is out of bounds"),
        // clang refuses, probe: j2b_format_first3
        ("static void lg(const char *f, ...) __attribute__((format(printf, 1, 3)));", "1:51: 'format' attribute parameter 3 is out of bounds"),
        // clang refuses, probe: j2b_format_first1
        ("static void lg(const char *f, ...) __attribute__((format(printf, 1, 1)));", "1:51: 'format' attribute parameter 3 is out of bounds"),
        // clang refuses, probe: j2b_format_def
        ("static void lg(const char *f, ...) __attribute__((format(printf, 2, 3))) \{ \}", "1:51: 'format' attribute parameter 2 is out of bounds"),
        // clang refuses, probe: nonnull_badidx
        ("static int f(int *p) __attribute__((nonnull(5)));", "1:37: 'nonnull' attribute parameter 1 is out of bounds"),
        // clang refuses, probe: j2b_nonnull_zero
        ("static int f(int *p) __attribute__((nonnull(0)));", "1:37: 'nonnull' attribute parameter 1 is out of bounds"),
        // clang refuses, probe: j2b_nonnull_void
        ("static int f(void) __attribute__((nonnull(1)));", "1:35: 'nonnull' attribute parameter 1 is out of bounds"),
        // clang refuses, probe: j2b_nonnull_fnptr
        ("static int (*fp)(int *p) __attribute__((nonnull(2)));", "1:41: 'nonnull' attribute parameter 1 is out of bounds"),
        // clang refuses, probe: j2b_nonnull_two
        ("static int f(int *p, int *q) __attribute__((nonnull(1, 3)));", "1:45: 'nonnull' attribute parameter 2 is out of bounds"),
        // clang refuses, probe: j2b_nonnull_def
        ("static int f(int *p) __attribute__((nonnull(2))) \{ return *p; \}", "1:37: 'nonnull' attribute parameter 1 is out of bounds")
    ])
}

[test(description = "an `aligned` argument clang folds as an integer constant expression - an enumerator, `sizeof`, a cast, a negative, a parenthesised or arithmetic one - is clang's error at clang's place when no power of two, past 2^32, no integer constant, or a name not declared yet")]
def test_attribute_errors_aligned_values(t : T?) {
    rejected_as_clang(t, [
        // clang refuses, probe: j2b_aligned_expr_np2
        ("int g __attribute__((aligned(1 + 2))) = 5;", "1:22: requested alignment is not a power of 2"),
        // clang refuses, probe: j2c_aligned_enum
        ("enum \{ A = 3 \}; int g __attribute__((aligned(A))) = 5;", "1:38: requested alignment is not a power of 2"),
        // clang refuses, probe: j2c_aligned_sizeof
        ("int g __attribute__((aligned(sizeof(int) * 3))) = 5;", "1:22: requested alignment is not a power of 2"),
        // clang refuses, probe: j2c_aligned_cast
        ("int g __attribute__((aligned((char)6))) = 5;", "1:22: requested alignment is not a power of 2"),
        // clang refuses, probe: j2c_aligned_neg
        ("int g __attribute__((aligned(-4))) = 5;", "1:22: requested alignment is not a power of 2"),
        // clang refuses, probe: j2c_aligned_zero_expr
        ("int g __attribute__((aligned(2 - 2))) = 5;", "1:22: requested alignment is not a power of 2"),
        // clang refuses, probe: j2c_aligned_paren
        ("int g __attribute__((aligned((3)))) = 5;", "1:22: requested alignment is not a power of 2"),
        // clang refuses, probe: j2c_aligned_toobig
        ("int g __attribute__((aligned(1LL << 33))) = 5;", "1:22: requested alignment must be 4294967296 bytes or smaller"),
        // clang refuses, probe: j2c_aligned_ullbig
        ("int g __attribute__((aligned(1ULL << 63))) = 5;", "1:22: requested alignment must be 4294967296 bytes or smaller"),
        // clang refuses, probe: j2c_aligned_ptr
        ("int g __attribute__((aligned((void *)8))) = 5;", "1:30: 'aligned' attribute requires integer constant"),
        // clang refuses, probe: j2c_aligned_member
        ("struct S \{ char c; int x __attribute__((aligned(2 + 1))); \};", "1:41: requested alignment is not a power of 2"),
        // clang refuses, probe: j2c_aligned_spec_expr
        ("__attribute__((aligned(5 - 2))) int g = 5;", "1:16: requested alignment is not a power of 2"),
        // clang refuses, probe: j2c_aligned_local_expr
        ("int f(void) \{ int g __attribute__((aligned(1 + 2))) = 5; return g; \}", "1:36: requested alignment is not a power of 2"),
        // clang refuses, probe: j2c_aligned_nonconst
        ("int h = 4; int g __attribute__((aligned(h))) = 5;", "1:41: 'aligned' attribute requires integer constant"),
        // clang refuses, probe: j2c_aligned_nonconst_bin
        ("int h = 4; int g __attribute__((aligned(h + 4))) = 5;", "1:41: 'aligned' attribute requires integer constant"),
        // clang refuses, probe: j2c_aligned_float
        ("int g __attribute__((aligned(4.0))) = 5;", "1:30: 'aligned' attribute requires integer constant"),
        // clang refuses, probe: j2c_aligned_comma
        ("int g __attribute__((aligned((2, 4)))) = 5;", "1:30: 'aligned' attribute requires integer constant"),
        // clang refuses, probe: j2b_aligned_ident
        ("int g __attribute__((aligned(g))) = 5;", "1:30: use of undeclared identifier 'g'"),
        // clang refuses, probe: j2c_aligned_undecl
        ("int g __attribute__((aligned(nosuch))) = 5;", "1:30: use of undeclared identifier 'nosuch'")
    ])
}

[test(description = "the neighbours clang accepts of the attribute errors still type")]
def test_attribute_errors_neighbours(t : T?) {
    let accepted = [
        "int g __attribute__((aligned(1))) = 5;", "int g __attribute__((aligned(3 - 1))) = 5;",
        "enum \{ A = 8 \}; int g __attribute__((aligned(A))) = 5;", "int g __attribute__((aligned(sizeof(int) * 2))) = 5;",
        "int g __attribute__((aligned((char)4))) = 5;", "int g __attribute__((aligned(1 << 30))) = 5;", "int g __attribute__((aligned(1u << 31))) = 5;",
        "enum \{ g0 = 16 \}; int g __attribute__((aligned(g0))) = 5;", "int g __attribute__((aligned())) = 5;",
        "int g __attribute__((aligned(-9223372036854775807LL - 1))) = 5;",
        "__thread int g __attribute__((tls_model(\"initial-\" \"exec\"))) = 5;", "__thread int g __attribute__((tls_model(\"global-dynamic\"))) = 5;",
        "__thread int g __attribute__((tls_model(\"local-dynamic\"))) = 5;", "int g __attribute__((aligned(0x10))) = 5;", "int g __attribute__((aligned(16u))) = 5;",
        "__attribute__((annotate(\"a\", 3))) static int f(int x) \{ return x + 1; \}",
        "int g __attribute__((section(\"x\" \"s\"))) = 5;", "void f(void) \{ static int g __attribute__((section(\"xs\"))) = 5; \}",
        "void f(void) \{ static int g __attribute__((no_sanitize(\"address\"))) = 5; \}",
        "void f(void) \{ static __thread int g __attribute__((tls_model(\"local-exec\"))) = 5; \}",
        "_Thread_local int g __attribute__((tls_model(\"initial-exec\"))) = 5;",
        "int f(int x __attribute__((weak)));", "typedef int I __attribute__((weak));",
        "int g = 5;\nvoid f(void) \{ extern int g __attribute__((weak)); \}",
        "static void lg(const char *f, ...) __attribute__((format(printf, 1, 2)));",
        "static void lg(const char *f) __attribute__((format(printf, 1, 0)));",
        "static void lg(const char *f) __attribute__((format(printf, 1, 2)));",
        "static int f(int *p) __attribute__((nonnull(1)));", "static int (*fp)(int *p) __attribute__((nonnull(1)));", "static int f(int *p, ...) __attribute__((nonnull(2)));",
        "static int f() __attribute__((nonnull(3)));", "static int (*a[2])(int *p) __attribute__((nonnull(2)));",
        "static void lg(const char *f) __attribute__((format(printf, 1, 3)));",
        "static void lg(const char *f, ...) __attribute__((format(printf, 1, 0)));",
        "int f(int r) \{ switch (r) \{ case 0: r = 1; __attribute__((fallthrough)); case 1: r += 3; \} return r; \}",
        "int f(int r) \{ switch (r) \{ case 0: \{ r = 1; __attribute__((fallthrough)); \} case 1: r += 3; \} return r; \}",
        "int f(int r) \{ switch (r) \{ case 0: r = 1; __attribute__((fallthrough)); ; case 1: r += 3; \} return r; \}",
        "int f(int r) \{ switch (r) \{ case 0: r = 1; __attribute__((fallthrough)); typedef int T; struct S \{ int a; \}; enum \{ EA = 2 \}; _Static_assert(1, \"x\"); int g(void); \{ \} case 1: r += 3; \} return r; \}",
        "int f(int r) \{ switch (r) \{ case 0: r = 1; __attribute__((fallthrough)); \{ case 2: r += 1; \} case 1: r += 3; \} return r; \}",
        "int f(int r) \{ int s = 0; switch (r) \{ case 0: switch (s) \{ case 0: r = 1; __attribute__((fallthrough)); \} case 1: r += 3; \} return r; \}",
        "int f(int r) \{ switch (r) \{ case 0: if (r) \{ r = 1; __attribute__((fallthrough)); \} else \{ r = 2; __attribute__((fallthrough)); \} case 1: r += 3; \} return r; \}",
        "int f(int r) \{ switch (r) \{ case 0: if (r) r = 1; else __attribute__((fallthrough)); default: r += 3; \} return r; \}",
        "int f(int r) \{ switch (r) \{ case 0: return 1; __attribute__((fallthrough)); case 1: r += 3; \} return r; \}",
        "int f(int r) \{ switch (r) \{ case 0: __attribute__((fallthrough)); case 1: r += 3; \} return r; \}"
    ]
    for (text in accepted) {
        t |> equal(starts_with(types_of(text), "error"), false, text)
    }
}

// function declarators returning a function or an array, each with clang 22.1.8's error: named and
// abstract, prototyped, variadic and unprototyped, through a typedef name (clang's `'T' (aka '...')`)
let private RETURNING_ROWS = fixed_array(
    ("int g(void)(int);", "error: t.c:1:6: function cannot return function type 'int (int)'"),
    ("int h(void)[3];", "error: t.c:1:6: function cannot return array type 'int[3]'"),
    ("typedef int F(int); F k(void);", "error: t.c:1:24: function cannot return function type 'F' (aka 'int (int)')"),
    ("int m(void)(void);", "error: t.c:1:6: function cannot return function type 'int (void)'"),
    ("int n(void)(int, ...);", "error: t.c:1:6: function cannot return function type 'int (int, ...)'"),
    ("typedef int T; void q(int (T)(void));", "error: t.c:1:27: function cannot return function type 'int (void)'"),
    ("int r(void)();", "error: t.c:1:6: function cannot return function type 'int ()'"),
    ("typedef int A[2]; A s(void);", "error: t.c:1:22: function cannot return array type 'A' (aka 'int[2]')"),
    ("typedef int T; void f(int (T)(int));", "error: t.c:1:27: function cannot return function type 'int (int)'"))

[test(description = "a function declarator returning a function or an array type is clang's error at its parameter list's `(`, the type spelled as clang spells it")]
def test_function_returning_function(t : T?) {
    for (row in RETURNING_ROWS) {
        t |> equal(types_of(row._0), row._1, row._0)
    }
}
