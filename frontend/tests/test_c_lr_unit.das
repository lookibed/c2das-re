options gen2
options stack = 262144
require dastest/testing_boost public
require strings
require daslib/strings_boost
require ../c_grammar.das
require ../c_dump.das
require ../c_defines.das
require ../pp_eval.das
require _preprocessed_headers
require daslib/fio

//! `frontend/c_grammar.das`'s unit entry `c_lr_unit` against `frontend/c_parser.das`'s `c_unit`:
//! every literal unit input of `test_c_parse_unit.das`, read as text with `T` a typedef name or
//! through the preprocessor as that file reads it, the trees dumped by `c_tree_dump` byte for byte,
//! the typedef-name table at the end, the side tables and each error's text and place.

// TEMPORARY: a generated copy of the literal inputs of `test_c_parse_unit.das` (that file exports no
// row table), the rows it reads as text with `T` a typedef name
let private TEXT_ROWS = fixed_array(
    "struct S \{ int a; char *b, c[3]; \} s; union U \{ int i; float f; \};",
    "struct B \{ unsigned a : 3, : 0; int : 2; signed b : 1; \};",
    "struct S \{ int a \}; struct T \{ int a; __extension__ int b, c \} t;", "struct U \{ int a; int \};", "struct W \{ int a: \};",
    "struct O \{ struct I \{ int x; \} i; union \{ int u; \}; __extension__ struct \{ int y; \}; \};",
    "struct S \{ int *p; unsigned :0; \};", "struct F; struct F *p; union U;", "struct V \{ int n; int a[]; \};",
    "struct C \{ int (*cb)(T, int); \};", "struct E \{\};", "struct P \{ __attribute__((packed)); int x; \};",
    "struct A \{ ; int a; _Static_assert(1, \"x\"); \};",
    "struct __attribute__((packed)) P \{ int a __attribute__((aligned(8))), __attribute__((x)) b; \} __attribute__((aligned(16)));",
    "struct Q \{ int a : 3 __attribute__((packed)); \} __attribute__((packed)) __attribute__((aligned(4))) q;",
    "struct __attribute__((a)) __attribute__((b)) R \{ int x, __attribute__((c)) __attribute__((d)) y __attribute__((e)); \} __attribute__((f));",
    "enum E \{ A, B = 2, C = B + 1, \} e;", "enum \{ X \};", "enum E; enum E e;",
    "enum __attribute__((packed)) E \{ A __attribute__((deprecated)) = 1, B \} __attribute__((aligned(4)));",
    "enum \{ T = sizeof(T), U = T \}; int x = T;", "struct s1 \{ T T; int z; \}; T after;", "enum \{ T = 5 \}; int q = T; T r;",
    "struct T \{ int a; \} s; T t;", "struct S \{ enum \{ T \} e; \} s; int x = T;", "void f(struct S \{ int a; \} x);",
    "void g(enum \{ T \} e, int a[T]); T y;", "struct S \{ const; \};", "struct S \{ int (*fp)(a); \};",
    "struct S \{ __attribute__((packed)) x; \};", "struct S \{ __attribute__((unused)) const; \};", "struct;", "enum = 1;",
    "struct S \{ int a \};", "struct S \{ int a;", "struct S \{ static int a; \};", "struct S \{ x; \};", "struct S \{ int a : ; \};",
    "struct S \{ int a, ; \};", "struct S \{ int a __asm__(\"x\"); \};", "struct S __attribute__((packed)) \{ int a; \};", "enum E \{ \};",
    "enum E \{ A B \};", "enum E \{ A = \};", "enum E \{ 1 \};", "enum E \{ A,, \};", "enum E \{ A", "int main(void) \{ return 0; \}",
    "static inline void f(int a) __attribute__((noinline)) \{ \{ a; \} \{\} \} int x;",
    "__extension__ int (*h(int a))(int) \{ return 0; \}", "int (f)(void) \{\}", "int f(void) \{\} int g(void) \{\}",
    "int f16(a, b) T a; int b; \{ return a + b; \}", "int f(a, b, c) register int a, b; int (c); \{\}",
    "int f(a) __attribute__((unused)) struct S \{ int x; \} a; \{\}", "int (*f(a))(int) int a; \{\}", "void f6(T T) \{ T = 2; \} T after;",
    "void f9(int T) \{ T = 4; \}", "int g(enum \{ T = 1 \} x, int y) \{ return sizeof(T) + y; \} T later;",
    "void f(int T) \{\} void g(int x) \{ sizeof(T); \}", "int T(void) \{ return 0; \} int y = T;",
    "int f(a) int a; __attribute__((x)) \{\}", "int (*f(int a))(b) \{\}", "int f(a) int g(b); \{\}", "int f(void) __asm__(\"g\") \{\}",
    "typedef int F(void) \{\}", "int a, f(void) \{\}", "int (*fp)(void) \{\}", "int f(void) int x; \{\}", "int f(void) \{ \{ return 0; \}",
    "int f(a) int a = 1; \{\}", "int f(a) static int a; \{\}", "int f(a) typedef int a; \{\}", "int f(a, b) int a; \{\}", "int f(a) \{\}",
    "int f(a) int c; \{\}", "int f(a) int a, a; \{\}", "int f(a) _Static_assert(1, \"\"); int a; \{\}", "int f(a) int a;",
    "int f(a) x; \{\}", "int f(a) int a __asm__(\"x\"); \{\}", "int f(a) int; int a; \{\}", "int f(a) struct S \{ int z; \}; int a; \{\}",
    "int f(a) enum \{ Q \}; int a; \{\}", ";; int x;; __extension__ ;", "__extension__ typedef long long ll; ll v;",
    "_Static_assert(1, \"m\");", "__attribute__((unused)); __attribute__((a)) __attribute__((b));", "", "int x; asm(\"nop\");",
    "__extension__ __asm__ volatile(\"\");", "asm(R\"(nop)\");", "asm(u8\"nop\");", "asm(L\"nop\");", "asm(\"a\" u8\"b\");",
    "const void *a = u8\"a\" L\"b\";", "const void *b = \"a\" u\"b\" U\"c\";", "const void *e = u\"a\" u8\"b\";",
    "const void *c = L\"a\" \"b\" L\"c\";", "const void *d = u8\"a\" \"b\" u8\"c\";", "const;", "static x(void) ++;", "struct S \{ const m; \};", "struct S \{ const x ++; \};", "struct S \{ const x : 3; \};", "struct S \{ const *p; \};", "struct S \{ const x y; \};", "struct S \{ const (x); \};", "struct S \{ const x[2] ++; \};", "struct S \{ const; int a; \};", "__attribute__((x)) x;",
    "__attribute__((unused)) const;", "int x; \}", "__attribute__((unused));", "int f(a);", "int f(a), g;", "int f(a) = 0;", ", 3000)}",
    "# 1 \"prog.c\"", "int f(a) int a[static 3]; \{\}", "void f(int (*p)(int q[*])) \{\}", "struct S \{ int a[const 3]; \};",
    "struct S \{ int a[*]; \};", "int f(a) int a[*]; \{\}", "void f(int a[3][*]) \{\}", "void f(int a[*]) \{\}",
    "void f(int (*a)[*]) \{\}", "void f(int [3][*]) \{\}",
    "int f(a) typeof(int) a; \{\}", "int f(a) _Alignas(8) int a; \{\}", "int f(a) _Atomic(int) a; \{\}",
    "int f(a) enum E \{ X \} a; \{\}", "int f(a) union U \{ int x; \} a; \{\}", "int f(a) const T a; \{\}",
    "int f(a) _Thread_local int a; \{\}", "int f(a) inline int a; \{\}",
    "int f(a) struct int a; \{\}", "int f(a) long long a; \{\}", "int f(a) __label__ a; \{\}", "int f(a) * a; \{\}",
    "int f(a) T; \{\}", "int f(a) volatile; int a; \{\}", "int f(a) enum \{ a \} b; \{\}",
    "f(a) b; \{\}", "int f(a) b; \{\}", "f(a) * b; \{\}", "int f(a) _Static_assert(1, \"m\"); \{\}", "int f(a) 5; \{\}",
    "int f(a) ... \{\}", "int f(a) \}", "f(a) __real__ a; \{\}", "int f(a) a", "int f(a) b", "int f(a)", "f(a)", "int f(a, b) int a; int b;", "f(a)(int) b; \{\}", "f(a)(int) int a; \{\}",
    "int f(a, b) int a; b; \{\}", "int f(a, b) int a; * b; \{\}", "int f(a, b) int a; __label__ b; \{\}",
    "int f(a, b) int a; struct S \{ int x; \} b; \{\}",
    "int f(a, b) int a; _Static_assert(1, \"m\"); \{\}", "int f(a, b) int a; 5; \{\}", "int f(a, b) int a; const; \{\}",
    "int f(a, b) int a; typeof(int) b; \{\}", "f(a, b) int a; b; \{\}",
    "static f(a) b; \{\}", "const f(a) * b; \{\}", "static f(a) _Static_assert(1, \"m\"); \{\}")

// TEMPORARY: the rows it reads through the preprocessor as `main.c`, a generated copy
let private SOURCE_ROWS = fixed_array(
    "#include \"list.h\"\n#define SQ(x) ((x) * (x))\n#define CAT(a, b) a ## b\nint CAT(sq, r)(node *n) ALIGNED(8);\nint sqr(node *n) \{ return SQ(n->key + 1); \}\n",
    "#define GEN(x) _Generic(x, int: 1)\nint v = GEN(2);\n", "list.h",
    "int f(void) \{\n    int s = 0;\n#pragma clang loop unroll(enable) unroll(full)\n    for (;;) break;\n    return s;\n\}\n",
    "int f(void) \{\n    int s = 0;\n#pragma unroll 4\n#pragma unroll 8\n    for (;;) break;\n    return s;\n\}\n",
    "int f(void) \{\n    int s = 0;\n#pragma clang loop unroll_count(0)\n    for (;;) break;\n    return s;\n\}\n",
    "int f(void) \{\n    int s = 0;\n#pragma unroll -1\n    for (;;) break;\n    return s;\n\}\n",
    "int f(void) \{\n    int s = 0;\n#pragma unroll 0\n    for (;;) break;\n    return s;\n\}\n",
    "int f(void) \{\n    int s = 0;\n#pragma unroll 1\n#pragma unroll 4\n    for (;;) break;\n    return s;\n\}\n",
    "int f(void) \{\n    int s = 0;\n#pragma GCC unroll 4\n    for (;;) break;\n    return s;\n\}\n",
    "int f(void) \{\n    int s = 0;\n#pragma GCC unroll\n    for (;;) break;\n    return s;\n\}\n",
    "int f(void) \{\n    int s = 0;\n#pragma unroll(4)\n    for (;;) break;\n    return s;\n\}\n",
    "int f(void) \{\n    int s = 0;\n#pragma unroll(4\n    for (;;) break;\n    return s;\n\}\n",
    "int f(void) \{\n    int s = 0;\n#pragma unroll 4 x\n    for (;;) break;\n    return s;\n\}\n",
    "int f(void) \{\n    int s = 0;\n#pragma nounroll 4\n    for (;;) break;\n    return s;\n\}\n",
    "int f(void) \{\n    int s = 0;\n#pragma nounroll_and_jam x\n    for (;;) break;\n    return s;\n\}\n",
    "int f(void) \{\n    int s = 0;\n#pragma unroll_and_jam 4\n#pragma nounroll_and_jam\n    for (;;) break;\n    return s;\n\}\n",
    "int f(void) \{\n    int s = 0;\n#pragma clang loop vectorize(bogus)\n    for (;;) break;\n    return s;\n\}\n",
    "int f(void) \{\n    int s = 0;\n#pragma clang loop interleave(full)\n    for (;;) break;\n    return s;\n\}\n",
    "int f(void) \{\n    int s = 0;\n#pragma clang loop distribute(full)\n    for (;;) break;\n    return s;\n\}\n",
    "int f(void) \{\n    int s = 0;\n#pragma clang loop pipeline(enable)\n    for (;;) break;\n    return s;\n\}\n",
    "int f(void) \{\n    int s = 0;\n#pragma clang loop vectorize_predicate(assume_safety)\n    for (;;) break;\n    return s;\n\}\n",
    "int f(void) \{\n    int s = 0;\n#pragma clang loop unroll\n    for (;;) break;\n    return s;\n\}\n",
    "int f(void) \{\n    int s = 0;\n#pragma clang loop unroll(enable\n    for (;;) break;\n    return s;\n\}\n",
    "int f(void) \{\n    int s = 0;\n#pragma clang loop\n    for (;;) break;\n    return s;\n\}\n",
    "int f(void) \{\n    int s = 0;\n#pragma clang loop 1\n    for (;;) break;\n    return s;\n\}\n",
    "int f(void) \{\n    int s = 0;\n#pragma clang loop bogus(enable)\n    for (;;) break;\n    return s;\n\}\n",
    "int f(void) \{\n    int s = 0;\n#pragma clang loop vectorize_width(scalable) vectorize_width(4)\n    for (;;) break;\n    return s;\n\}\n",
    "int f(void) \{\n    int s = 0;\n#pragma clang loop unroll(disable) unroll_count(4)\n    for (;;) break;\n    return s;\n\}\n",
    "int f(void) \{\n    int s = 0;\n#pragma clang loop unroll(full) unroll_count(4)\n    for (;;) break;\n    return s;\n\}\n",
    "int f(void) \{\n    int s = 0;\n#pragma clang loop vectorize(disable) vectorize_width(4)\n    for (;;) break;\n    return s;\n\}\n",
    "int f(void) \{\n    int s = 0;\n#pragma clang loop vectorize(enable) vectorize_width(4) interleave(enable) interleave_count(2)\n    for (;;) break;\n    return s;\n\}\n",
    "int f(void) \{\n    int s = 0;\n#pragma unroll 4\n#pragma clang loop unroll_count(4)\n    for (;;) break;\n    return s;\n\}\n",
    "int f(void) \{\n    int s = 0;\n#pragma nounroll\n#pragma unroll 4\n    for (;;) break;\n    return s;\n\}\n",
    "int f(void) \{\n    int s = 0;\n#pragma clang loop unroll_count(4) unroll(enable)\n    for (;;) break;\n    return s;\n\}\n",
    "int f(void) \{\n    int s = 0;\n#pragma clang loop unroll_count(2147483648)\n    for (;;) break;\n    return s;\n\}\n",
    "int f(void) \{\n    int s = 0;\n#pragma unroll 2147483648\n    for (;;) break;\n    return s;\n\}\n",
    "int f(void) \{\n    int s = 0;\n#pragma clang loop vectorize(enable) unroll(enable),\n    for (;;) break;\n    return s;\n\}\n",
    "int f(void) \{\n    int s = 0;\n#pragma clang loop pipeline(disable) pipeline_initiation_interval(2)\n    for (;;) break;\n    return s;\n\}\n",
    "int f(void) \{\n    int s = 0;\n#pragma clang loop distribute(enable) distribute(disable)\n    for (;;) break;\n    return s;\n\}\n",
    "int f(void) \{\n    int s = 0;\n#pragma clang loop vectorize(assume_safety) interleave(assume_safety) vectorize_predicate(enable) distribute(enable) pipeline_initiation_interval(4)\n    for (;;) break;\n    return s;\n\}\n",
    "int f(void) \{\n    int s = 0;\n    _Pragma(\"unroll 4\") _Pragma(\"unroll 8\")\n    for (;;) break;\n    return s;\n\}\n",
    "int f(void) \{\n    int s = 0;\n    _Pragma(\"clang loop unroll_count(0)\")\n    for (;;) break;\n    return s;\n\}\n",
    "int f(void) \{ int s = 0;\nl:\n#pragma unroll\n for (;;) break;\n if (s)\n#pragma unroll\n for (;;) break;\n#pragma nounroll\n#pragma clang loop vectorize(enable)\n while (s) s--;\n#pragma unroll 2\n do s++; while (s < 3);\n return s; \}\n",
    "#pragma clang loop unroll(enable)\nint x;\n", "int f(void) \{ int s = 0;\n#pragma clang loop unroll(enable)\n s++; return s; \}\n",
    "int f(void) \{ int s = 0;\n#pragma nounroll\n#pragma clang loop unroll(enable)\n s++; return s; \}\n",
    "int f(void) \{ int s = 0;\n _Pragma(\"unroll\") s++; return s; \}\n", "int f(void) \{\n#pragma unroll\n\}\n",
    "struct S \{ int a;\n#pragma unroll\n\};\n", "int f(int s) \{ return s +\n   #pragma unroll\n 1; \}\n", "a5_pack_after_rparen.c",
    "e1_leftover_declares.c", "x1_pack_then_pragma_operand.c", "k04_pushmacro_paren_from_macro.c", "l1_fpcontract_on_junk.c",
    "l2_fpcontract_on_junk_macro.c", "k16_fenvround_mode_junk_macro.c", "d1_fenv_pragma.c", "d2_fenv_mode_pragma.c",
    "b2_pushmacro_pragma_str.c", "f1_popmacro_pragma_str.c", "c2_gccwarn_str_pragma.c", "f2_gccerror_str_pragma.c",
    "k06_message_str_pack.c", "m1_message_bare.c", "a6_pack_once.c", "a8_pack_message.c", "a10_pack_gccwarn.c", "a12_pack_pushmacro.c",
    "a15_pack_macro_ends_pragma_line.c", "k05_pushmacro_ppinner.c", "k08_message_ppinner.c", "k19_pack_macro_well_formed.c",
    "m2_nested_pack_stops_in_macro.c", "m3_Pragma_pack_stops_in_macro.c", "m4_nested_written_stops_in_macro.c", "a1_pack_push.c",
    "a2_pack_4_then_pragma.c", "a3_pack_pragma_then_4.c", "a4_pack_push_comma.c", "a11_pack_stdc.c", "a13_pack_in_func.c",
    "a14_pack_macro_junk_no_pragma.c", "a16_pack_push_eof.c", "e2_leftover_in_func_nopragma.c", "k17_Pragma_outer_pack_inner.c",
    "n16_annotation_leftover_in_struct.c", "#define foo bar\n#pragma pack(foo)\nint x;\n", "#define foo\n#pragma pack(foo)\nint x;\n",
    "#define push bar\n_Pragma(\"pack(push)\") _Pragma(\"pack(4)\") _Pragma(\"pack(pop)\") int e;\n",
    "#define foo bar\n_Pragma(\"pack(foo)\") int x;\n", "#define foo bar\n#pragma pack(foo) junk\nint x;\n",
    "#define foo bar\n#pragma pack(foo, 4)\nint x;\n", "#define foo bar\n#pragma pack(push, 4 foo)\nint x;\n",
    "#define foo +\n#pragma pack(foo)\nint x;\n", "#define G() bar\n#pragma pack(G())\nint x;\n",
    "#define G(a) bar\n#pragma pack(G(1))\nint x;\n", "#define bar bar\n#pragma pack(bar)\nint x;\n",
    "#define foo \"s\"\n#pragma pack(foo)\nint x;\n", "#define P(x) _Pragma(#x)\n#define foo bar\nP(pack(foo)) int x;\n",
    "#define foo bar\nstruct S \{ int a;\n#pragma pack(foo)\n int b; \};\n", "#define foo bar\nvoid f(void) \{\n#pragma pack(foo)\n\}\n",
    "#define foo bar\n#define baz foo\n#pragma pack(baz)\nint x;\n", "#define F(a) a\n#pragma pack(F(bar))\nint x;\n",
    "#define foo 4 bar\n#pragma pack(foo)\nint x;\n", "#define foo push bar\n#pragma pack(foo)\nint x;\n",
    "#define foo bar )\n#pragma pack(foo\nint x;\n", "#define bar(x) x\n#define foo bar\n#pragma pack(foo)\nint x;\n",
    "#define foo __FILE__\n#pragma pack(foo)\nint x;\n",
    "void f(void) \{ if (1)\n#pragma pack(2)\n;\}\nstruct S \{ char c;\n#pragma pack(2)\n\};\nvoid g(void) \{ l: \}\n",
    "#pragma align=natural\nstruct T \{ char a;\n#pragma align=natural\nint b; \};\nvoid f(int y) \{\n#pragma align=natural\nint z = 1;\n#pragma align=natural\n z++;\n if (y)\n#pragma align=natural\n ;\n\}\n",
    "static\n#pragma align=natural\nint x;\n", "int g(int a,\n#pragma align=natural\n int b);\n",
    "int h(void) \{ return 1 +\n#pragma align=natural\n 2; \}\n", "struct S \{ int a;\n#pragma STDC FENV_ROUND FE_UPWARD\n int b; \};\n",
    "struct S \{ int a;\n#pragma STDC FP_CONTRACT ON\n int b; \};\n",
    "void f(void) \{\n#pragma STDC FP_CONTRACT ON\n#pragma STDC FENV_ROUND FE_UPWARD\n\}\n",
    "void f(void) \{ int x = 0;\n#pragma STDC FENV_ACCESS ON\n\}\n", "void f(void) \{ int x = 0;\n#pragma STDC FP_CONTRACT ON\n\}\n",
    "int x = 1 +\n#pragma pack(foo)\n2;\n", "int x = 1 +\n#pragma STDC FP_CONTRACT ON\n#pragma pack(1)\n2;\n",
    "int x = 1 +\n#pragma pack(1)\n#pragma STDC FP_CONTRACT ON\n2;\n", "int a = 1 ? 2\n#pragma pack(1)\n:: 3;\n",
    "int a = 1 +\n#pragma pack(1)\n",
    "#pragma ms_struct on\nvoid f(int y) \{\n#pragma ms_struct off\nint z = 1;\n#pragma ms_struct on\n z++;\n if (y)\n#pragma ms_struct off\n ;\nl:\n#pragma ms_struct on\n z++;\n\}\n",
    "struct S \{ char a : 4;\n#pragma ms_struct on\n int b : 4; \};\n", "int f(int a) \{ return a +\n#pragma ms_struct on\n 1; \}\n",
    "int f(\n#pragma ms_struct on\n int a);\n", "static\n#pragma ms_struct on\n int x;\n",
    "void f(void) \{\nl:\n#pragma ms_struct on\n\}\n",
    "struct S \{ int a;\n#pragma options align=natural\n int b; \};\nvoid g(void) \{\n#pragma options align=reset\n\}\n",
    "n03_pack_between_specifiers.c", "n04_pack_in_struct_body.c", "n05_pack_in_param_list.c", "n06_pack_after_lbrace.c",
    "n07_pack_before_rbrace.c", "n08_pack_after_label.c", "n09_two_annotations_macro.c", "n13_pack_in_struct_via_Pragma.c",
    "n15_pack_in_func_stmt_position.c", "p01_pack_Pragma_between_specifiers.c", "p02_pack_Pragma_in_param_list.c",
    "p03_pack_specs_applies.c", "p06_pack_member_specifiers.c", "p08_pack_after_type_in_param.c", "p09_pack_in_cast.c",
    "l3_pack_in_expr.c", "l4_pack_in_init.c", "n01_pack_Pragma_in_expr.c", "n02_pack_Pragma_in_init.c", "n08b_pack_after_label_rbrace.c",
    "n09b_two_annotations_in_expr.c", "n10_annotation_in_macro_arg.c", "n11_stdc_Pragma_in_expr.c", "n12_stdc_in_param_list.c",
    "n14_pack_stmt_middle.c", "p04_pack_in_declarator.c", "p05_pack_before_eq.c", "p07_stdc_between_specifiers.c",
    "p10_fenvround_in_expr.c", "p11_pack_after_struct_kw.c", "int a = 1 @ 2;\n", "#define AT @\nint b = AT;\n",
    "#define ID(x) x\nint c = ID(@);\n", "#define AT @\n#define ID(x) x\nint d = ID(AT);\n", "int e = 1 ` 2;\n", "int f = 1 \\ 2;\n",
    "void s1(void) \{ @; \}\n", "void s2(void) \{ int x; x = 1 @ 2; \}\n", "int f(int);\nvoid s3(void) \{ f(@); \}\n",
    "int f(int);\nvoid s4(void) \{ f(1 @); \}\n", "int @ d1;\n", "#define AT @\nint *AT d2;\n", "int i1 = \{ @ \};\n",
    "int i2 = \{ 1 @ \};\n", "int s5(void) \{ return @; \}\n", "void s7(void) \{ if (@) ; \}\n", "void s10(void) \{ int z @; \}\n",
    "int a2[@];\n", "@\n", "int s1(int x) \{ return x @; \}\n", "void s2(void) \{ for (;;) \{ break @; \} \}\n",
    "void s3(void) \{ for (;;) \{ continue @; \} \}\n", "void s4(void) \{ l: goto l @; \}\n", "void s5(void) \{ do ; while (0) @ \}\n",
    "int g(int @);\n", "int f(int, int);\nvoid s8(void) \{ f(1, `); \}\n", "int a = 1 \x01 2;\n", "int a = 1 \x7F 2;\n",
    "#define C \x01\nint a = C;\n", "#define ID(x) x\nint a = ID(\x01);\n", "int a = \x01;\n", "\x01\n", "int a \x1B = 1;\n",
    "int a = 1 # 2;\n", "int a = # ;\n", "#define H #\nint a = H;\n", "#define ID(x) x\nint a = ID(#);\n", "int a = 1 ## 2;\n",
    "#define ID(x) x\nint a = ID(##);\n", "#define HH # ## #\nint a = HH;\n", "int x; # \n", "void f(void) \{ # ; \}\n", "int x %: 1;\n",
    "int x %:%: 1;\n", "int a = 'x;\n", "int a = \"x;\n", "#define Q 'x\nint a = Q;\n", "#define Q \"x\nint a = Q;\n", "int a = 1 'x;\n",
    "char *s = \"abc\n;\n", "void f(void) \{ 'a ; \}\n", "int a = '';\n", "int \\U00110000 = 1;\n", "int a = \\U00110000;\n",
    "int \\U0010FFFF = 1;\n", "int a = \\U0010FFFF;\n", "int a = \\\\U00110000;\n", "#define X 1\nint a = X @;\n",
    "#define XX 12345\nint a = XX @;\n", "#define TWO 1 + 2\nint a = TWO @;\n", "#define F(x) x\nint a = F(1) @;\n",
    "#define FOO(x) x\nint a = FOO(1) @;\n", "#define F(x) x\nint a = F( 12345 ) @;\n", "#define G(x) (x)\nint a = G(1) @;\n",
    "#define F(x) x\nint a = F(\n  1\n  ) @;\n", "#define X 1\nint f(void) \{ return X @; \}\n",
    "#define X 1\nvoid f(void) \{ int x; x = X @ 2; \}\n", "#define X 1\nint a = X\n@;\n", "#define AT @\nint a = 1 AT;\n",
    "#define X 1\n#define AT @\nint a = X AT;\n", "#define END 1 @\nint a = END;\n", "#define F(x) x\nint a = F(1 @);\n",
    "#define F(x) x\n#define X 1\nint a = F(X) @;\n", "#define V int z\nvoid f(void) \{ V @; \}\n",
    "#define F(x, y) x y\nint a = F(1, @);\n", "struct S \{ int a; @ \};\n", "struct S \{ int a @; \};\n", "enum E \{ A, @ \};\n",
    "enum E \{ A @ \};\n", "int a[1 @];\n", "int b = (int @)1;\n", "void f(int x) \{ if (x @) ; \}\n",
    "void f(int x) \{ switch (x) \{ case 1 @: ; \} \}\n", "int c = sizeof(@);\n", "void f(void) \{ while (@) ; \}\n",
    "int d = 1 ? @ : 2;\n", "typedef int T @;\n", "void f(void) \{ int x = 1 @ \}\n", "int f(int a, @);\n",
    "void f(void) \{ for (int i = 0 @; ;) ; \}\n", "struct S \{ int a : 1 @; \};\n", "int e = (1 @);\n", "void f(void) \{ @ \}\n",
    "void f(void) \{ x: @ \}\n", "enum E \{ A = 1 @ \};\n", "void f(int x) \{ switch (x) \{ default @: ; \} \}\n",
    "void f(int i) \{ for (i = 0 @; ;) ; \}\n", "void f(void) \{ for (;1 @;) ; \}\n", "void f(void) \{ for (;;1 @) ; \}\n",
    "void f(int x) \{ switch (x) \{ case 1 ... 2 @: ; \} \}\n", "struct S \{ int a, @; \};\n",
    "void f(void) \{ for (int i = 0, j @; ;) ; \}\n", "enum E \{ A, B @ \};\n",
    "#define X 1\nvoid f(int x) \{ switch (x) \{ case X @: ; \} \}\n", "struct S \{ int @; \};\n", "__attribute__((@)) int x;\n",
    "__attribute__((aligned(@))) int x;\n", "int x __attribute__((unused, @));\n", "__attribute__((deprecated(\"a\" @))) int x;\n",
    "struct __attribute__((@)) S \{ int a; \};\n", "__attribute__((\x01)) int x;\n", "__attribute__((#)) int x;\n",
    "#define Q \"\n__attribute__((Q)) int x;\n", "__attribute__((aligned((1 @)))) int x;\n", "__attribute__((aligned(1 + @))) int x;\n",
    "__attribute__((unused @)) int x;\n", "__attribute__((aligned(1),@)) int x;\n", "__attribute__(( (@) )) int x;\n",
    "__attribute__((deprecated(@))) int x;\n", "__attribute__((__section__(@))) void f(void);\n",
    "__attribute__((deprecated(\"a\", @))) int x;\n", "__attribute__((enable_if(1, @))) void f(void);\n",
    "__attribute__((section(\"a\", @))) int x;\n", "__attribute__((format(printf @))) void f(const char*, ...);\n",
    "__attribute__((vec_type_hint(@))) void f(void);\n", "__attribute__((availability(@))) void f(void);\n",
    "__attribute__((availability(macos, @))) void f(void);\n", "__attribute__((availability(macos, introduced=@))) void f(void);\n",
    "__attribute__((availability(macos, message=@))) void f(void);\n",
    "__attribute__((availability(macos, replacement=@))) void f(void);\n",
    "__attribute__((availability(macos, introduced=10.4 @))) void f(void);\n",
    "__attribute__((availability(macos, strict @))) void f(void);\n", "__attribute__((availability(macos @))) void f(void);\n",
    "__attribute__((aligned)) int x @;\n", "const @ int x;\n", "void f(void) \{ const @ \}\n", "__attribute__((aligned)) @ int x;\n",
    "struct S \{ const @; \};\n", "int a = sizeof(const @);\n", "int b = (const @)1;\n", "typeof(const @) x;\n", "void f(const @);\n",
    "struct T \{ int a; \}; int a = __builtin_offsetof(const @, a);\n", "int a = __builtin_types_compatible_p(int, const @);\n",
    "int f(a) const @ int a; \{ return a; \}\n", "#define F(a) a\n#define O F(\nint x = O 1) @\n",
    "#define F(a) a\n#define O F(\n#define P O\nint x = P 1) @\n", "#define F(a) a\n#define O(b) F(b\nint x = O(1)) @\n",
    "#define F(a) a\n#define O F(\nvoid f(void) \{ int x = O 1) @ \}\n", "#define F(a) a\n#define OBJ F(1)\nint x = OBJ @\n",
    "#define F(a) a\n#define G(a) F(a)\nint x = G(1) @\n", "struct S \{ int a; \} @\n", "union U \{ int a; \} @\n", "enum E \{ A \} @\n",
    "void f(void) \{ struct S \{ int a; \} @ \}\n", "struct T \{ struct S \{ int a; \} @ \};\n",
    "struct S \{ int a; \} __attribute__((packed)) @\n", "typedef struct \{ int a; \} @\n", "int a = sizeof(struct \{ int a; \} @);\n",
    "void f(struct S \{ int a; \} @);\n", "int b = (enum \{ A \} @)1;\n", "_Static_assert(1, \"x\") @\n",
    "void f(void) \{ _Static_assert(1, \"x\") @ \}\n", "struct T \{ _Static_assert(1, \"x\") @ \};\n", "_Static_assert(1 @, \"x\");\n",
    "void f(void) \{ __asm__(\"nop\") @ \}\n", "void f(void) \{ __asm__ volatile (\"nop\" : : ) @ \}\n", "int f(void) @\n",
    "void g(void) \{ \} int f(int a) @\n", "typedef int f(void) @\n", "extern int f(int) @\n", "int f(void) __attribute__((noinline)) @\n",
    "int (*f(void))(void) @\n", "int f(a) @ int a; \{ return a; \}\n", "int f(a) int a; @ \{ return a; \}\n",
    "int f(a, b) int a; @ int b; \{ return a; \}\n", "int f(void) asm(\"g\") @\n", "int x, f(void) @\n",
    "void g(void) \{ int f(void) @ \}\n", "struct S \{ int a; \} const @\n", "void f(void) \{ asm goto (\"nop\" : : : : l); l: ; @ \}\n",
    "void f(void) \{ asm goto (\"nop\" : : : : l @); l: ; \}\n", "void f(void) \{ asm goto (\"nop\" : : : : @); l: ; \}\n",
    "void f(void) \{ asm goto (\"nop\" : : : : l) @ l: ; \}\n", "void f(void) \{ asm goto (\"nop\" : : : : l, m); l: m: ; \}\n",
    "void f(void) \{ asm volatile goto inline (\"nop\" : : : : l); l: ; \}\n", "void f(void) \{ asm goto (\"nop\"); \}\n",
    "void f(void) \{ asm goto (\"nop\" : : : : l); l: ; \}\nvoid g(void) \{ _Atomic(int) x; \}\n",
    "struct S \{ int a; \} s; int b = s.@;\n", "struct S \{ int a; \} *p; int b = p->@;\n",
    "struct S \{ int a; \}; int c = __builtin_offsetof(struct S, @);\n",
    "struct S \{ int a; \}; int c = __builtin_offsetof(struct S, a.@);\n",
    "struct S \{ int a; \}; int c = __builtin_offsetof(struct S @, a);\n", "void f(void) \{ goto @; \}\n",
    "void f(void *q) \{ goto *@; \}\n", "void f(void *q) \{ goto *q @ \}\n", "struct S \{ int a; \} s = \{ .@ = 1 \};\n",
    "struct S \{ int a; \} s = \{ .a @ 1 \};\n", "int f(a, @) int a; \{ return a; \}\n",
    "void g(void) \{ int x; __asm__(\"nop\" : [@] \"=r\" (x)); \}\n", "void g(void) \{ int x; __asm__(\"nop\" : \"=r\" @ (x)); \}\n",
    "void g(void) \{ int x; __asm__(\"nop\" : [o] @ \"=r\" (x)); \}\n", "void g(void) \{ __asm__(\"nop\" : : : @); \}\n",
    "void g(void) \{ __asm__(\"nop\" ::: \"memory\", @); \}\n", "void g(void) \{ __asm__ @ (\"nop\"); \}\n",
    "void g(void) \{ __asm__ volatile (@); \}\n", "_Static_assert(1, @);\n", "int x asm(@);\n",
    "struct S \{ int a; \}; int c = __builtin_offsetof(@, a);\n", "int x = __builtin_types_compatible_p(int, @);\n",
    "int x = __builtin_types_compatible_p(int @, int);\n", "__attribute__ @ int x;\n", "__attribute__(@) int x;\n",
    "__attribute__((vec_type_hint(int @))) void f(void);\n", "struct @ x;\n", "union @ \{ int a; \} u;\n", "enum @ \{ A \} e;\n",
    "void f(int (@));\n", "int a = sizeof(int (@));\n", "void f(int (*)(@));\n", "__asm__(@);\n", "__asm__ @ (\"nop\");\n",
    "__asm__(\"nop\" @);\n", "__asm__(\"nop\") @\n", "__asm__(L\"nop\" @);\n", "__asm__ inline(\"\");\n", "__asm__ goto(\"\");\n",
    "__asm__(\"nop\");\n", "")

// definitions whose body's scope reads the parameters: a parameter shadowing the typedef `T` used
// as a name and as a type, a declarator returning a function pointer whose own parameter list is
// the definition's, a parameter named as the function, a nested prototype's names, old-style lists
// typing with a typedef name, attributes and asm labels around a definition, a nested definition
let private DEFINITION_ROWS = fixed_array(
    "void f(int T) \{ T = 4; \}", "void f(int T) \{ T x; \}", "void f(int T) \{ T = 4; \} T y;",
    "int (*f(int T))(int U) \{ T = 1; return 0; \} T y;", "int (*f(int T))(int U) \{ U u; return 0; \}",
    "int (*f(int T))(int U) \{ T = 1; \} U v;", "int f(int f) \{ return f; \}", "void f(int x) \{ int x; x = 1; \}",
    "void f(void) \{ int g(void) \{ return 0; \} \}", "static inline int f(int a) __attribute__((noinline)) \{ return a; \}",
    "int f(int a) __asm__(\"g\") \{ return a; \}", "__extension__ int f(void) \{ return 0; \}",
    "int f(void) \{ return 0; \} int g(void) \{ return f(); \}", "T f(T x) \{ return x; \} T y;",
    "void f(enum \{ T \} e) \{ T; \} T z;", "int f(a, b) int a; T b; \{ return a + b; \}", "int f(a) register T a; \{ return a; \}",
    "int f(T) int T; \{ return T; \}", "int f(a) int a; \{ int a; return a; \}", "void f(int n, int a[n]) \{ \}",
    "void f(int a[static 3]) \{\}", "int f(int (*g)(int T)) \{ T x; return 0; \}", "void f(void) \{ struct T \{ int a; \} s; T t; \}",
    "int f(void) \{ return 0; \}\}", "int f(a, b) int b, a; \{ return a; \}",
    "int f(a) int a; int f(b);", "void f(void) \{ \{ T x; \} \} T y;", "void f(int a) \{ if (a) \{ typedef int U; U u; \} \}",
    "int f(void) \{ return (\{ int T = 1; T; \}); \} T y;", "void f(void) \{ l: ; goto l; \}", "int f(void) __attribute__((a)) __attribute__((b)) \{ return 0; \}",
    "void f(int T, T x) \{ \}", "void f(int a, ...) \{ \}", "void (*f(void))(void) \{ return 0; \}", "int x, f(void) \{ \}")

// external declarations at file scope through the preprocessor: floating-point, pack, align and
// ms_struct pragmas before declarations and definitions, their refusals, file-scope asm, empty
// declarations and `_Static_assert`; malformed old-style definitions - a body statement without its
// `;`, an error in the declaration list or at the body's first token - and a stray `)` or `]` at a
// body's first token
let private FILE_ROWS = fixed_array(
    "#pragma STDC FP_CONTRACT ON\nint x;\nvoid f(void) \{ \}\n",
    "#pragma float_control(push)\n#pragma float_control(precise, off)\nvoid f(void) \{ \}\n#pragma float_control(pop)\nint y;\n",
    "#pragma float_control(pop)\nint x;\n", "#pragma pack(1)\nstruct S \{ char c; int i; \};\n#pragma pack()\n",
    "#pragma clang fp eval_method(double)\n#pragma clang fp reassociate(on)\nint x;\n",
    "#pragma STDC FENV_ACCESS ON\n#pragma float_control(precise, off)\nint x;\n", "#pragma ms_struct on\nstruct S \{ int a; \};\n",
    "#pragma options align=packed\nstruct S \{ int a; \};\n#pragma options align=reset\n", "int x;\n#pragma unroll 4\n",
    "#pragma STDC FP_CONTRACT OFF\nvoid f(void) \{\n#pragma STDC FP_CONTRACT ON\n\}\n", "_Pragma(\"pack(1)\") int a; _Pragma(\"STDC FP_CONTRACT ON\")\n",
    "asm(\"nop\")\n", "__asm__ (\"a\" @);\n", "asm @;\n", "asm(\"x\") @\n", "_Static_assert(1);\n", "_Static_assert(0, \"m\") @\n",
    "; ; __extension__ ;\n", "__extension__ __extension__ int x;\n", "#pragma float_control(except, on)\nint x;\n",
    "#pragma clang fp contract(fast)\nint f(void) \{ return 0; \}\n#pragma STDC FP_CONTRACT DEFAULT\nint g(void) \{ return 1; \}\n",
    "int f(void) \{ return 0; \} @\n", "int f(a) int a @\n", "int f(a) int a; @\n", "int f(void) \{ return 0; \n",
    "int f(a) int a; \{ return a \}\n", "int f(a) int a; \{ a = 1 \}\n", "int f(a) int a; \{ \}\n", "int f(a) int a \{ return a; \}\n",
    "int f(a) int ; \{ return a; \}\n", "int f(a) int a; \{ ) \}\n", "int f(a, b) int a; int b; \{ return a + b \}\n",
    "int f(a) int a; \{ int x = a return x; \}\n", "int f(a) int a; \{ return a \} int g(void) \{ return 0; \}\n",
    "int f(a) int a; \{ if (a) return a \}\n", "int f(a) int a; \{ \{ return a \} \}\n", "int (f)(a) int a; \{ return a \}\n",
    "typedef int T; T f(a) T a; \{ return a \}\n", "int f(a) int a; \{ ( \}\n", "int f(a) int a; \{ ] \}\n",
    "int f(int a) \{ ) \}\n", "int f(int a) \{ ] \}\n")

// the rows `test_c_parse_unit.das` builds by interpolation - the record nesting bound and long
// chains - built the same way
def private built_rows() : array<string> {
    return <- [
        "{repeat("struct\{", 256)}int x;{repeat("\}a;", 256)}", "{repeat("struct\{", 257)}int x;{repeat("\}a;", 257)}",
        "{repeat("struct\{int(*f)(", 127)}int{repeat(");\}", 127)}s;", "{repeat("struct\{int(*f)(", 128)}int{repeat(");\}", 128)}s;",
        "{repeat("struct\{int f(", 128)}int{repeat(");\}", 128)}s;", "{repeat("struct\{", 3000)}",
        "{repeat("union\{struct\{int(*f)(", 3000)}", "{repeat("enum\{A=sizeof(struct\{", 3000)}",
        "void g(void); void f(void) \{{repeat("g();", 300)}\}", "void g(void); void f(int x) \{{repeat("if (x) g();", 300)}\}",
        "void f(void) \{ int f; {repeat("asm volatile (\"\" : \"=r\" (f) : \"0\" (0));", 300)}\}", "void f(void) \{{repeat("asm (\"nop\");", 300)}\}"]
}

// the unit read by the RD parser (`lr` false) or the LR grammar: its tree, the table and the side
// tables, or the first error and the side tables
def private unit_dump(var p : CLrParser; lr : bool) : string {
    let u = lr ? c_lr_unit(p) : c_unit(p.lexer.cp)
    let side = c_side_dump(p.lexer.cp)
    return p.lexer.cp.failed ? "error: {p.lexer.cp.err}\n{side}" : "{c_tree_dump(p.lexer.cp.ast, u)}\ntable={c_typedef_table(p.lexer.cp)}\n{side}"
}

// the unit `text` read as text named `t.c` with `T` a typedef name
def private text_unit(text : string; lr : bool) : string {
    var p : CLrParser
    c_parser_open_text(p.lexer.cp, text, "t.c")
    c_declare(p.lexer.cp, c_symbol(p.lexer.cp.unit, "T"), CBinding.TYPEDEF)
    return unit_dump(p, lr)
}

// units clang 22.1.8 refuses or takes (logs_db/s17/u3_<id>.c, the id in the second field with clang's first
// error): a typedef cut at the end (DB-027), `__extension__` before a typedef name and compound literals after a
// statement (DB-024 / DB-025, which stage 2 moves), old-style declarators followed by a token no body starts with
// (DB-028, the rows both parsers place as clang does), `_Alignas(` cut in a first declaration (DB-030) and identifier
// lists outside a definition (N1), a storage class in a declarator group inside a function body (S25-g), an old-style
// declaration's refused specifier words in clang's order (S26-k), `__extension__` ending an old-style declaration list
// where clang wants the body (S27-x) and an asm label or `=` after an old-style declarator, which clang refuses
// after the name's checks without reading it (S27-a), a missing `;` after each construct clang names, in each place it
// stands (S29-s), a token after a file-scope function declarator where clang wants the body (S29-f), a `case` or `default`
// label's missing `:` (S29-l), a missing `)` (S29-p), `]` (S29-b) or builtin's `,` (S29-k), a missing expression (S29-e, S29-x), the tokens after a tag's body (S29-g, S29-h), an error at the end of
// input past trailing blanks, comments, empty lines and splices (S29-z), an old-style definition's undeclared
// parameter, the last first, before its declarator's redefinition (S29-r), a missing `(` (S29-q), `do`'s `while` (S29-v), conditional's `:` (S29-c) or `}` (S29-y), an enumerator's value ending in a string literal before a bad byte (RF32-e) and a storage class or function specifier after a type name's
// specifiers (S29-n), and an old-style declaration list's enumerators, which its later declarations see and its body
// does not, a typedef name they shadow a type again there (KNRA, clang 22.1.8 -std=gnu17 linux); the third
// field both parsers' error, "" for a unit both take with equal trees: a missing `;`, label `:`, `)`, `]`, builtin's `,` or expression in clang's text
// at clang's place, other missing tokens in the repo's `expected <what>, got <token>` convention
let private CLANG_UNIT_ROWS = fixed_array(
    ("_Alignas(", "B2n-1 1:10: expected expression", "error: t.c:1:10: expected expression"),
    ("_Alignas((", "B2n-2 1:11: expected expression", "error: t.c:1:11: expected expression"),
    ("struct S \{ _Alignas(", "B2n-3 1:21: expected expression", "error: t.c:1:21: expected expression"),
    ("typedef _Alignas(", "B2n-4 1:18: expected expression", "error: t.c:1:18: expected expression"),
    ("_Alignas(f(", "B2n-5 1:10: call to undeclared function 'f'; ISO C99 and later do not support implicit function declarations", "error: t.c:1:12: expected expression"),
    ("typedef int T", "B3-1 1:14: expected ';' after top level declarator", "error: t.c:1:14: expected ';' after top level declarator"),
    ("typedef int T, U", "B3-2 1:17: expected ';' after top level declarator", "error: t.c:1:17: expected ';' after top level declarator"),
    ("typedef int (*T)(int)", "B3-3 1:22: expected ';' after top level declarator", "error: t.c:1:22: expected ';' after top level declarator"),
    ("typedef int T int x;\n", "B3-4 1:14: expected ';' after top level declarator", "error: t.c:1:14: expected ';' after top level declarator"),
    ("typedef int f(int)", "B3-5 1:19: expected function body after function declarator", "error: t.c:1:19: expected function body after function declarator"),
    ("typedef int T[3]", "B3-6 1:17: expected ';' after top level declarator", "error: t.c:1:17: expected ';' after top level declarator"),
    ("typedef int T @\n", "B3-7 1:14: expected ';' after top level declarator", "error: t.c:1:14: expected ';' after top level declarator"),
    ("typedef int T; void f(void)\{ __extension__ T * x; x = 0; \}\n", "DB024-1 accepted", ""),
    ("typedef int T; void f(void)\{ int T = 1, x = 2; __extension__ T * x; \}\n", "DB024-2 accepted", ""),
    ("typedef int T; void f(void)\{ if (1) ; (T)\{1\}; int n = sizeof (T)\{1\}; int m = (\{ (T)\{1\}; \}); \}\n", "DB025 accepted", ""),
    ("int f(a, b) \}\n", "E-k4 1:13: expected function body after function declarator", "error: t.c:1:13: expected a declaration, got '\}'"),
    ("int f(a, b) [\n", "E-k5 1:14: expected expression", "error: t.c:1:14: expected expression"),
    ("int f(a, b) ]\n", "E-k7 1:13: expected function body after function declarator", "error: t.c:1:13: expected a declaration, got ']'"),
    ("int f(a, b)(int)\n", "E-k9 1:17: expected function body after function declarator", "error: t.c:1:17: expected a declaration, got end of input"),
    ("int x, f(a) )\n", "E-k13 1:10: a parameter list without types is only allowed in a function definition", "error: t.c:1:10: a parameter list without types is only allowed in a function definition"),
    ("int (*f)(a) )\n", "E-k14 1:10: a parameter list without types is only allowed in a function definition", "error: t.c:1:10: a parameter list without types is only allowed in a function definition"),
    ("typedef int f(a);\n", "F-r1 1:15: a parameter list without types is only allowed in a function definition", "error: t.c:1:15: a parameter list without types is only allowed in a function definition"),
    ("int f(a)(b);\n", "F-r2 1:10: a parameter list without types is only allowed in a function definition", "error: t.c:1:10: a parameter list without types is only allowed in a function definition"),
    ("int f(a, b);\n", "F-r5 1:7: a parameter list without types is only allowed in a function definition", "error: t.c:1:7: a parameter list without types is only allowed in a function definition"),
    ("int x, f(a);\n", "NC-k13 1:10: a parameter list without types is only allowed in a function definition", "error: t.c:1:10: a parameter list without types is only allowed in a function definition"),
    ("int (*f)(a);\n", "NC-k14 1:10: a parameter list without types is only allowed in a function definition", "error: t.c:1:10: a parameter list without types is only allowed in a function definition"),
    ("void g(void) \{ int f(a); \}\n", "NC-k15 1:22: a parameter list without types is only allowed in a function definition", "error: t.c:1:22: a parameter list without types is only allowed in a function definition"),
    ("void h(void) \{ asm goto (\"\" :::: l); l: ; \} int x, f(a);\n", "u5_n1_10 1:54: a parameter list without types is only allowed in a function definition", "error: t.c:1:54: a parameter list without types is only allowed in a function definition"),
    ("void h(void) \{ asm goto (\"\" :::: l); l: ; \} int f(a) int g(b); \{\}\n", "u5_n1_11 1:60: a parameter list without types is only allowed in a function definition", "error: t.c:1:60: a parameter list without types is only allowed in a function definition"),
    ("void g(void) \{ int (auto a); \}\n", "S25-g1 1:21: expected identifier or '('", "error: t.c:1:21: expected a declarator, got 'auto'"),
    ("void g(void) \{ int (register a); \}\n", "S25-g2 1:21: expected identifier or '('", "error: t.c:1:21: expected a declarator, got 'register'"),
    ("void g(void) \{ for (int (static i) = 0;;) ; \}\n", "S25-g3 1:26: expected identifier or '('", "error: t.c:1:26: expected a declarator, got 'static'"),
    ("void g(void) \{ (int (static))0; \}\n", "S25-g4 1:22: invalid storage class specifier in function declarator", "error: t.c:1:22: expected 'register' as a parameter's storage class, got 'static'"),
    ("int f(int (register a)) \{ return 0; \}\n", "S25-g5 1:21: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int", "error: t.c:1:21: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int"),
    ("int f(a) static register int a; \{\}\n", "S26-k1 1:17: cannot combine with previous 'static' declaration specifier", "error: t.c:1:17: expected a storage class that combines with those before it, got 'register'"),
    ("int f(a) inline static int a; \{\}\n", "S26-k2 1:17: invalid storage class specifier in function declarator", "error: t.c:1:17: expected 'register' as a parameter's storage class, got 'static'"),
    ("int f(a) inline int a[; \{\}\n", "S26-k3 1:23: expected expression", "error: t.c:1:23: expected expression"),
    ("int f(a) _Thread_local static int a; \{\}\n", "S26-k4 1:24: invalid storage class specifier in function declarator", "error: t.c:1:24: expected 'register' as a parameter's storage class, got 'static'"),
    ("int f(a) int static register a; \{\}\n", "S26-k5 1:21: cannot combine with previous 'static' declaration specifier", "error: t.c:1:21: expected a storage class that combines with those before it, got 'register'"),
    ("int f(a) static int int a; \{\}\n", "S26-k6 1:21: cannot combine with previous 'int' declaration specifier", "error: t.c:1:21: expected a type specifier that combines with those before it, got 'int'"),
    ("int f(a) static int; \{\}\n", "S26-k7 1:10: declaration does not declare a parameter", "error: t.c:1:10: declaration does not declare a parameter"),
    ("int f(a) inline int; \{\}\n", "S26-k8 1:10: declaration does not declare a parameter", "error: t.c:1:10: declaration does not declare a parameter"),
    ("int f(a) static b c; \{\}\n", "S26-k9 1:17: unknown type name 'b'", "error: t.c:1:17: unknown type name 'b'"),
    ("int f(a) static @; \{\}\n", "S26-k10 1:10: invalid storage class specifier in function declarator", "error: t.c:1:10: expected 'register' as a parameter's storage class, got 'static'"),
    ("int f(a) inline @; \{\}\n", "S26-k11 1:17: expected identifier or '('", "error: t.c:1:17: expected identifier or '('"),
    ("int f(a) static int (*a)(int x, int x); \{\}\n", "S26-k12 1:10: invalid storage class specifier in function declarator", "error: t.c:1:10: expected 'register' as a parameter's storage class, got 'static'"),
    ("int f(a) inline int (*a)(int x, int x); \{\}\n", "S26-k13 1:37: redefinition of parameter 'x'", "error: t.c:1:37: redefinition of parameter 'x'"),
    ("int f(a) inline int (*a)(static int y); \{\}\n", "S26-k14 1:26: invalid storage class specifier in function declarator", "error: t.c:1:26: expected 'register' as a parameter's storage class, got 'static'"),
    ("int f(a) int _Noreturn inline a; \{\}\n", "S26-k15 1:24: 'inline' can only appear on functions", "error: t.c:1:24: expected 'register' as a parameter's storage class, got 'inline'"),
    ("int f(a) _Noreturn int a[; \{\}\n", "S26-k16 1:10: '_Noreturn' keyword must precede function declarator", "error: t.c:1:10: expected 'register' as a parameter's storage class, got '_Noreturn'"),
    ("int f(a) const _Noreturn int a[; \{\}\n", "S26-k17 1:32: expected expression", "error: t.c:1:32: expected expression"),
    ("int f(a) inline int a b; \{\}\n", "S26-k18 1:10: 'inline' can only appear on functions", "error: t.c:1:10: expected 'register' as a parameter's storage class, got 'inline'"),
    ("int f(a) inline int a[*]; \{\}\n", "S26-k19 1:10: 'inline' can only appear on functions", "error: t.c:1:10: expected 'register' as a parameter's storage class, got 'inline'"),
    ("int f(a) inline a; \{\}\n", "S26-k20 1:10: 'inline' can only appear on functions", "error: t.c:1:10: expected 'register' as a parameter's storage class, got 'inline'"),
    ("int f(a) inline int a __attribute__((; \{\}\n", "S26-k21 1:38: expected ')'", "error: t.c:1:38: expected ')'"),
    ("int f(a) static\n", "S26-k22 1:10: invalid storage class specifier in function declarator", "error: t.c:1:10: expected 'register' as a parameter's storage class, got 'static'"),
    ("int f(a) inline int a\n", "S26-k23 1:10: 'inline' can only appear on functions", "error: t.c:1:10: expected 'register' as a parameter's storage class, got 'inline'"),
    ("int f(a) inline int *@; \{\}\n", "S26-k24 1:22: expected identifier or '('", "error: t.c:1:22: expected identifier or '('"),
    ("int f(a, b) int a; inline static int b; \{\}\n", "S26-k25 1:27: invalid storage class specifier in function declarator", "error: t.c:1:27: expected 'register' as a parameter's storage class, got 'static'"),
    ("int f(a) _Noreturn __attribute__((unused)) int a[; \{\}\n", "S26-k26 1:10: '_Noreturn' keyword must precede function declarator", "error: t.c:1:10: expected 'register' as a parameter's storage class, got '_Noreturn'"),
    ("int f(a) _Noreturn __attribute__((; \{\}\n", "S26-k27 1:35: expected ')'", "error: t.c:1:35: expected ')'"),
    ("int f(a) _Noreturn __attribute__((unused)) __attribute__((; \{\}\n", "S26-k28 1:59: expected ')'", "error: t.c:1:59: expected ')'"),
    ("int f(a) inline int a asm(\"x\"); \{\}\n", "S26-k29 1:10: 'inline' can only appear on functions", "error: t.c:1:10: expected 'register' as a parameter's storage class, got 'inline'"),
    ("int f(a) __extension__ static int a; \{\}\n", "S27-x1 1:10: expected function body after function declarator", "error: t.c:1:10: expected function body after function declarator"),
    ("int f(a) __extension__ const; int a; \{\}\n", "S27-x2 1:10: expected function body after function declarator", "error: t.c:1:10: expected function body after function declarator"),
    ("int f(a) __extension__ __attribute__((x)); int a; \{\}\n", "S27-x3 1:10: expected function body after function declarator", "error: t.c:1:10: expected function body after function declarator"),
    ("int f(a, b) int a; __extension__ int b; \{\}\n", "S27-x4 1:10: parameter 'b' was not declared, defaults to 'int'; ISO C99 and later do not support implicit int", "error: t.c:1:10: parameter 'b' was not declared, defaults to 'int'; ISO C99 and later do not support implicit int"),
    ("int f(a) __extension__ int a; \{ return a; \}\n", "S27-x5 1:10: expected function body after function declarator", "error: t.c:1:10: expected function body after function declarator"),
    ("int f(a) __extension__ _Noreturn int a[; \{\}\n", "S27-x6 1:10: expected function body after function declarator", "error: t.c:1:10: expected function body after function declarator"),
    ("int f(a) __extension__ __extension__ int a; \{\}\n", "S27-x7 1:10: expected function body after function declarator", "error: t.c:1:10: expected function body after function declarator"),
    ("int f(a) int a; __extension__ \{\}\n", "S27-x8 1:17: expected function body after function declarator", "error: t.c:1:17: expected function body after function declarator"),
    ("int f(a) __attribute__((unused)) __extension__ int a; \{\}\n", "S27-x9 1:34: expected function body after function declarator", "error: t.c:1:34: expected function body after function declarator"),
    ("int f(a, b) int a; __extension__\n", "S27-x10 1:10: parameter 'b' was not declared, defaults to 'int'; ISO C99 and later do not support implicit int", "error: t.c:1:10: parameter 'b' was not declared, defaults to 'int'; ISO C99 and later do not support implicit int"),
    ("int f(a) __extension__\n", "S27-x11 1:10: expected function body after function declarator", "error: t.c:1:10: expected function body after function declarator"),
    ("int f; int f(a) __extension__ int a; \{\}\n", "S27-x12 1:17: expected function body after function declarator", "error: t.c:1:17: expected function body after function declarator"),
    ("__extension__ int f(a) __extension__ int a; \{\}\n", "S27-x13 1:24: expected function body after function declarator", "error: t.c:1:24: expected function body after function declarator"),
    ("int f(a) int a asm(1); \{\}\n", "S27-a1 1:15: expected ';' at end of declaration", "error: t.c:1:15: expected ';' at end of declaration"),
    ("int f(a, b) int a asm(1), b; \{\}\n", "S27-a2 1:18: expected ';' at end of declaration", "error: t.c:1:18: expected ';' at end of declaration"),
    ("int f(a) int a asm(1) __attribute__((unused)); \{\}\n", "S27-a3 1:15: expected ';' at end of declaration", "error: t.c:1:15: expected ';' at end of declaration"),
    ("int f(a) int a __asm__(L\"x\"); \{\}\n", "S27-a4 1:15: expected ';' at end of declaration", "error: t.c:1:15: expected ';' at end of declaration"),
    ("int f(a) int a asm\n", "S27-a5 1:15: expected ';' at end of declaration", "error: t.c:1:15: expected ';' at end of declaration"),
    ("int f(a) int c asm(1); \{\}\n", "S27-a6 1:14: parameter named 'c' is missing", "error: t.c:1:14: expected a name of the identifier list, got 'c'"),
    ("int f(a) int a, a asm(\"x\"); \{\}\n", "S27-a7 1:17: redefinition of parameter 'a'", "error: t.c:1:17: expected a parameter declared once, got 'a'"),
    ("int f(a) int (*c)(int) asm(1); \{\}\n", "S27-a8 1:16: parameter named 'c' is missing", "error: t.c:1:16: expected a name of the identifier list, got 'c'"),
    ("int f(a) int c __attribute__((x)) asm(1); \{\}\n", "S27-a9 1:14: parameter named 'c' is missing", "error: t.c:1:14: expected a name of the identifier list, got 'c'"),
    ("int f(a) int c = 1; \{\}\n", "S27-a10 1:14: parameter named 'c' is missing", "error: t.c:1:14: expected a name of the identifier list, got 'c'"),
    ("int f(a) int a, a = 1; \{\}\n", "S27-a11 1:17: redefinition of parameter 'a'", "error: t.c:1:17: expected a parameter declared once, got 'a'"),
    ("int f(a) register a asm(1); \{\}\n", "S27-a12 1:19: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int", "error: t.c:1:19: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int"),
    ("int x int y;\n", "S29-s01 1:6: expected ';' after top level declarator", "error: t.c:1:6: expected ';' after top level declarator"),
    ("int x\n", "S29-s02 1:6: expected ';' after top level declarator", "error: t.c:1:6: expected ';' after top level declarator"),
    ("int x\nint y;\n", "S29-s03 1:6: expected ';' after top level declarator", "error: t.c:1:6: expected ';' after top level declarator"),
    ("void f(void) \{ int a = 1 a = 2; \}\n", "S29-s04 1:25: expected ';' at end of declaration", "error: t.c:1:25: expected ';' at end of declaration"),
    ("void f(void) \{ int a\n  int b; \}\n", "S29-s05 1:21: expected ';' at end of declaration", "error: t.c:1:21: expected ';' at end of declaration"),
    ("void f(void) \{ int a, b c; \}\n", "S29-s06 1:24: expected ';' at end of declaration", "error: t.c:1:24: expected ';' at end of declaration"),
    ("void f(int a) \{ a = 1 a = 2; \}\n", "S29-s07 1:22: expected ';' after expression", "error: t.c:1:22: expected ';' after expression"),
    ("void f(int a) \{ a = 1\n  a = 2; \}\n", "S29-s08 1:22: expected ';' after expression", "error: t.c:1:22: expected ';' after expression"),
    ("void f(int a) \{ a++ \}\n", "S29-s09 1:20: expected ';' after expression", "error: t.c:1:20: expected ';' after expression"),
    ("int f(void) \{ return 1 \}\n", "S29-s10 1:23: expected ';' after return statement", "error: t.c:1:23: expected ';' after return statement"),
    ("void f(void) \{ for (;;) break \}\n", "S29-s12 1:30: expected ';' after break statement", "error: t.c:1:30: expected ';' after break statement"),
    ("void f(void) \{ for (;;) continue \}\n", "S29-s13 1:33: expected ';' after continue statement", "error: t.c:1:33: expected ';' after continue statement"),
    ("void f(void) \{ l: goto l \}\n", "S29-s14 1:25: expected ';' after goto statement", "error: t.c:1:25: expected ';' after goto statement"),
    ("void f(void) \{ do ; while (0) \}\n", "S29-s15 1:30: expected ';' after do/while statement", "error: t.c:1:30: expected ';' after do/while statement"),
    ("void f(void) \{ asm(\"nop\") \}\n", "S29-s16 1:26: expected ';' after asm statement", "error: t.c:1:26: expected ';' after asm statement"),
    ("struct S \{ int a int b; \};\n", "S29-s17 1:17: expected ';' at end of declaration list", "error: t.c:1:17: expected ';' at end of declaration list"),
    ("struct S \{ int a, b int c; \};\n", "S29-s19 1:20: expected ';' at end of declaration list", "error: t.c:1:20: expected ';' at end of declaration list"),
    ("void f(void) \{ for (int i = 0 i < 1; i++) ; \}\n", "S29-s20 1:31: expected ';' in 'for' statement specifier", "error: t.c:1:31: expected ';' in 'for' statement specifier"),
    ("void f(int i) \{ for (i = 0 i < 1; i++) ; \}\n", "S29-s21 1:28: expected ';' in 'for' statement specifier", "error: t.c:1:28: expected ';' in 'for' statement specifier"),
    ("void f(int i) \{ for (i = 0; i < 1 i++) ; \}\n", "S29-s22 1:35: expected ';' in 'for' statement specifier", "error: t.c:1:35: expected ';' in 'for' statement specifier"),
    ("_Static_assert(1, \"x\") int y;\n", "S29-s23 1:23: expected ';' after '_Static_assert'", "error: t.c:1:23: expected ';' after '_Static_assert'"),
    ("void f(void) \{ _Static_assert(1, \"x\") \}\n", "S29-s24 1:38: expected ';' after '_Static_assert'", "error: t.c:1:38: expected ';' after '_Static_assert'"),
    ("int a = 1 int b;\n", "S29-s25 1:10: expected ';' after top level declarator", "error: t.c:1:10: expected ';' after top level declarator"),
    ("int a[2] = \{1, 2\} int b;\n", "S29-s26 1:18: expected ';' after top level declarator", "error: t.c:1:18: expected ';' after top level declarator"),
    ("int f(int x) int y;\n", "S29-s27 1:13: expected ';' after top level declarator", "error: t.c:1:13: expected ';' after top level declarator"),
    ("typedef int T T x;\n", "S29-s28 1:14: expected ';' after top level declarator", "error: t.c:1:14: expected ';' after top level declarator"),
    ("int x;\nint y\n\n", "S29-s29 2:6: expected ';' after top level declarator", "error: t.c:2:6: expected ';' after top level declarator"),
    ("void f(int a) \{ a = (1) \}\n", "S29-s30 1:24: expected ';' after expression", "error: t.c:1:24: expected ';' after expression"),
    ("int f(int); void g(int a) \{ a = f(1)); \}\n", "S29-s31 1:37: extraneous ')' before ';'", "error: t.c:1:37: extraneous ')' before ';'"),
    ("int x);\n", "S29-s32 1:6: extraneous ')' before ';'", "error: t.c:1:6: extraneous ')' before ';'"),
    ("void f(void) \{ for (;;) break, \}\n", "S29-s34 1:30: expected ';' after break statement", "error: t.c:1:30: expected ';' after break statement"),
    ("void f(void) \{ int a = 1 \}\n", "S29-s38 1:25: expected ';' at end of declaration", "error: t.c:1:25: expected ';' at end of declaration"),
    ("void f(int a) \{ a = 1 @ \}\n", "S29-s39 1:22: expected ';' after expression", "error: t.c:1:22: expected ';' after expression"),
    ("extern int x __attribute__((unused)) int y;\n", "S29-s40 1:37: expected ';' after top level declarator", "error: t.c:1:37: expected ';' after top level declarator"),
    ("int f(void) asm(\"g\") int y;\n", "S29-s41 1:21: expected ';' after top level declarator", "error: t.c:1:21: expected ';' after top level declarator"),
    ("asm(\"x\") int y;\n", "S29-s42 1:9: expected ';' after top-level asm block", "error: t.c:1:9: expected ';' after top-level asm block"),
    ("void f(int a) \{ if (a) a = 1 else a = 2; \}\n", "S29-s43 1:29: expected ';' after expression", "error: t.c:1:29: expected ';' after expression"),
    ("void f(int a) \{ while (a) a-- \}\n", "S29-s44 1:30: expected ';' after expression", "error: t.c:1:30: expected ';' after expression"),
    ("void f(int a) \{ a = 1 /* c */\n  a = 2; \}\n", "S29-s45 1:22: expected ';' after expression", "error: t.c:1:22: expected ';' after expression"),
    ("int x]\n;\n", "S29-s46 1:6: extraneous ']' before ';'", "error: t.c:1:6: extraneous ']' before ';'"),
    ("void f(int a) \{ a = 1]; \}\n", "S29-s47 1:22: extraneous ']' before ';'", "error: t.c:1:22: extraneous ']' before ';'"),
    ("struct S \{ int a: 3 int b; \};\n", "S29-s50 1:20: expected ';' at end of declaration list", "error: t.c:1:20: expected ';' at end of declaration list"),
    ("void f(void) \{ for (int i = 0, j = 1 i < 1; i++) ; \}\n", "S29-s51 1:38: expected ';' in 'for' statement specifier", "error: t.c:1:38: expected ';' in 'for' statement specifier"),
    ("struct S \{ int a; \} s int y;\n", "S29-s54 1:22: expected ';' after top level declarator", "error: t.c:1:22: expected ';' after top level declarator"),
    ("enum E \{ A \} e int y;\n", "S29-s55 1:15: expected ';' after top level declarator", "error: t.c:1:15: expected ';' after top level declarator"),
    ("int x = 1\n\n\nint y;\n", "S29-s57 1:10: expected ';' after top level declarator", "error: t.c:1:10: expected ';' after top level declarator"),
    ("int f(int a) \{ return a); \}\n", "S29-s62 1:24: expected ';' after return statement", "error: t.c:1:24: expected ';' after return statement"),
    ("void f(void) \{ for (;;) break); \}\n", "S29-s63 1:30: expected ';' after break statement", "error: t.c:1:30: expected ';' after break statement"),
    ("struct S \{ int a); \};\n", "S29-s64 1:17: expected ';' at end of declaration list", "error: t.c:1:17: expected ';' at end of declaration list"),
    ("_Static_assert(1, \"x\"));\n", "S29-s65 1:23: extraneous ')' before ';'", "error: t.c:1:23: extraneous ')' before ';'"),
    ("asm(\"x\"));\n", "S29-s66 1:9: expected ';' after top-level asm block", "error: t.c:1:9: expected ';' after top-level asm block"),
    ("void f(void) \{ do ; while (0)); \}\n", "S29-s67 1:30: expected ';' after do/while statement", "error: t.c:1:30: expected ';' after do/while statement"),
    ("int x: 3;\n", "S29-s68 1:6: expected ';' after top level declarator", "error: t.c:1:6: expected ';' after top level declarator"),
    ("void f(void) \{ int a: \}\n", "S29-s69 1:21: expected ';' at end of declaration", "error: t.c:1:21: expected ';' at end of declaration"),
    ("struct S \{ int a: 1, b int c; \};\n", "S29-s70 1:23: expected ';' at end of declaration list", "error: t.c:1:23: expected ';' at end of declaration list"),
    ("void f(int a) \{ a = 1: \}\n", "S29-s71 1:22: expected ';' after expression", "error: t.c:1:22: expected ';' after expression"),
    ("int x, y int z;\n", "S29-s72 1:9: expected ';' after top level declarator", "error: t.c:1:9: expected ';' after top level declarator"),
    ("int f(a) int a asm(1); \{\}\n", "S29-s73 1:15: expected ';' at end of declaration", "error: t.c:1:15: expected ';' at end of declaration"),
    ("int f(a) int a \{\}\n", "S29-s74 1:15: expected ';' at end of declaration", "error: t.c:1:15: expected ';' at end of declaration"),
    ("int f(a) int a\n\{\}\n", "S29-s75 1:15: expected ';' at end of declaration", "error: t.c:1:15: expected ';' at end of declaration"),
    ("void f(int a) \{ a = 1 /* c */ \}\n", "S29-s76 1:22: expected ';' after expression", "error: t.c:1:22: expected ';' after expression"),
    ("void f(void) \{ int a = (1) int b; \}\n", "S29-s78 1:27: expected ';' at end of declaration", "error: t.c:1:27: expected ';' at end of declaration"),
    ("int x __asm__(\"y\") int z;\n", "S29-s79 1:19: expected ';' after top level declarator", "error: t.c:1:19: expected ';' after top level declarator"),
    ("int f(int a) \{ return a]; \}\n", "S29-s80 1:24: expected ';' after return statement", "error: t.c:1:24: expected ';' after return statement"),
    ("void f(void) \{ _Static_assert(1, \"x\")); \}\n", "S29-s81 1:38: extraneous ')' before ';'", "error: t.c:1:38: extraneous ')' before ';'"),
    ("int x int\n", "S29-s82 1:6: expected ';' after top level declarator", "error: t.c:1:6: expected ';' after top level declarator"),
    ("typedef int T = 1;\n", "S29-s83 1:13: illegal initializer (only variables can be initialized)", "error: t.c:1:13: illegal initializer (only variables can be initialized)"),
    ("void f(void) \{ typedef int T = 1; \}\n", "S29-s84 1:28: illegal initializer (only variables can be initialized)", "error: t.c:1:28: illegal initializer (only variables can be initialized)"),
    ("void f(void) \{ int a[2] \}\n", "S29-s86 1:24: expected ';' at end of declaration", "error: t.c:1:24: expected ';' at end of declaration"),
    ("struct S \{ int a; \}; struct S s int y;\n", "S29-s87 1:32: expected ';' after top level declarator", "error: t.c:1:32: expected ';' after top level declarator"),
    ("void f(void) \{ int a; a = 1 int b; \}\n", "S29-s88 1:28: expected ';' after expression", "error: t.c:1:28: expected ';' after expression"),
    ("void f(void) \{ asm(\"nop\") int a; \}\n", "S29-s91 1:26: expected ';' after asm statement", "error: t.c:1:26: expected ';' after asm statement"),
    ("int f(void) \{ return 1 /* x */\n\}\n", "S29-s93 1:23: expected ';' after return statement", "error: t.c:1:23: expected ';' after return statement"),
    ("int f(void) x\n", "S29-f01 1:13: expected function body after function declarator", "error: t.c:1:13: expected function body after function declarator"),
    ("int f(void)\n", "S29-f02 1:12: expected function body after function declarator", "error: t.c:1:12: expected function body after function declarator"),
    ("typedef int f(int)\n", "S29-f03 1:19: expected function body after function declarator", "error: t.c:1:19: expected function body after function declarator"),
    ("static x(void) ++;\n", "S29-f04 1:16: expected function body after function declarator", "error: t.c:1:16: expected function body after function declarator"),
    ("int f(void) )\n", "S29-f05 1:13: expected function body after function declarator", "error: t.c:1:13: expected function body after function declarator"),
    ("int f(void) __attribute__((unused)) y\n", "S29-f06 1:37: expected function body after function declarator", "error: t.c:1:37: expected function body after function declarator"),
    ("int f(void) const int x;\n", "S29-f07 1:12: expected ';' after top level declarator", "error: t.c:1:12: expected ';' after top level declarator"),
    ("int f(void) static int x;\n", "S29-f08 1:12: expected ';' after top level declarator", "error: t.c:1:12: expected ';' after top level declarator"),
    ("typedef int T;\nint f(void) T x;\n", "S29-f09 2:12: expected ';' after top level declarator", "error: t.c:2:12: expected ';' after top level declarator"),
    ("int a, f(void) x\n", "S29-f10 1:15: expected ';' after top level declarator", "error: t.c:1:15: expected ';' after top level declarator"),
    ("int (*fp)(void) x\n", "S29-f11 1:16: expected ';' after top level declarator", "error: t.c:1:16: expected ';' after top level declarator"),
    ("int f(void) asm(\"g\") x\n", "S29-f12 1:21: expected ';' after top level declarator", "error: t.c:1:21: expected ';' after top level declarator"),
    ("int f(void) _Static_assert(1, \"x\");\n", "S29-f13 1:12: expected ';' after top level declarator", "error: t.c:1:12: expected ';' after top level declarator"),
    ("int f(void) __extension__ int x;\n", "S29-f14 1:13: expected function body after function declarator", "error: t.c:1:13: expected function body after function declarator"),
    ("int (f)(void) x\n", "S29-f16 1:15: expected function body after function declarator", "error: t.c:1:15: expected function body after function declarator"),
    ("void g(void) \{ int f(void) x \}\n", "S29-f17 1:27: expected ';' at end of declaration", "error: t.c:1:27: expected ';' at end of declaration"),
    ("int f(void) 1\n", "S29-f18 1:13: expected function body after function declarator", "error: t.c:1:13: expected function body after function declarator"),
    ("int f(void) \"s\"\n", "S29-f19 1:13: expected function body after function declarator", "error: t.c:1:13: expected function body after function declarator"),
    ("int f(void) struct S x;\n", "S29-f20 1:12: expected ';' after top level declarator", "error: t.c:1:12: expected ';' after top level declarator"),
    ("typedef int F(void) \{\}\n", "S29-f21 1:1: function definition declared 'typedef'", "error: t.c:1:1: function definition declared 'typedef'"),
    ("int typedef F(void) \{\}\n", "S29-f22 1:5: function definition declared 'typedef'", "error: t.c:1:5: function definition declared 'typedef'"),
    ("__extension__ typedef int F(void) \{\}\n", "S29-f23 1:15: function definition declared 'typedef'", "error: t.c:1:15: function definition declared 'typedef'"),
    ("typedef int F(void), G(void) \{\}\n", "S29-f24 1:29: expected ';' after top level declarator", "error: t.c:1:29: expected ';' after top level declarator"),
    ("typedef int (*F)(void) \{\}\n", "S29-f25 1:23: expected ';' after top level declarator", "error: t.c:1:23: expected ';' after top level declarator"),
    ("int f(void) \{\} int g(void) x\n", "S29-f26 1:28: expected function body after function declarator", "error: t.c:1:28: expected function body after function declarator"),
    ("int f(void);\nint g(void) asm(\"h\") __attribute__((x)) y\n", "S29-f27 2:40: expected ';' after top level declarator", "error: t.c:2:40: expected ';' after top level declarator"),
    ("void f(int a) \{ switch (a) \{ case 1 break; \} \}\n", "S29-l01 1:36: expected ':' after 'case'", "error: t.c:1:36: expected ':' after 'case'"),
    ("void f(int a) \{ switch (a) \{ default break; \} \}\n", "S29-l02 1:37: expected ':' after 'default'", "error: t.c:1:37: expected ':' after 'default'"),
    ("void f(int a) \{ switch (a) \{ case 1 \} \}\n", "S29-l04 1:36: expected ':' after 'case'", "error: t.c:1:36: expected ':' after 'case'"),
    ("void f(int a) \{ switch (a) \{ case 1; \} \}\n", "S29-l05 1:36: expected ':' after 'case'", "error: t.c:1:36: expected ':' after 'case'"),
    ("void f(int a) \{ switch (a) \{ default; \} \}\n", "S29-l06 1:37: expected ':' after 'default'", "error: t.c:1:37: expected ':' after 'default'"),
    ("void f(int a) \{ switch (a) \{ case 1\n break; \} \}\n", "S29-l07 1:36: expected ':' after 'case'", "error: t.c:1:36: expected ':' after 'case'"),
    ("void f(int a) \{ switch (a) \{ default \} \}\n", "S29-l08 1:37: expected ':' after 'default'", "error: t.c:1:37: expected ':' after 'default'"),
    ("void f(int a) \{ switch (a) \{ case 1 ... 2 break; \} \}\n", "S29-l09 1:42: expected ':' after 'case'", "error: t.c:1:42: expected ':' after 'case'"),
    ("void f(int a) \{ switch (a) \{ case (1) break; \} \}\n", "S29-l12 1:38: expected ':' after 'case'", "error: t.c:1:38: expected ':' after 'case'"),
    ("void f(int a) \{ switch (a) \{ case 1, 2: break; \} \}\n", "S29-l13 1:36: expected ':' after 'case'", "error: t.c:1:36: expected ':' after 'case'"),
    ("void f(int a) \{ switch (a) \{ default 1; \} \}\n", "S29-l15 1:37: expected ':' after 'default'", "error: t.c:1:37: expected ':' after 'default'"),
    ("void f(int a) \{ switch (a) \{ case 1 = 2; \} \}\n", "S29-l16 1:36: expected ':' after 'case'", "error: t.c:1:36: expected ':' after 'case'"),
    ("void f(int a) \{ switch (a) \{ case 1 ) ; \} \}\n", "S29-l18 1:36: expected ':' after 'case'", "error: t.c:1:36: expected ':' after 'case'"),
    ("void f(int a) \{ switch (a) \{ case 1 ; \} \}\n", "S29-l19 1:37: expected ':' after 'case'", "error: t.c:1:37: expected ':' after 'case'"),
    ("void f(int a) \{ switch (a) \{ default ; \} \}\n", "S29-l20 1:38: expected ':' after 'default'", "error: t.c:1:38: expected ':' after 'default'"),
    ("void f(int a) \{ switch (a) \{ case 1 , 2: break; \} \}\n", "S29-l21 1:36: expected ':' after 'case'", "error: t.c:1:36: expected ':' after 'case'"),
    ("void f(int a \{ \}\n", "S29-p01 1:14: expected ')'", "error: t.c:1:14: expected ')'"),
    ("void f(int a\n", "S29-p02 1:13: expected ')'", "error: t.c:1:13: expected ')'"),
    ("void g(int); void f(void) \{ g(1; \}\n", "S29-p03 1:32: expected ')'", "error: t.c:1:32: expected ')'"),
    ("void g(int); void f(void) \{ g(1 2); \}\n", "S29-p04 1:33: expected ')'", "error: t.c:1:33: expected ')'"),
    ("void f(void) \{ int a = (1 + 2; \}\n", "S29-p05 1:30: expected ')'", "error: t.c:1:30: expected ')'"),
    ("void f(void) \{ long a = (long 1; \}\n", "S29-p06 1:31: expected ')'", "error: t.c:1:31: expected ')'"),
    ("void f(int a) \{ if (a \{ \} \}\n", "S29-p07 1:23: expected ')'", "error: t.c:1:23: expected ')'"),
    ("void f(int a) \{ while (a a--; \}\n", "S29-p08 1:26: expected ')'", "error: t.c:1:26: expected ')'"),
    ("void f(int a) \{ for (;; a++ ; \}\n", "S29-p09 1:29: expected ')'", "error: t.c:1:29: expected ')'"),
    ("void f(void) \{ int a = sizeof(int; \}\n", "S29-p10 1:34: expected ')'", "error: t.c:1:34: expected ')'"),
    ("int (*p;\n", "S29-p11 1:8: expected ')'", "error: t.c:1:8: expected ')'"),
    ("void f(int a) \{ switch (a \{ \} \}\n", "S29-p12 1:27: expected ')'", "error: t.c:1:27: expected ')'"),
    ("void f(void) \{ asm(\"nop\" ; \}\n", "S29-p13 1:26: expected ')'", "error: t.c:1:26: expected ')'"),
    ("int x __attribute__((unused) ;\n", "S29-p14 1:29: expected ')'", "error: t.c:1:29: expected ')'"),
    ("void g(int); void f(void) \{ g(1\n; \}\n", "S29-p15 2:1: expected ')'", "error: t.c:2:1: expected ')'"),
    ("_Static_assert(1, \"x\";\n", "S29-p16 1:22: expected ')'", "error: t.c:1:22: expected ')'"),
    ("void f(int a) \{ do ; while (a; \}\n", "S29-p17 1:30: expected ')'", "error: t.c:1:30: expected ')'"),
    ("void f(int a) \{ if (a ; \}\n", "S29-p18 1:23: expected ')'", "error: t.c:1:23: expected ')'"),
    ("int x; int y = (int static)x;\n", "S29-n01 1:21: type name does not allow storage class to be specified", "error: t.c:1:21: type name does not allow storage class to be specified"),
    ("int x; int y = (int extern)x;\n", "S29-n02 1:21: type name does not allow storage class to be specified", "error: t.c:1:21: type name does not allow storage class to be specified"),
    ("int x; int y = (int inline)x;\n", "S29-n03 1:21: type name does not allow function specifier to be specified", "error: t.c:1:21: type name does not allow function specifier to be specified"),
    ("int x; int y = (int _Noreturn)x;\n", "S29-n04 1:21: type name does not allow function specifier to be specified", "error: t.c:1:21: type name does not allow function specifier to be specified"),
    ("int y = sizeof(int static);\n", "S29-n05 1:20: type name does not allow storage class to be specified", "error: t.c:1:20: type name does not allow storage class to be specified"),
    ("int x; int y = (int typedef)x;\n", "S29-n06 1:21: type name does not allow storage class to be specified", "error: t.c:1:21: type name does not allow storage class to be specified"),
    ("int x; int y = (int register)x;\n", "S29-n07 1:21: type name does not allow storage class to be specified", "error: t.c:1:21: type name does not allow storage class to be specified"),
    ("int x; int y = (int auto)x;\n", "S29-n08 1:21: type name does not allow storage class to be specified", "error: t.c:1:21: type name does not allow storage class to be specified"),
    ("int x; int y = (int _Thread_local)x;\n", "S29-n09 1:21: type name does not allow storage class to be specified", "error: t.c:1:21: type name does not allow storage class to be specified"),
    ("int x; int y = (int const static)x;\n", "S29-n11 1:27: type name does not allow storage class to be specified", "error: t.c:1:27: type name does not allow storage class to be specified"),
    ("int f(int); int y = f(1 static);\n", "S29-n12 1:25: expected ')'", "error: t.c:1:25: expected ')'"),
    ("int x; int y = (int * static)x;\n", "S29-n13 1:23: expected ')'", "error: t.c:1:23: expected ')'"),
    ("int x; int y = (int __thread)x;\n", "S29-n15 1:21: type name does not allow storage class to be specified", "error: t.c:1:21: type name does not allow storage class to be specified"),
    ("int a[2;\n", "S29-b01 1:8: expected ']'", "error: t.c:1:8: expected ']'"),
    ("int a[2 int b;\n", "S29-b03 1:9: expected ']'", "error: t.c:1:9: expected ']'"),
    ("void f(int *p) \{ p[0; \}\n", "S29-b04 1:21: expected ']'", "error: t.c:1:21: expected ']'"),
    ("int a[2\n", "S29-b05 1:8: expected ']'", "error: t.c:1:8: expected ']'"),
    ("void f(int *p) \{ p[0\n  ; \}\n", "S29-b06 2:3: expected ']'", "error: t.c:2:3: expected ']'"),
    ("_Static_assert(1 \"x\");\n", "S29-k01 1:17: expected ','", "error: t.c:1:17: expected ','"),
    ("void f(__builtin_va_list ap) \{ int x = __builtin_va_arg(ap int); \}\n", "S29-k03 1:59: expected ','", "error: t.c:1:59: expected ','"),
    ("struct S \{ int a; \}; int x = __builtin_offsetof(struct S a);\n", "S29-k04 1:57: expected ','", "error: t.c:1:57: expected ','"),
    ("_Static_assert(1;\n", "S29-k05 1:17: expected ','", "error: t.c:1:17: expected ','"),
    ("_Static_assert(1 2);\n", "S29-k06 1:17: expected ','", "error: t.c:1:17: expected ','"),
    ("void f(__builtin_va_list ap) \{ int x = __builtin_va_arg(ap); \}\n", "S29-k07 1:59: expected ','", "error: t.c:1:59: expected ','"),
    ("int x = __builtin_types_compatible_p(int T);\n", "S29-k08 1:42: expected ')'", "error: t.c:1:42: expected ')'"),
    ("typedef int T; int x = __builtin_types_compatible_p(int T);\n", "S29-k09 1:57: expected ')'", "error: t.c:1:57: expected ')'"),
    ("struct S \{ int a; \}; int x = __builtin_offsetof(struct S a);\n", "S29-k10 1:57: expected ','", "error: t.c:1:57: expected ','"),
    ("void f(void) \{ _Static_assert(1 \"x\"); \}\n", "S29-k11 1:32: expected ','", "error: t.c:1:32: expected ','"),
    ("_Static_assert(1\n\"x\");\n", "S29-k12 1:17: expected ','", "error: t.c:1:17: expected ','"),
    ("int x = __builtin_types_compatible_p(int;\n", "S29-k17 1:41: expected ')'", "error: t.c:1:41: expected ')'"),
    ("void f(__builtin_va_list ap) \{ int x = __builtin_va_arg(ap;); \}\n", "S29-k18 1:59: expected ','", "error: t.c:1:59: expected ','"),
    ("struct S \{ int a; \}; int x = __builtin_offsetof(struct S;);\n", "S29-k19 1:57: expected ','", "error: t.c:1:57: expected ','"),
    ("int x = __builtin_types_compatible_p(int static, int);\n", "S29-k21 1:42: type name does not allow storage class to be specified", "error: t.c:1:42: type name does not allow storage class to be specified"),
    ("struct S \{ int a; \}; int x = __builtin_offsetof(struct S, a b);\n", "S29-k22 1:61: expected ')'", "error: t.c:1:61: expected ')'"),
    ("int f(void) \{ return \}\n", "S29-s11 1:22: expected expression", "error: t.c:1:22: expected expression"),
    ("int x = ;\n", "S29-e01 1:9: expected expression", "error: t.c:1:9: expected expression"),
    ("void f(void) \{ int a = 1 + ; \}\n", "S29-e02 1:28: expected expression", "error: t.c:1:28: expected expression"),
    ("void f(int a) \{ a = ( ); \}\n", "S29-e03 1:23: expected expression", "error: t.c:1:23: expected expression"),
    ("void g(int); void f(void) \{ g(1,); \}\n", "S29-e04 1:33: expected expression", "error: t.c:1:33: expected expression"),
    ("int a[] = \{ 1, , 2 \};\n", "S29-e05 1:16: expected expression", "error: t.c:1:16: expected expression"),
    ("void f(int a) \{ if () ; \}\n", "S29-e06 1:21: expected expression", "error: t.c:1:21: expected expression"),
    ("int f(int a) \{ return a * ; \}\n", "S29-e07 1:27: expected expression", "error: t.c:1:27: expected expression"),
    ("int x = 1 +\n", "S29-e08 1:12: expected expression", "error: t.c:1:12: expected expression"),
    ("int a[3 + ];\n", "S29-e09 1:11: expected expression", "error: t.c:1:11: expected expression"),
    ("void f(int a) \{ a = a ? : ; \}\n", "S29-e10 1:27: expected expression", "error: t.c:1:27: expected expression"),
    ("void f(int a) \{ a = \n; \}\n", "S29-e11 2:1: expected expression", "error: t.c:2:1: expected expression"),
    ("typedef int T; int a = sizeof T;\n", "S29-x01 1:30: expected parentheses around type name in sizeof expression", "error: t.c:1:30: expected parentheses around type name in sizeof expression"),
    ("int a = sizeof int;\n", "S29-x02 1:15: expected parentheses around type name in sizeof expression", "error: t.c:1:15: expected parentheses around type name in sizeof expression"),
    ("typedef int T; int a = _Alignof T;\n", "S29-x03 1:32: expected parentheses around type name in _Alignof expression", "error: t.c:1:32: expected parentheses around type name in _Alignof expression"),
    ("typedef int T; int a = __alignof__ T;\n", "S29-x04 1:35: expected parentheses around type name in __alignof expression", "error: t.c:1:35: expected parentheses around type name in __alignof expression"),
    ("typedef int T; int a = sizeof const T;\n", "S29-x05 1:30: expected parentheses around type name in sizeof expression", "error: t.c:1:30: expected parentheses around type name in sizeof expression"),
    ("typedef int T; int a = 1 + T;\n", "S29-x06 1:28: unexpected type name 'T': expected expression", "error: t.c:1:28: unexpected type name 'T': expected expression"),
    ("typedef int T; int a = (T);\n", "S29-x08 1:27: expected expression", "error: t.c:1:27: expected expression"),
    ("typedef int T; int a = sizeof(T) + T;\n", "S29-x09 1:36: unexpected type name 'T': expected expression", "error: t.c:1:36: unexpected type name 'T': expected expression"),
    ("typedef int T; int a = sizeof struct S;\n", "S29-x10 1:30: expected parentheses around type name in sizeof expression", "error: t.c:1:30: expected parentheses around type name in sizeof expression"),
    ("typedef int T; int a = sizeof\nT;\n", "S29-x11 1:30: expected parentheses around type name in sizeof expression", "error: t.c:1:30: expected parentheses around type name in sizeof expression"),
    ("int a = sizeof _Alignas(4) int;\n", "S29-x13 1:16: expected expression", "error: t.c:1:16: expected expression"),
    ("typedef int T; int a = -T;\n", "S29-x14 1:25: unexpected type name 'T': expected expression", "error: t.c:1:25: unexpected type name 'T': expected expression"),
    ("typedef int T; int a = sizeof (T)T;\n", "S29-x15 1:34: expected ';' after top level declarator", "error: t.c:1:34: expected ';' after top level declarator"),
    ("struct S \{ int a; \} int y;\n", "S29-g01 1:20: expected ';' after struct", "error: t.c:1:20: expected ';' after struct"),
    ("struct S \{ int a; \} _Thread_local y;\n", "S29-g02 1:20: expected ';' after struct", "error: t.c:1:20: expected ';' after struct"),
    ("struct S \{ int a; \} _Noreturn y;\n", "S29-g03 1:20: expected ';' after struct", "error: t.c:1:20: expected ';' after struct"),
    ("struct S \{ int a; \} _Alignas(4) y;\n", "S29-g04 1:20: expected ';' after struct", "error: t.c:1:20: expected ';' after struct"),
    ("struct S \{ int a; \} __extension__ y;\n", "S29-g05 1:20: expected ';' after struct", "error: t.c:1:20: expected ';' after struct"),
    ("struct S \{ int a; \} const y;\n", "S29-g06 accepted", ""),
    ("struct S \{ int a; \} const int y;\n", "S29-g07 1:20: expected ';' after struct", "error: t.c:1:20: expected ';' after struct"),
    ("struct S \{ int a; \} static y;\n", "S29-g08 accepted", ""),
    ("struct S \{ int a; \} static int y;\n", "S29-g09 1:20: expected ';' after struct", "error: t.c:1:20: expected ';' after struct"),
    ("struct S \{ int a; \} typedef T2;\n", "S29-g10 accepted", ""),
    ("struct S \{ int a; \} typedef int T2;\n", "S29-g11 1:20: expected ';' after struct", "error: t.c:1:20: expected ';' after struct"),
    ("struct S \{ int a; \} = 1;\n", "S29-g12 1:20: expected ';' after struct", "error: t.c:1:20: expected ';' after struct"),
    ("struct S \{ int a; \} \{ \}\n", "S29-g13 1:20: expected ';' after struct", "error: t.c:1:20: expected ';' after struct"),
    ("struct S \{ int a; \} asm(\"x\");\n", "S29-g14 1:20: expected ';' after struct", "error: t.c:1:20: expected ';' after struct"),
    ("struct S \{ int a; \} 1;\n", "S29-g15 1:20: expected ';' after struct", "error: t.c:1:20: expected ';' after struct"),
    ("struct S \{ int a; \} struct T3 \{ int b; \} y;\n", "S29-g16 1:20: expected ';' after struct", "error: t.c:1:20: expected ';' after struct"),
    ("struct S \{ int a; \} enum E \{ A \} y;\n", "S29-g17 1:20: expected ';' after struct", "error: t.c:1:20: expected ';' after struct"),
    ("struct S \{ int a; \} __attribute__((packed)) y;\n", "S29-g18 accepted", ""),
    ("struct S \{ int a; \} __attribute__((packed)) int y;\n", "S29-g19 1:44: expected ';' after struct", "error: t.c:1:44: expected ';' after struct"),
    ("struct S \{ int a; \} (y);\n", "S29-g20 accepted", ""),
    ("struct S \{ int a; \} *y;\n", "S29-g21 accepted", ""),
    ("struct S \{ int a; \} volatile struct T3 y;\n", "S29-g22 1:20: expected ';' after struct", "error: t.c:1:20: expected ';' after struct"),
    ("struct S \{ int a; \} const T x;\n", "S29-g23 1:20: expected ';' after struct", "error: t.c:1:20: expected ';' after struct"),
    ("typedef int T; struct S \{ int a; \} const T x;\n", "S29-g24 1:35: expected ';' after struct", "error: t.c:1:35: expected ';' after struct"),
    ("typedef int T; struct S \{ int a; \} T x;\n", "S29-g25 1:35: expected ';' after struct", "error: t.c:1:35: expected ';' after struct"),
    ("struct S \{ int a; \} _Atomic y;\n", "S29-g26 accepted", ""),
    ("struct S \{ int a; \} _Atomic int y;\n", "S29-g27 1:20: expected ';' after struct", "error: t.c:1:20: expected ';' after struct"),
    ("struct S \{ int a; \} inline int y;\n", "S29-g28 1:20: expected ';' after struct", "error: t.c:1:20: expected ';' after struct"),
    ("struct S \{ int a; \} extern int y;\n", "S29-g29 1:20: expected ';' after struct", "error: t.c:1:20: expected ';' after struct"),
    ("struct S \{ int a; \} char y;\n", "S29-g30 1:20: expected ';' after struct", "error: t.c:1:20: expected ';' after struct"),
    ("struct S \{ int a; \} typeof(int) y;\n", "S29-g31 1:20: expected ';' after struct", "error: t.c:1:20: expected ';' after struct"),
    ("struct S \{ int a; \} _Static_assert(1, \"\");\n", "S29-g32 1:20: expected ';' after struct", "error: t.c:1:20: expected ';' after struct"),
    ("struct S \{ int a; \} ]\n", "S29-g33 1:20: expected ';' after struct", "error: t.c:1:20: expected ';' after struct"),
    ("struct S \{ int a; \} :\n", "S29-g34 1:21: expected ';' after struct", "error: t.c:1:21: expected ';' after struct"),
    ("struct R \{ enum E \{ A \} : 2; \};\n", "S29-g35 accepted", ""),
    ("struct R \{ struct S \{ int a; \} int b; \};\n", "S29-g36 1:31: expected ';' after struct", "error: t.c:1:31: expected ';' after struct"),
    ("union U \{ int a; \} long y;\n", "S29-g37 1:19: expected ';' after union", "error: t.c:1:19: expected ';' after union"),
    ("enum E \{ A \} unsigned y;\n", "S29-g38 1:13: expected ';' after enum", "error: t.c:1:13: expected ';' after enum"),
    ("void f(void) \{ struct S \{ int a; \} int y; \}\n", "S29-g39 1:35: expected ';' after struct", "error: t.c:1:35: expected ';' after struct"),
    ("struct S \{ int a; \} restrict int y;\n", "S29-g40 1:20: expected ';' after struct", "error: t.c:1:20: expected ';' after struct"),
    ("struct S \{ int a; \} __thread y;\n", "S29-g41 1:20: expected ';' after struct", "error: t.c:1:20: expected ';' after struct"),
    ("struct S \{ int a; \} auto int y;\n", "S29-g42 1:20: expected ';' after struct", "error: t.c:1:20: expected ';' after struct"),
    ("struct S \{ int a; \} register int y;\n", "S29-g43 1:20: expected ';' after struct", "error: t.c:1:20: expected ';' after struct"),
    ("struct S \{ int a; \} const\nint y;\n", "S29-g45 1:20: expected ';' after struct", "error: t.c:1:20: expected ';' after struct"),
    ("struct S \{ int a; \} __int128 y;\n", "S29-g47 1:20: expected ';' after struct", "error: t.c:1:20: expected ';' after struct"),
    ("struct S \{ int a; \} _Complex y;\n", "S29-g48 1:20: expected ';' after struct", "error: t.c:1:20: expected ';' after struct"),
    ("struct S \{ int a; \} signed y;\n", "S29-g49 1:20: expected ';' after struct", "error: t.c:1:20: expected ';' after struct"),
    ("struct S \{ int a; \} y z;\n", "S29-h01 1:20: expected ';' after struct", "error: t.c:1:20: expected ';' after struct"),
    ("typedef int T; struct S \{ int a; \} T;\n", "S29-h02 1:36: redefinition of 'T' as different kind of symbol", "error: t.c:1:36: redefinition of 'T' as different kind of symbol"),
    ("struct S \{ int a; \} y, z;\n", "S29-h03 accepted", ""),
    ("struct S \{ int a; \} y = \{1\};\n", "S29-h04 accepted", ""),
    ("struct S \{ int a; \} y[2];\n", "S29-h05 accepted", ""),
    ("struct S \{ int a; \} y(void);\n", "S29-h06 accepted", ""),
    ("struct S \{ int a; \} y\n", "S29-h07 1:22: expected ';' after top level declarator", "error: t.c:1:22: expected ';' after top level declarator"),
    ("struct S \{ int a; \} y int z;\n", "S29-h08 1:22: expected ';' after top level declarator", "error: t.c:1:22: expected ';' after top level declarator"),
    ("typedef int T; struct S \{ int a; \} const T;\n", "S29-h09 1:42: redefinition of 'T' as different kind of symbol", "error: t.c:1:42: redefinition of 'T' as different kind of symbol"),
    ("struct S \{ int a; \} const y z;\n", "S29-h10 1:20: expected ';' after struct", "error: t.c:1:20: expected ';' after struct"),
    ("struct S \{ int a; \} const *y;\n", "S29-h11 accepted", ""),
    ("struct S \{ int a; \} const (y);\n", "S29-h12 accepted", ""),
    ("struct S \{ int a; \} static const y;\n", "S29-h13 accepted", ""),
    ("struct S \{ int a; \} const static y;\n", "S29-h14 accepted", ""),
    ("struct S \{ int a; \} const _Thread_local y;\n", "S29-h15 accepted", ""),
    ("struct S \{ int a; \} const const y;\n", "S29-h16 accepted", ""),
    ("struct S \{ int a; \} const;\n", "S29-h17 accepted", ""),
    ("struct S \{ int a; \} static;\n", "S29-h18 accepted", ""),
    ("struct S \{ int a; \} const __attribute__((x)) y;\n", "S29-h19 accepted", ""),
    ("typedef int T; struct S \{ int a; \} T, x;\n", "S29-h20 1:36: redefinition of 'T' as different kind of symbol", "error: t.c:1:36: redefinition of 'T' as different kind of symbol"),
    ("typedef int T; struct S \{ int a; \} T = 1;\n", "S29-h21 1:36: redefinition of 'T' as different kind of symbol", "error: t.c:1:36: redefinition of 'T' as different kind of symbol"),
    ("struct S \{ int a; \} y __attribute__((x)) z;\n", "S29-h22 1:41: expected ';' after top level declarator", "error: t.c:1:41: expected ';' after top level declarator"),
    ("struct S \{ int a; \} __attribute__((x)) __attribute__((y)) z;\n", "S29-h23 accepted", ""),
    ("struct S \{ int a; \} __attribute__((x)) const int z;\n", "S29-h24 1:39: expected ';' after struct", "error: t.c:1:39: expected ';' after struct"),
    ("struct S \{ int a; \} __attribute__((x)) _Thread_local z;\n", "S29-h25 1:39: expected ';' after struct", "error: t.c:1:39: expected ';' after struct"),
    ("struct S \{ int a; \} __attribute__((x)) T z;\n", "S29-h26 1:20: expected ';' after struct", "error: t.c:1:20: expected ';' after struct"),
    ("typedef int T; struct S \{ int a; \} __attribute__((x)) T z;\n", "S29-h27 1:35: expected ';' after struct", "error: t.c:1:35: expected ';' after struct"),
    ("struct S \{ int a; \} const __int128 y;\n", "S29-h30 1:20: expected ';' after struct", "error: t.c:1:20: expected ';' after struct"),
    ("struct S \{ int a; \} __extension__ int y;\n", "S29-h31 1:20: expected ';' after struct", "error: t.c:1:20: expected ';' after struct"),
    ("struct S \{ int a; \} const _Alignas(4) y;\n", "S29-h33 accepted", ""),
    ("struct R \{ struct S \{ int a; \} const int b; \};\n", "S29-h35 1:31: expected ';' after struct", "error: t.c:1:31: expected ';' after struct"),
    ("struct R \{ struct S \{ int a; \} : 2; \};\n", "S29-h36 1:32: expected ';' after struct", "error: t.c:1:32: expected ';' after struct"),
    ("void f(struct S \{ int a; \} int);\n", "S29-h37 1:27: expected ';' after struct", "error: t.c:1:27: expected ';' after struct"),
    ("int x = sizeof(struct S \{ int a; \} int);\n", "S29-h39 1:35: expected ';' after struct", "error: t.c:1:35: expected ';' after struct"),
    ("int x = sizeof(struct S \{ int a; \});\n", "S29-h40 accepted", ""),
    ("int x = 1 + \n", "S29-z01 1:13: expected expression", "error: t.c:1:13: expected expression"),
    ("int x = 1 +  \n", "S29-z02 1:14: expected expression", "error: t.c:1:14: expected expression"),
    ("int x = 1 + /* c */\n", "S29-z04 1:20: expected expression", "error: t.c:1:20: expected expression"),
    ("int x = 1 + /* c */ \n", "S29-z05 1:21: expected expression", "error: t.c:1:21: expected expression"),
    ("int x = 1 +\n\n\n", "S29-z06 3:1: expected expression", "error: t.c:3:1: expected expression"),
    ("int x = 1 +\n  \n", "S29-z07 2:3: expected expression", "error: t.c:2:3: expected expression"),
    ("int x  \n", "S29-z09 1:6: expected ';' after top level declarator", "error: t.c:1:6: expected ';' after top level declarator"),
    ("int x\n\n  \n\n", "S29-z10 1:6: expected ';' after top level declarator", "error: t.c:1:6: expected ';' after top level declarator"),
    ("int x = 1 +\\\n\n", "S29-z12 2:1: expected expression", "error: t.c:2:1: expected expression"),
    ("int x = 1 + \\\n  \n", "S29-z13 2:3: expected expression", "error: t.c:2:3: expected expression"),
    ("int f(a) \{\}\n", "S29-r01 1:7: parameter 'a' was not declared, defaults to 'int'; ISO C99 and later do not support implicit int", "error: t.c:1:7: parameter 'a' was not declared, defaults to 'int'; ISO C99 and later do not support implicit int"),
    ("typedef int f; int f(a) \{ return 0; \}\n", "S29-r03 1:22: parameter 'a' was not declared, defaults to 'int'; ISO C99 and later do not support implicit int", "error: t.c:1:22: parameter 'a' was not declared, defaults to 'int'; ISO C99 and later do not support implicit int"),
    ("int f(a, b) \{\}\n", "S29-r05 1:10: parameter 'b' was not declared, defaults to 'int'; ISO C99 and later do not support implicit int", "error: t.c:1:10: parameter 'b' was not declared, defaults to 'int'; ISO C99 and later do not support implicit int"),
    ("int f(a, b, c) int b; \{ return 0; \}\n", "S29-r07 1:13: parameter 'c' was not declared, defaults to 'int'; ISO C99 and later do not support implicit int", "error: t.c:1:13: parameter 'c' was not declared, defaults to 'int'; ISO C99 and later do not support implicit int"),
    ("int f(a)\n\{\}\n", "S29-r08 1:7: parameter 'a' was not declared, defaults to 'int'; ISO C99 and later do not support implicit int", "error: t.c:1:7: parameter 'a' was not declared, defaults to 'int'; ISO C99 and later do not support implicit int"),
    ("int f(a, b) __extension__ int a;\n", "S29-r10 1:13: expected function body after function declarator", "error: t.c:1:13: expected function body after function declarator"),
    ("typedef int f; int f(a) int a; \{\}\n", "S29-r12 1:20: redefinition of 'f' as different kind of symbol", "error: t.c:1:20: redefinition of 'f' as different kind of symbol"),
    ("typedef int f; int f(a, b) int a; \{\}\n", "S29-r15 1:25: parameter 'b' was not declared, defaults to 'int'; ISO C99 and later do not support implicit int", "error: t.c:1:25: parameter 'b' was not declared, defaults to 'int'; ISO C99 and later do not support implicit int"),
    ("void f(int a) \{ if a) ; \}\n", "S29-q01 1:20: expected '(' after 'if'", "error: t.c:1:20: expected '(' after 'if'"),
    ("void f(int a) \{ while a) ; \}\n", "S29-q02 1:23: expected '(' after 'while'", "error: t.c:1:23: expected '(' after 'while'"),
    ("void f(void) \{ for ;;) ; \}\n", "S29-q03 1:20: expected '(' after 'for'", "error: t.c:1:20: expected '(' after 'for'"),
    ("void f(int a) \{ switch a) \{\} \}\n", "S29-q04 1:24: expected '(' after 'switch'", "error: t.c:1:24: expected '(' after 'switch'"),
    ("void f(void) \{ do ; while 1; \}\n", "S29-q05 1:27: expected '(' after 'do/while'", "error: t.c:1:27: expected '(' after 'do/while'"),
    ("_Static_assert 1, \"x\");\n", "S29-q06 1:16: expected '('", "error: t.c:1:16: expected '('"),
    ("void f(void) \{ asm \"nop\"; \}\n", "S29-q07 1:20: expected 'volatile', 'inline', 'goto', or '('", "error: t.c:1:20: expected 'volatile', 'inline', 'goto', or '('"),
    ("int x asm \"y\";\n", "S29-q08 1:11: expected '(' after 'asm'", "error: t.c:1:11: expected '(' after 'asm'"),
    ("int x __attribute__ unused;\n", "S29-q09 1:20: expected '(' after 'attribute'", "error: t.c:1:20: expected '(' after 'attribute'"),
    ("typeof int x;\n", "S29-q10 1:8: expected '(' after 'typeof'", "error: t.c:1:8: expected '(' after 'typeof'"),
    ("_Alignas 4 int x;\n", "S29-q11 1:9: expected '('", "error: t.c:1:9: expected '('"),
    ("void f(__builtin_va_list ap) \{ int x = __builtin_va_arg ap, int); \}\n", "S29-q12 1:57: expected '(' after '__builtin_va_arg'", "error: t.c:1:57: expected '(' after '__builtin_va_arg'"),
    ("struct S \{ int a; \}; int x = __builtin_offsetof struct S, a);\n", "S29-q13 1:49: expected '(' after '__builtin_offsetof'", "error: t.c:1:49: expected '(' after '__builtin_offsetof'"),
    ("int x = __builtin_types_compatible_p int, int);\n", "S29-q14 1:37: expected '('", "error: t.c:1:37: expected '('"),
    ("void f(void) \{ asm volatile \"nop\"; \}\n", "S29-q15 1:29: expected 'volatile', 'inline', 'goto', or '('", "error: t.c:1:29: expected 'volatile', 'inline', 'goto', or '('"),
    ("void f(int a) \{ if\na) ; \}\n", "S29-q16 2:1: expected '(' after 'if'", "error: t.c:2:1: expected '(' after 'if'"),
    ("void f(int a) \{ if \}\n", "S29-q17 1:20: expected '(' after 'if'", "error: t.c:1:20: expected '(' after 'if'"),
    ("void f(void) \{ do ; while \}\n", "S29-q18 1:27: expected '(' after 'do/while'", "error: t.c:1:27: expected '(' after 'do/while'"),
    ("int x = sizeof(int) + _Alignof int;\n", "S29-q20 1:31: expected parentheses around type name in _Alignof expression", "error: t.c:1:31: expected parentheses around type name in _Alignof expression"),
    ("void f(void) \{ asm goto \"nop\"; \}\n", "S29-q21 1:25: expected 'volatile', 'inline', 'goto', or '('", "error: t.c:1:25: expected 'volatile', 'inline', 'goto', or '('"),
    ("int x __attribute__ ((unused)) __attribute__ y;\n", "S29-q22 1:45: expected '(' after 'attribute'", "error: t.c:1:45: expected '(' after 'attribute'"),
    ("void f(int a) \{ if @ ; \}\n", "S29-q24 1:20: expected '(' after 'if'", "error: t.c:1:20: expected '(' after 'if'"),
    ("typeof(int) y; __typeof__ int z;\n", "S29-q25 1:27: expected '(' after '__typeof__'", "error: t.c:1:27: expected '(' after '__typeof__'"),
    ("int x = __builtin_va_arg;\n", "S29-q26 1:25: expected '(' after '__builtin_va_arg'", "error: t.c:1:25: expected '(' after '__builtin_va_arg'"),
    ("void f(void) \{ do ; (0); \}\n", "S29-v01 1:21: expected 'while' in do/while loop", "error: t.c:1:21: expected 'while' in do/while loop"),
    ("void f(int x) \{ do ; x = 1; \}\n", "S29-v02 1:22: expected 'while' in do/while loop", "error: t.c:1:22: expected 'while' in do/while loop"),
    ("void f(void) \{ do ; \}\n", "S29-v03 1:21: expected 'while' in do/while loop", "error: t.c:1:21: expected 'while' in do/while loop"),
    ("void f(void) \{ do \{\} 1; \}\n", "S29-v04 1:22: expected 'while' in do/while loop", "error: t.c:1:22: expected 'while' in do/while loop"),
    ("void f(void) \{ do ;\n", "S29-v05 1:20: expected 'while' in do/while loop", "error: t.c:1:20: expected 'while' in do/while loop"),
    ("void f(void) \{ do do ; while (0); (1); \}\n", "S29-v06 1:35: expected 'while' in do/while loop", "error: t.c:1:35: expected 'while' in do/while loop"),
    ("void f(void) \{ do ; @ \}\n", "S29-v07 1:21: expected 'while' in do/while loop", "error: t.c:1:21: expected 'while' in do/while loop"),
    ("void f(int a) \{ int b = a ? 1 2; \}\n", "S29-c11 1:31: expected ':'", "error: t.c:1:31: expected ':'"),
    ("void f(int a) \{ int b = a ? 1 ; \}\n", "S29-c12 1:31: expected ':'", "error: t.c:1:31: expected ':'"),
    ("void f(int a) \{ int b = a ? 1\n", "S29-c13 1:30: expected ':'", "error: t.c:1:30: expected ':'"),
    ("void f(int a) \{ int b = a ? a ? 1 : 2 3; \}\n", "S29-c14 1:39: expected ':'", "error: t.c:1:39: expected ':'"),
    ("void f(int a) \{ int b = (a ? 1); \}\n", "S29-c15 1:31: expected ':'", "error: t.c:1:31: expected ':'"),
    ("void f(int a) \{ int b = a ? 1 @; \}\n", "S29-c16 1:31: expected ':'", "error: t.c:1:31: expected ':'"),
    ("void f(int a) \{ int b = a ? 1\n 2; \}\n", "S29-c17 2:2: expected ':'", "error: t.c:2:2: expected ':'"),
    ("void f(void) \{ int a;\n", "S29-y01 1:22: expected '\}'", "error: t.c:1:22: expected '\}'"),
    ("struct S \{ int a;\n", "S29-y02 1:18: expected '\}'", "error: t.c:1:18: expected '\}'"),
    ("int a[2] = \{ 1, 2 ;\n", "S29-y03 1:19: expected '\}'", "error: t.c:1:19: expected '\}'"),
    ("enum E \{ A, B ;\n", "S29-y04 1:15: expected '= constant-expression' or end of enumerator definition", "error: t.c:1:15: expected '= constant-expression' or end of enumerator definition"),
    ("enum E \{ A B \};\n", "S29-y05 1:11: missing ',' between enumerators", "error: t.c:1:11: missing ',' between enumerators"),
    ("int a[2] = \{ 1 2 \};\n", "S29-y06 1:16: expected '\}'", "error: t.c:1:16: expected '\}'"),
    ("void f(void) \{ int a[2] = \{ 1, 2; \}\n", "S29-y07 1:33: unexpected ';' before '\}'", "error: t.c:1:33: unexpected ';' before '\}'"),
    ("int a = \{ 1 ;\n", "S29-y08 1:13: expected '\}'", "error: t.c:1:13: expected '\}'"),
    ("void f(void) \{ if (1) \{ int a;\n", "S29-y09 1:31: expected '\}'", "error: t.c:1:31: expected '\}'"),
    ("enum E \{ A\n", "S29-y10 1:11: expected '= constant-expression' or end of enumerator definition", "error: t.c:1:11: expected '= constant-expression' or end of enumerator definition"),
    ("enum E \{ A = 1 B \};\n", "S29-y11 1:15: missing ',' between enumerators", "error: t.c:1:15: missing ',' between enumerators"),
    ("enum E \{ A = 1 ;\n", "S29-y12 1:16: expected '\}' or ','", "error: t.c:1:16: expected '\}' or ','"),
    ("enum E \{ A = 1\n", "S29-y14 1:15: expected '\}' or ','", "error: t.c:1:15: expected '\}' or ','"),
    ("int f(void) \{ \{ return 0; \}\n", "S29-y15 1:28: expected '\}'", "error: t.c:1:28: expected '\}'"),
    ("struct T \{ int a; \} t = \{ 1 2 \};\n", "S29-y16 1:29: expected '\}'", "error: t.c:1:29: expected '\}'"),
    ("int a[2] = \{ 1, 2 \};\nint b[2] = \{ 1 2;\n", "S29-y17 2:16: expected '\}'", "error: t.c:2:16: expected '\}'"),
    ("enum E \{ A __attribute__((unused)) B \};\n", "S29-y18 1:35: missing ',' between enumerators", "error: t.c:1:35: missing ',' between enumerators"),
    ("enum E \{ A 1 \};\n", "S29-y19 1:12: expected '= constant-expression' or end of enumerator definition", "error: t.c:1:12: expected '= constant-expression' or end of enumerator definition"),
    ("int a[2] = \{ [0] = 1 2 \};\n", "S29-y20 1:22: expected '\}'", "error: t.c:1:22: expected '\}'"),
    ("enum E \{ A = sizeof \"s\" @ \} x;\n", "RF32-e1 1:25: expected '\}' or ','", "error: t.c:1:25: expected '\}' or ','"),
    ("enum E \{ A = sizeof \"s\" \"t\" @ \} x;\n", "RF32-e2 1:29: expected '\}' or ','", "error: t.c:1:29: expected '\}' or ','"),
    ("int x = sizeof(int[2])\{1,2\}[0];\n", "RF32-a01 accepted", ""),
    ("int a[2]; int x = sizeof (a)[1];\n", "RF32-a02 accepted", ""),
    ("void f(int T) \{ typedef int T; \}\n", "S30-b1 1:29: redefinition of 'T' as different kind of symbol", "error: t.c:1:29: redefinition of 'T' as different kind of symbol"),
    ("void f(enum \{ A \} x) \{ typedef int A; \}\n", "S30-b2 1:36: redefinition of 'A' as different kind of symbol", "error: t.c:1:36: redefinition of 'A' as different kind of symbol"),
    ("void f(a) int a; \{ typedef int a; \}\n", "S30-b3 1:32: redefinition of 'a' as different kind of symbol", "error: t.c:1:32: redefinition of 'a' as different kind of symbol"),
    ("void f(int A) \{ enum \{ A \}; \}\n", "S30-b4 1:24: redefinition of 'A'", "error: t.c:1:24: redefinition of 'A'"),
    ("void f(enum \{ A \} x) \{ int A; \}\n", "S30-b5 1:28: redefinition of 'A' as different kind of symbol", "error: t.c:1:28: redefinition of 'A' as different kind of symbol"),
    ("void f(enum \{ A \} x) \{ enum \{ A \}; \}\n", "S30-b6 1:31: redefinition of enumerator 'A'", "error: t.c:1:31: redefinition of enumerator 'A'"),
    ("void f(a) int a; \{ enum \{ a \}; \}\n", "S30-b7 1:27: redefinition of 'a'", "error: t.c:1:27: redefinition of 'a'"),
    ("void f(int T) \{ \{ typedef int T; \} \}\n", "S30-b8 accepted", ""),
    ("void f(int T) \{ (void)(\{ typedef int T; 0; \}); \}\n", "S30-b9 accepted", ""),
    ("void f(int i) \{ for (int i = 0; i < 1; i++) ; \}\n", "S30-b10 accepted", ""),
    ("void f(int T) \{ for (typedef int T;;) break; \}\n", "S30-b11 accepted", ""),
    ("typedef int T; void f(void) \{ int T; \} int T;\n", "R1-s01 1:44: redefinition of 'T' as different kind of symbol", "error: t.c:1:44: redefinition of 'T' as different kind of symbol"),
    ("enum \{ f \}; int f(f) int f; \{ return 0; \}\n", "R1-s02 1:17: redefinition of 'f' as different kind of symbol", "error: t.c:1:17: redefinition of 'f' as different kind of symbol"),
    ("void g(void) \{ typedef int T; \{ int T; \} T y; \}\n", "R1-s03 accepted", ""),
    ("void g(void) \{ enum \{ A \}; \{ int A; \} int A; \}\n", "R1-s04 1:43: redefinition of 'A' as different kind of symbol", "error: t.c:1:43: redefinition of 'A' as different kind of symbol"),
    ("void g(void) \{ enum \{ A \}; \{ enum \{ A \}; \} enum \{ A \}; \}\n", "R1-s05 1:51: redefinition of enumerator 'A'", "error: t.c:1:51: redefinition of enumerator 'A'"),
    ("typedef int T; void f(int T); T z;\n", "R1-s06 accepted", ""),
    ("void g(int a) \{ __attribute__((unused)) a; \}\n", "R1-s07 1:41: expected identifier or '('", "error: t.c:1:41: expected identifier or '('"),
    ("void g(void) \{ int a; \{ __attribute__((unused)) a; \} \}\n", "R1-s08 1:49: expected identifier or '('", "error: t.c:1:49: expected identifier or '('"),
    ("void f(int L) \{ goto L; L: ; \}\n", "S30-b12 accepted", ""),
    ("void f(int x) \{ typedef int f; \}\n", "S30-b13 accepted", ""),
    ("void f(int T) \{ \} typedef int T;\n", "S30-b14 accepted", ""),
    ("void f(int T) \{ void g(int T); \}\n", "S30-b15 accepted", ""),
    ("typedef int T; void f(T x) \{ int T; \}\n", "S30-b16 accepted", ""),
    ("void f(enum \{ A \} x) \{ int y = A; \}\n", "S30-b17 accepted", ""),
    ("int g(a) int a; \{ int a; return a; \}\n", "NL-c01 1:23: redefinition of 'a'", "error: t.c:1:23: redefinition of 'a'"),
    ("int g(g) int g; \{ int g = 1; return g; \}\n", "NL-c02 1:23: redefinition of 'g'", "error: t.c:1:23: redefinition of 'g'"),
    ("void f(int x) \{ int x; \}\n", "NL-c03 1:21: redefinition of 'x'", "error: t.c:1:21: redefinition of 'x'"),
    ("int f(void) \{ int a; int a; return a; \}\n", "NL-c04 1:26: redefinition of 'a'", "error: t.c:1:26: redefinition of 'a'"),
    ("int (*f(int a))(int b) \{ int a; return 0; \}\n", "NL-c10 1:30: redefinition of 'a'", "error: t.c:1:30: redefinition of 'a'"),
    ("void f(int x) \{ extern int x; \}\n", "NL-c11 1:28: extern declaration of 'x' follows non-extern declaration", "error: t.c:1:28: extern declaration of 'x' follows non-extern declaration"),
    ("void f(int x) \{ static int x; \}\n", "NL-c12 1:28: redefinition of 'x'", "error: t.c:1:28: redefinition of 'x'"),
    ("void f(int x) \{ int x(void); \}\n", "NL-c13 1:21: redefinition of 'x' as different kind of symbol", "error: t.c:1:21: redefinition of 'x' as different kind of symbol"),
    ("typedef int T; void f(T T) \{ int T; \}\n", "NL-c16 1:34: redefinition of 'T'", "error: t.c:1:34: redefinition of 'T'"),
    ("typedef int T; int g(a) T a; \{ int a; return a; \}\n", "NL-c17 1:36: redefinition of 'a'", "error: t.c:1:36: redefinition of 'a'"),
    ("int f(void) \{ extern int a; int a; return a; \}\n", "NL-c19 1:33: non-extern declaration of 'a' follows extern declaration", "error: t.c:1:33: non-extern declaration of 'a' follows extern declaration"),
    ("int f(void) \{ int a; extern int a; return a; \}\n", "NL-c20 1:33: extern declaration of 'a' follows non-extern declaration", "error: t.c:1:33: extern declaration of 'a' follows non-extern declaration"),
    ("int f(int f) \{ int f; return 0; \}\n", "NL-c23 1:20: redefinition of 'f'", "error: t.c:1:20: redefinition of 'f'"),
    ("void f(int x, int y) \{ int y; \}\n", "NL-c24 1:28: redefinition of 'y'", "error: t.c:1:28: redefinition of 'y'"),
    ("void f(int x) \{ int a, x; \}\n", "NL-c25 1:24: redefinition of 'x'", "error: t.c:1:24: redefinition of 'x'"),
    ("void f(int x) \{ int x = x; \}\n", "NL-c29 1:21: redefinition of 'x'", "error: t.c:1:21: redefinition of 'x'"),
    ("void f(int x) \{ register int x; \}\n", "NL-c30 1:30: redefinition of 'x'", "error: t.c:1:30: redefinition of 'x'"),
    ("int f(void) \{ static int a; static int a; return a; \}\n", "NL-c31 1:40: redefinition of 'a'", "error: t.c:1:40: redefinition of 'a'"),
    ("void f(void) \{ for (int i = 0, i = 1; ;) ; \}\n", "NL-c33 1:32: redefinition of 'i'", "error: t.c:1:32: redefinition of 'i'"),
    ("int f(void) \{ extern int a; int a(void); return 0; \}\n", "NL-c34 1:33: redefinition of 'a' as different kind of symbol", "error: t.c:1:33: redefinition of 'a' as different kind of symbol"),
    ("int f(void) \{ int a; int a(void); return 0; \}\n", "NL-c35 1:26: redefinition of 'a' as different kind of symbol", "error: t.c:1:26: redefinition of 'a' as different kind of symbol"),
    ("void f(int x) \{ _Static_assert(1, \"\"); int x; \}\n", "NL-c40 1:44: redefinition of 'x'", "error: t.c:1:44: redefinition of 'x'"),
    ("void f(int *x) \{ int *x; \}\n", "NL-c45 1:23: redefinition of 'x'", "error: t.c:1:23: redefinition of 'x'"),
    ("void f(int x[3]) \{ int *x; \}\n", "NL-c46 1:25: redefinition of 'x'", "error: t.c:1:25: redefinition of 'x'"),
    ("int f(void) \{ int a; int a; return a; \} int y = ;\n", "NL-o2 1:26: redefinition of 'a'", "error: t.c:1:26: redefinition of 'a'"),
    ("int f(void) \{ static int a; extern int a; return a; \}\n", "NL-s02 1:40: non-static declaration of 'a' follows static declaration", "error: t.c:1:40: non-static declaration of 'a' follows static declaration"),
    ("int f(void) \{ extern int a; static int a; return a; \}\n", "NL-s03 1:40: static declaration of 'a' follows non-static declaration", "error: t.c:1:40: static declaration of 'a' follows non-static declaration"),
    ("int f(void) \{ int g(void); int g; return 0; \}\n", "NL-s10 1:32: redefinition of 'g' as different kind of symbol", "error: t.c:1:32: redefinition of 'g' as different kind of symbol"),
    ("int f(void) \{ int g(void); extern int g; return 0; \}\n", "NL-s11 1:39: redefinition of 'g' as different kind of symbol", "error: t.c:1:39: redefinition of 'g' as different kind of symbol"),
    ("int f(int x) \{ switch (x) \{ case 1: ; int a; case 2: ; int a; \} return 0; \}\n", "NL-s16 1:60: redefinition of 'a'", "error: t.c:1:60: redefinition of 'a'"),
    ("void f(int g(void)) \{ int g(void); \}\n", "NL-s19 1:27: redefinition of 'g' as different kind of symbol", "error: t.c:1:27: redefinition of 'g' as different kind of symbol"),
    ("int x; int f(void) \{ int x; extern int x; return 0; \}\n", "NL-s26 1:40: extern declaration of 'x' follows non-extern declaration", "error: t.c:1:40: extern declaration of 'x' follows non-extern declaration"),
    ("void c(int *); int f(void) \{ int a __attribute__((cleanup(c))) = 0; int a; return 0; \}\n", "NL-s27 1:73: redefinition of 'a'", "error: t.c:1:73: redefinition of 'a'"),
    ("int f(int x) \{ extern int x(void); return 0; \}\n", "NL-s31 1:27: redefinition of 'x' as different kind of symbol", "error: t.c:1:27: redefinition of 'x' as different kind of symbol"),
    ("int f(void) \{ int (a); int a; return 0; \}\n", "NL-s32 1:28: redefinition of 'a'", "error: t.c:1:28: redefinition of 'a'"),
    ("int f(void) \{ static int a; int a; return a; \}\n", "NL-s34 1:33: non-static declaration of 'a' follows static declaration", "error: t.c:1:33: non-static declaration of 'a' follows static declaration"),
    ("int f(void) \{ int a; static int a; return a; \}\n", "NL-s35 1:33: redefinition of 'a'", "error: t.c:1:33: redefinition of 'a'"),
    ("void f(int n, int a[n]) \{ int n; \}\n", "NL-s37 1:31: redefinition of 'n'", "error: t.c:1:31: redefinition of 'n'"),
    ("int f(void) \{ int a; __typeof__(a) a; return 0; \}\n", "NL-s38 1:36: redefinition of 'a'", "error: t.c:1:36: redefinition of 'a'"),
    ("int f(void) \{ extern int a; int a = 1; return a; \}\n", "NL-s43 1:33: non-extern declaration of 'a' follows extern declaration", "error: t.c:1:33: non-extern declaration of 'a' follows extern declaration"),
    ("int f(void) \{ _Thread_local static int a; extern _Thread_local int a; return 0; \}\n", "NL-s44 1:68: non-static declaration of 'a' follows static declaration", "error: t.c:1:68: non-static declaration of 'a' follows static declaration"),
    ("int f(int x, ...) \{ int x; return 0; \}\n", "NL-s46 1:25: redefinition of 'x'", "error: t.c:1:25: redefinition of 'x'"),
    ("int f(void) \{ static int a; static int a = 1; return a; \}\n", "NL-s47 1:40: redefinition of 'a'", "error: t.c:1:40: redefinition of 'a'"),
    ("int f(void) \{ extern int a; extern int a; int a; return a; \}\n", "NL-s48 1:47: non-extern declaration of 'a' follows extern declaration", "error: t.c:1:47: non-extern declaration of 'a' follows extern declaration"),
    ("void f(int x) \{ int y; extern int x; \}\n", "NL-s49 1:35: extern declaration of 'x' follows non-extern declaration", "error: t.c:1:35: extern declaration of 'x' follows non-extern declaration"),
    ("void f(int x) \{ int x @ \}\n", "NL-d1 1:21: redefinition of 'x'", "error: t.c:1:21: redefinition of 'x'"),
    ("void f(int x) \{ int x int \}\n", "NL-d2 1:21: redefinition of 'x'", "error: t.c:1:21: redefinition of 'x'"),
    ("void f(int x) \{ struct S \{ int a; \} int x @ \}\n", "NL-e1 1:36: expected ';' after struct", "error: t.c:1:36: expected ';' after struct"),
    ("int f(void) \{ int a; int a(void) @ \}\n", "NL-e2 1:26: redefinition of 'a' as different kind of symbol", "error: t.c:1:26: redefinition of 'a' as different kind of symbol"),
    ("int f(void) \{ static int a; int a int b; \}\n", "NL-e3 1:33: non-static declaration of 'a' follows static declaration", "error: t.c:1:33: non-static declaration of 'a' follows static declaration"),
    ("int f(void) \{ extern int a; int (a)(void) @ \}\n", "NL-e4 1:34: redefinition of 'a' as different kind of symbol", "error: t.c:1:34: redefinition of 'a' as different kind of symbol"),
    ("void f(int x) \{ int x[2]; \}\n", "NL-c36 1:21: redefinition of 'x' with a different type: 'int[2]' vs 'int'", "error: t.c:1:21: redefinition of 'x'"),
    ("void f(int x) \{ long x; \}\n", "NL-c41 1:22: redefinition of 'x' with a different type: 'long' vs 'int'", "error: t.c:1:22: redefinition of 'x'"),
    ("int f(void) \{ int a; long a; return 0; \}\n", "NL-c42 1:27: redefinition of 'a' with a different type: 'long' vs 'int'", "error: t.c:1:27: redefinition of 'a'"),
    ("int g(a) int a; \{ char a; return 0; \}\n", "NL-c43 1:24: redefinition of 'a' with a different type: 'char' vs 'int'", "error: t.c:1:24: redefinition of 'a'"),
    ("void f(int x) \{ const int x = 1; \}\n", "NL-c44 1:27: redefinition of 'x' with a different type: 'const int' vs 'int'", "error: t.c:1:27: redefinition of 'x'"),
    ("void f(int g(void)) \{ int g; \}\n", "NL-s18 1:27: redefinition of 'g' with a different type: 'int' vs 'int (*)(void)'", "error: t.c:1:27: redefinition of 'g'"),
    ("void f(int x) \{ struct S \{ int a; \} x int; \}\n", "NL-d3 1:37: redefinition of 'x' with a different type: 'struct S' vs 'int'", "error: t.c:1:37: redefinition of 'x'"),
    ("void f(int x) \{ \{ int x; \} \}\n", "NL-c05 accepted", ""),
    ("void f(int x) \{ for (int x = 0; x < 1; x++) ; \}\n", "NL-c06 accepted", ""),
    ("void f(int x) \{ (void)(\{ int x = 1; x; \}); \}\n", "NL-c07 accepted", ""),
    ("void f(void (*cb)(int x)) \{ int x; \}\n", "NL-c08 accepted", ""),
    ("int (*f(int a))(int b) \{ int b; return 0; \}\n", "NL-c09 accepted", ""),
    ("int f(void) \{ extern int a; extern int a; return a; \}\n", "NL-c18 accepted", ""),
    ("void f(int x) \{ if (x) \{ int x; \} \}\n", "NL-c21 accepted", ""),
    ("void f(int x) \{ struct x \{ int m; \} s; x: ; \}\n", "NL-c22 accepted", ""),
    ("int g(a) int a; \{ \{ int a; \} return a; \}\n", "NL-c27 accepted", ""),
    ("void f(int x) \{ void g(int x); \}\n", "NL-c28 accepted", ""),
    ("int f(void) \{ int g(void); int g(void); return 0; \}\n", "NL-c37 accepted", ""),
    ("int f(void) \{ typedef int T; typedef int T; return 0; \}\n", "NL-c38 accepted", ""),
    ("static int a; int f(void) \{ extern int a; extern int a; return a; \}\n", "NL-s01 accepted", ""),
    ("int f(void) \{ for (int i = 0;;) \{ int i; \} \}\n", "NL-s04 accepted", ""),
    ("int f(void) \{ for (int i = 0; i < 1; i++) ; for (int i = 0; i < 1; i++) ; return 0; \}\n", "NL-s06 accepted", ""),
    ("int f(void) \{ int i; for (int i = 0; i < 1; i++) ; return i; \}\n", "NL-s07 accepted", ""),
    ("int f(void) \{ struct \{ int a; \} s; int a; return s.a + a; \}\n", "NL-s14 accepted", ""),
    ("int f(void) \{ struct a \{ int a; \} a; return 0; \}\n", "NL-s15 accepted", ""),
    ("int f(int x) \{ switch (x) \{ int a; case 1: \{ int a; \} \} return 0; \}\n", "NL-s17 accepted", ""),
    ("void f(int x) \{ typedef void (*F)(int x); int (*p)(int x); \}\n", "NL-s20 accepted", ""),
    ("static int a; static int a; int b; int b; extern int b;\n", "NL-s21 accepted", ""),
    ("int f(void) \{ int a; \{ extern int a; \} return a; \}\n", "NL-s25 accepted", ""),
    ("int f(void) \{ enum E \{ A \}; enum E e; int E = 0; return E + e; \}\n", "NL-s29 accepted", ""),
    ("int f(void) \{ int a; int b = sizeof(struct \{ int a; \}); return a + b; \}\n", "NL-s33 accepted", ""),
    ("int f(void) \{ extern int g(void); int g(void); static int h; return 0; \}\n", "NL-s36 accepted", ""),
    ("int f(void) \{ int a = (\{ int a = 1; a; \}); return a; \}\n", "NL-s40 accepted", ""),
    ("int f(void) \{ void g(); void g(int); return 0; \}\n", "NL-s41 accepted", ""),
    ("int f(void) \{ extern int a[]; extern int a[3]; return 0; \}\n", "NL-s42 accepted", ""),
    ("int f(void) \{ int g(void); \{ int g; \} return 0; \}\n", "NL-s45 accepted", ""),
    ("int f(void) \{ extern int a; extern int a; int b; static int a; return 0; \}\n", "NL-n66 1:61: static declaration of 'a' follows non-static declaration", "error: t.c:1:61: static declaration of 'a' follows non-static declaration"),
    ("int f(void) \{ extern int a; static int a = 1; return 0; \}\n", "NL-m27 1:40: static declaration of 'a' follows non-static declaration", "error: t.c:1:40: static declaration of 'a' follows non-static declaration"),
    ("int f(void) \{ static _Thread_local int a; static int a; return 0; \}\n", "NL-m44 1:54: redefinition of 'a'", "error: t.c:1:54: redefinition of 'a'"),
    ("int f(void) \{ int A; enum \{ A \}; return 0; \}\n", "NL-n15 1:29: redefinition of 'A'", "error: t.c:1:29: redefinition of 'A'"),
    ("int f(void) \{ enum \{ A \}; int A; return 0; \}\n", "NL-n14 1:31: redefinition of 'A' as different kind of symbol", "error: t.c:1:31: redefinition of 'A' as different kind of symbol"),
    ("int f(void) \{ enum \{ A \}; enum \{ A \}; return 0; \}\n", "NL-n16 1:34: redefinition of enumerator 'A'", "error: t.c:1:34: redefinition of enumerator 'A'"),
    ("int f(void) \{ typedef int T; int T; return 0; \}\n", "NL-n11 1:34: redefinition of 'T' as different kind of symbol", "error: t.c:1:34: redefinition of 'T' as different kind of symbol"),
    ("int f(void) \{ int a, a; return 0; \}\n", "NL-n01 1:22: redefinition of 'a'", "error: t.c:1:22: redefinition of 'a'"),
    ("int f(void) \{ static int a, a; return 0; \}\n", "NL-n05 1:29: redefinition of 'a'", "error: t.c:1:29: redefinition of 'a'"),
    ("int f(void) \{ int a, a(void); return 0; \}\n", "NL-n08 1:22: redefinition of 'a' as different kind of symbol", "error: t.c:1:22: redefinition of 'a' as different kind of symbol"),
    ("void f(void) \{ int x; int (*p)(int x) = 0; int x; \}\n", "NL-n44 1:48: redefinition of 'x'", "error: t.c:1:48: redefinition of 'x'"),
    ("int f(void) \{ for (static int i, i;;) ; \}\n", "NL-m02 1:34: redefinition of 'i'", "error: t.c:1:34: redefinition of 'i'"),
    ("int f(int x) \{ switch (x) \{ case 1: ; int y; break; default: ; int y; \} return 0; \}\n", "NL-n24 1:68: redefinition of 'y'", "error: t.c:1:68: redefinition of 'y'"),
    ("int f(void) \{ int a; L: int a; return 0; \}\n", "NL-n25 1:29: redefinition of 'a'", "error: t.c:1:29: redefinition of 'a'"),
    ("int f(void) \{ int a; int b = (\{ int a = 1; a; \}), a; return b; \}\n", "NL-n20 1:51: redefinition of 'a'", "error: t.c:1:51: redefinition of 'a'"),
    ("int f(int x) \{ int y = (\{ int x = 1; x; \}); int x; return y; \}\n", "NL-n21 1:49: redefinition of 'x'", "error: t.c:1:49: redefinition of 'x'"),
    ("int f(void) \{ int a; \{ int b; \} int a; return 0; \}\n", "NL-n37 1:37: redefinition of 'a'", "error: t.c:1:37: redefinition of 'a'"),
    ("int f(void) \{ int a; \{ extern int a; \} int a; return 0; \}\n", "NL-n38 1:44: redefinition of 'a'", "error: t.c:1:44: redefinition of 'a'"),
    ("int f(void) \{ extern int a; \{ extern int a; int a; \} return 0; \}\n", "NL-m22 1:49: non-extern declaration of 'a' follows extern declaration", "error: t.c:1:49: non-extern declaration of 'a' follows extern declaration"),
    ("int f(void) \{ extern int a; \{ static int a; extern int a; \} return 0; \}\n", "NL-m87 1:56: non-static declaration of 'a' follows static declaration", "error: t.c:1:56: non-static declaration of 'a' follows static declaration"),
    ("int f(int x) \{ extern int y; \{ int x; extern int y; \} int y; return 0; \}\n", "NL-m88 1:59: non-extern declaration of 'y' follows extern declaration", "error: t.c:1:59: non-extern declaration of 'y' follows extern declaration"),
    ("int f(void) \{ int a; extern int a = 1; return 0; \}\n", "NL-n59 1:33: extern declaration of 'a' follows non-extern declaration", "error: t.c:1:33: extern declaration of 'a' follows non-extern declaration"),
    ("int f(void) \{ int a; int ; int a; return 0; \}\n", "NL-n72 1:32: redefinition of 'a'", "error: t.c:1:32: redefinition of 'a'"),
    ("int f(void) \{ int a; int a \}\n", "NL-n67 1:26: redefinition of 'a'", "error: t.c:1:26: redefinition of 'a'"),
    ("int f(void) \{ int a; int a\n", "NL-n71 1:26: redefinition of 'a'", "error: t.c:1:26: redefinition of 'a'"),
    ("int f(void) \{ int a; extern int b; int b; int a; return 0; \}\n", "NL-m59 1:40: non-extern declaration of 'b' follows extern declaration", "error: t.c:1:40: non-extern declaration of 'b' follows extern declaration"),
    ("int f(void)\n\{\n  int a;\n  int\n    a;\n  return 0;\n\}\n", "NL-n76 5:5: redefinition of 'a'", "error: t.c:5:5: redefinition of 'a'"),
    ("typedef int T; int f(void) \{ T T, U; return 0; \}\n", "NL-m53 accepted", ""),
    ("int f(void) \{ extern int a, a; return a; \}\n", "NL-n03 accepted", ""),
    ("int f(void) \{ typedef int a, a; return 0; \}\n", "NL-n10 accepted", ""),
    ("int f(void) \{ int g(int a), a; return 0; \}\n", "NL-n45 accepted", ""),
    ("int f(void) \{ int a, g(int a); return 0; \}\n", "NL-n46 accepted", ""),
    ("int f(void) \{ for (extern int i, i;;) ; \}\n", "NL-m01 accepted", ""),
    ("int f(void) \{ for (int i;;) \{ extern int i; \} \}\n", "NL-m03 accepted", ""),
    ("int f(void) \{ for (extern int i;;) ; \}\n", "NL-n32 accepted", ""),
    ("int f(int x) \{ switch (x) \{ int x; case 1: ; \} return 0; \}\n", "NL-n23 accepted", ""),
    ("int f(void) \{ \{ extern int a; \} int a; return a; \}\n", "NL-n39 accepted", ""),
    ("int f(void) \{ typedef int T; \{ typedef long T; \} typedef int T; return 0; \}\n", "NL-m50 accepted", ""),
    ("int f(void) \{ typedef int T; \{ int T; \} T y = 0; return y; \}\n", "NL-n13 accepted", ""),
    ("static int a; int f(void) \{ int a; \{ extern int a; \} return a; \}\n", "NL-n49 accepted", ""),
    ("int f(void) \{ static int a; \{ extern int a; \} return a; \}\n", "NL-n60 accepted", ""),
    ("int f(void) \{ int f; return f; \}\n", "NL-n62 accepted", ""),
    ("int f(void) \{ int a = (\{ int b = 0; b; \}), b; return a + b; \}\n", "NL-m21 accepted", ""),
    ("typedef int F(void); void g(void) \{ F f; F f; \}\n", "NL-a23 accepted", ""),
    ("typedef int F(void); void g(void) \{ F f; int f(void); \}\n", "NL-a24 accepted", ""),
    ("typedef int F(void); void g(void) \{ extern F f; F f; \}\n", "NL-a25 accepted", ""),
    ("int h(void); void g(void) \{ __typeof__(h) k; __typeof__(h) k; \}\n", "NL-a26 accepted", ""),
    ("typedef int F(void); void g(void) \{ F f; extern F f; \}\n", "NL-a47 accepted", ""),
    ("typedef int F(void); void g(void) \{ F (f); F f; \}\n", "NL-b11 accepted", ""),
    ("typedef int F(void); typedef F G; void g(void) \{ G f; G f; \}\n", "NL-p08 accepted", ""),
    ("int h(void); void g(void) \{ __typeof__((h)) k; typeof(h) k; \}\n", "NL-p09 accepted", ""),
    ("int h(void) \{ return 0; \} void g(void) \{ __typeof__(h) k; __typeof__(h) k; \}\n", "NL-p25 accepted", ""),
    ("int h(a) int a; \{ return a; \} void g(void) \{ __typeof__(h) k; __typeof__(h) k; \}\n", "NL-p26 accepted", ""),
    ("typedef int F(void); void g(void) \{ __typeof__(F) k; __typeof__(F) k; \}\n", "NL-p07 accepted", ""),
    ("void g(void) \{ __typeof__(int (void)) k; __typeof__(int (void)) k; \}\n", "NL-p36 accepted", ""),
    ("typedef int F(void); void g(void) \{ F f; __typeof__(f) k; __typeof__(f) k; \}\n", "NL-p37 accepted", ""),
    ("typedef int F(void); void g(void) \{ F extern f; F f; \}\n", "NL-p60 accepted", ""),
    ("typedef int F(void); void g(void) \{ F f; int f; \}\n", "NL-r31 1:46: redefinition of 'f' as different kind of symbol", "error: t.c:1:46: redefinition of 'f' as different kind of symbol"),
    ("typedef int F(void); void g(void) \{ int f; F f; \}\n", "NL-b09 1:46: redefinition of 'f' as different kind of symbol", "error: t.c:1:46: redefinition of 'f' as different kind of symbol"),
    ("typedef int F(void); void g(int f) \{ F f; \}\n", "NL-b10 1:40: redefinition of 'f' as different kind of symbol", "error: t.c:1:40: redefinition of 'f' as different kind of symbol"),
    ("int h(void); void g(void) \{ __typeof__(h) k; int k; \}\n", "NL-b30 1:50: redefinition of 'k' as different kind of symbol", "error: t.c:1:50: redefinition of 'k' as different kind of symbol"),
    ("typedef int F(void); void g(void) \{ F f; F f @ \}\n", "NL-b07 1:45: expected ';' at end of declaration", "error: t.c:1:45: expected ';' at end of declaration"),
    ("typedef int F(void); void g(void) \{ F f; F *f; \}\n", "NL-p02 1:45: redefinition of 'f' as different kind of symbol", "error: t.c:1:45: redefinition of 'f' as different kind of symbol"),
    ("typedef int F(void); void g(void) \{ F f; F *f @ \}\n", "NL-p41 1:45: redefinition of 'f' as different kind of symbol", "error: t.c:1:45: redefinition of 'f' as different kind of symbol"),
    ("typedef int F(void); typedef F *P; void g(void) \{ P p; P p; \}\n", "NL-p39 1:58: redefinition of 'p'", "error: t.c:1:58: redefinition of 'p'"),
    ("int h(void); void g(void) \{ int h; __typeof__(h) k; __typeof__(h) k; \}\n", "NL-p13 1:67: redefinition of 'k'", "error: t.c:1:67: redefinition of 'k'"),
    ("void g(void) \{ __typeof__(1 + 1) k; __typeof__(1 + 1) k; \}\n", "NL-p06 accepted (clang 1:55: redefinition of 'k' - typeof of an expression the parser cannot type)", ""),
    ("int (*fp)(void); void g(void) \{ __typeof__(*fp) k; __typeof__(*fp) k; \}\n", "NL-t01 accepted", ""),
    ("int (*fp)(void); void g(void) \{ __typeof__(*fp) k; int k; \}\n", "NL-t02 accepted (clang 1:56: redefinition of 'k' as different kind of symbol - typeof of an expression the parser cannot type)", ""),
    ("int (*fp)(void); typedef __typeof__(*fp) T; void g(void) \{ T k; T k; \}\n", "NL-t16 accepted", ""),
    ("int (*fp)(void); void g(void) \{ __typeof__(*fp) h; __typeof__(h) k; __typeof__(h) k; \}\n", "NL-t17 accepted", ""),
    ("int (*fp)(void); void g(void) \{ typedef int k; __typeof__(*fp) k; \}\n", "NL-t06 1:64: redefinition of 'k' as different kind of symbol", "error: t.c:1:64: redefinition of 'k' as different kind of symbol"),
    ("int x; void g(void) \{ __typeof__(x) k; __typeof__(x) k; \}\n", "NL-t12 1:54: redefinition of 'k'", "error: t.c:1:54: redefinition of 'k'"),
    ("struct S \{ const : 3; int y; \};\n", "S30-m1 1:18: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int", "error: t.c:1:18: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int"),
    ("struct S \{ int x; const : 3, y : 2; \};\n", "S30-m2 1:25: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int", "error: t.c:1:25: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int"),
    ("struct S \{ volatile : 1; \};\n", "S30-m3 1:21: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int", "error: t.c:1:21: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int"),
    ("struct S \{ const __attribute__((packed)) : 3; \};\n", "S30-m4 1:42: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int", "error: t.c:1:42: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int"),
    ("struct S \{ const : 3 __attribute__((aligned(4))); \};\n", "S30-m5 1:18: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int", "error: t.c:1:18: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int"),
    ("struct S \{ const x : 3, : 2; \};\n", "S30-m6 1:18: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int", "error: t.c:1:18: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int"),
    ("struct S \{ __extension__ const : 3; \};\n", "S30-m7 1:32: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int", "error: t.c:1:32: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int"),
    ("struct S \{ const : 3 \};\n", "S30-m8 1:18: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int", "error: t.c:1:18: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int"),
    ("struct S \{ _Atomic : 3; \};\n", "S30-m9 1:20: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int", "error: t.c:1:20: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int"),
    ("void f(void) \{ struct S \{ const : 3; \} s; \}\n", "S30-m10 1:33: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int", "error: t.c:1:33: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int"),
    ("struct S \{ int : 3; int y; \};\n", "S30-m11 accepted", ""),
    ("void f(void) \{\n  struct S \{ int a[(\{ int *@; 1; \})]; \};\n\}\n", "S30-d1 2:28: expected identifier or '('", "error: t.c:2:28: expected identifier or '('"),
    ("void f(void) \{ struct S \{ int a[(\{ int *@; 1; \})]; \}; \}\n", "S30-d2 1:41: expected identifier or '('", "error: t.c:1:41: expected identifier or '('"),
    ("struct S \{ int *@; \};\n", "S30-d3 1:17: expected member name or ';' after declaration specifiers", "error: t.c:1:17: expected member name or ';' after declaration specifiers"),
    ("struct S \{ struct T \{ int *@; \} t; \};\n", "S30-d4 1:28: expected member name or ';' after declaration specifiers", "error: t.c:1:28: expected member name or ';' after declaration specifiers"),
    ("void f(void) \{ struct S \{ int a[(\{ int x, *@; 1; \})]; \}; \}\n", "S30-d5 1:44: expected identifier or '('", "error: t.c:1:44: expected identifier or '('"),
    ("void f(void) \{ struct S \{ int a[(\{ struct U \{ int *@; \} u; 1; \})]; \}; \}\n", "S30-d6 1:52: expected member name or ';' after declaration specifiers", "error: t.c:1:52: expected member name or ';' after declaration specifiers"),
    ("struct S \{ int (*@); \};\n", "S30-d7 1:18: expected member name or ';' after declaration specifiers", "error: t.c:1:18: expected member name or ';' after declaration specifiers"),
    ("void f(void) \{ int a[(\{ int *@; 1; \})]; \}\n", "S30-d8 1:30: expected identifier or '('", "error: t.c:1:30: expected identifier or '('"),
    ("struct S \{ int x, *@; \};\n", "S30-d9 1:20: expected member name or ';' after declaration specifiers", "error: t.c:1:20: expected member name or ';' after declaration specifiers"),
    ("void f(void) \{ struct S \{ int a[(\{ int (*@); 1; \})]; \}; \}\n", "S30-d10 1:42: expected identifier or '('", "error: t.c:1:42: expected identifier or '('"),
    ("void f(void) \{ struct S \{ int a[(\{ typedef int *@; 1; \})]; \}; \}\n", "S30-d11 1:49: expected identifier or '('", "error: t.c:1:49: expected identifier or '('"),
    ("typedef int f;\nint f(int a[*]) \{ return 0; \}\n", "S30-o1 2:5: redefinition of 'f' as different kind of symbol", "error: t.c:2:5: redefinition of 'f' as different kind of symbol"),
    ("typedef int f; int f(int a[*]) \{ return 0; \}\n", "S30-o2 1:20: redefinition of 'f' as different kind of symbol", "error: t.c:1:20: redefinition of 'f' as different kind of symbol"),
    ("typedef int f; int f(int a[*], int b) \{ return 0; \}\n", "S30-o3 1:20: redefinition of 'f' as different kind of symbol", "error: t.c:1:20: redefinition of 'f' as different kind of symbol"),
    ("typedef int f; int f(int (*g)(int a[*])) \{ return 0; \}\n", "S30-o4 1:20: redefinition of 'f' as different kind of symbol", "error: t.c:1:20: redefinition of 'f' as different kind of symbol"),
    ("typedef int f; int f(a) int a; \{ return a; \}\n", "S30-o5 1:20: redefinition of 'f' as different kind of symbol", "error: t.c:1:20: redefinition of 'f' as different kind of symbol"),
    ("enum \{ f \}; int f(void) \{ return 0; \}\n", "S30-o6 1:17: redefinition of 'f' as different kind of symbol", "error: t.c:1:17: redefinition of 'f' as different kind of symbol"),
    ("enum \{ f \}; int f(a) int a; \{ return a; \}\n", "S30-o7 1:17: redefinition of 'f' as different kind of symbol", "error: t.c:1:17: redefinition of 'f' as different kind of symbol"),
    ("typedef int f; int f(a) int b; \{ return 0; \}\n", "S30-o8 1:29: parameter named 'b' is missing", "error: t.c:1:29: expected a name of the identifier list, got 'b'"),
    ("typedef int f; int f(a) int a; @\n", "S30-o9 1:32: expected function body after function declarator", "error: t.c:1:32: expected function body after function declarator"),
    ("typedef int f; int f(a) int a; __extension__ \{ return a; \}\n", "S30-o10 1:32: expected function body after function declarator", "error: t.c:1:32: expected function body after function declarator"),
    ("typedef int f; int f(a) int a[*]; \{ return 0; \}\n", "S30-o11 1:30: star modifier used outside of function prototype", "error: t.c:1:30: star modifier used outside of function prototype"),
    ("typedef int f; int f(a) int a, a; \{ return 0; \}\n", "S30-o12 1:32: redefinition of parameter 'a'", "error: t.c:1:32: expected a parameter declared once, got 'a'"),
    ("typedef int f; int f(a) int a; int a; \{ return 0; \}\n", "S30-o13 1:36: redefinition of parameter 'a'", "error: t.c:1:36: expected a parameter declared once, got 'a'"),
    ("typedef int f; int f(a, a) int a; \{ return 0; \}\n", "S30-o14 1:25: redefinition of parameter 'a'", "error: t.c:1:25: redefinition of parameter 'a'"),
    ("typedef int f; int f(int a, int a) \{ return 0; \}\n", "S30-o15 1:33: redefinition of parameter 'a'", "error: t.c:1:33: redefinition of parameter 'a'"),
    ("int f(a, b) enum \{ a \} b; int a; \{ return 0; \}\n", "RDFIX2-a1 1:31: redefinition of parameter 'a'", "error: t.c:1:31: expected a parameter declared once, got 'a'"),
    ("int f(a, b) enum \{ b \} a; int b; \{ return 0; \}\n", "RDFIX2-a3 1:31: redefinition of parameter 'b'", "error: t.c:1:31: expected a parameter declared once, got 'b'"),
    ("int f(a, b) enum E \{ a \} b; double a; \{ return 0; \}\n", "RDFIX2-a4 1:36: redefinition of parameter 'a'", "error: t.c:1:36: expected a parameter declared once, got 'a'"),
    ("int f(a, b) struct S \{ enum \{ a \} m; \} b; int a; \{ return 0; \}\n", "RDFIX2-a5 1:47: redefinition of parameter 'a'", "error: t.c:1:47: expected a parameter declared once, got 'a'"),
    ("int f(a, b) enum \{ a \} b, a; \{ return 0; \}\n", "RDFIX2-a7 1:27: redefinition of parameter 'a'", "error: t.c:1:27: expected a parameter declared once, got 'a'"),
    ("int f(a) enum \{ b \} a; int b; \{ return 0; \}\n", "RDFIX2-a9 1:28: redefinition of parameter 'b'", "error: t.c:1:28: expected a parameter declared once, got 'b'"),
    ("int f(a, b) enum \{ a \} b; int a[2]; \{ return 0; \}\n", "RDFIX2-a12 1:31: redefinition of parameter 'a'", "error: t.c:1:31: expected a parameter declared once, got 'a'"),
    ("int g(a) enum \{ E \} a; \{ int E = 1; return E; \}\n", "KNRA-dm06 accepted", ""),
    ("typedef int T; int g(a) enum \{ T \} a; \{ T x = 0; return x; \}\n", "KNRA-dm09 accepted", ""),
    ("int g(a) enum \{ E \} a; \{ typedef int E; E x = 0; return x; \}\n", "KNRA-dm15 accepted", ""),
    ("int g(a) enum \{ E \} a; \{ enum \{ E \}; return E; \}\n", "KNRA-dm18 accepted", ""),
    ("int g(a) struct S \{ enum \{ E \} m; \} a; \{ int E = 1; return E; \}\n", "KNRA-fx04 accepted", ""),
    ("int g(a) enum \{ E \} a; \{ return (int)sizeof(enum \{ E \}); \}\n", "KNRA-fx05 accepted", ""),
    ("typedef int T; int g(a, b) enum \{ T \} a; int b[T + 1]; \{ T x = b[0]; return x; \}\n", "KNRA-fx06 accepted", ""),
    ("typedef int T; int g(a) enum \{ T \} a; \{ return (T)a; \}\n", "KNRA-h10 accepted", ""),
    ("typedef int T; int g(a) enum \{ T \} a; \{ T: return a; \}\n", "KNRA-h14 accepted", ""),
    ("typedef int T; int g(a, b) T a; enum \{ T \} b; \{ T c = a; return c + b; \}\n", "KNRA-h20 accepted", ""),
    ("int g(a, b) enum \{ E \} a; int b; \{ int E = b; return E + a; \}\n", "KNRA-h31 accepted", ""),
    ("int g(a) enum \{ E \} a; \{ __attribute__((unused)) E = 1; return 0; \}\n", "KNRA-fx01 1:50: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int",
     "error: t.c:1:50: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int"),
    ("int x; void f(void)\{ __attribute__((unused)) x = 1; \}\n", "S30-a1 1:46: expected identifier or '('", "error: t.c:1:46: expected identifier or '('"),
    ("void f(void)\{ int x; __attribute__((unused)) x y; \}\n", "S30-a2 1:46: expected identifier or '('", "error: t.c:1:46: expected identifier or '('"),
    ("int x; void f(void)\{ __attribute__((unused)) x; \}\n", "S30-a3 1:46: expected identifier or '('", "error: t.c:1:46: expected identifier or '('"),
    ("int x; void f(void)\{ __attribute__((unused)) x[2]; \}\n", "S30-a4 1:46: expected identifier or '('", "error: t.c:1:46: expected identifier or '('"),
    ("int x; void f(void)\{ __attribute__((unused)) x, y; \}\n", "S30-a5 1:46: expected identifier or '('", "error: t.c:1:46: expected identifier or '('"),
    ("void f(void)\{ enum \{ E \}; __attribute__((unused)) E = 1; \}\n", "S30-a6 1:51: expected identifier or '('", "error: t.c:1:51: expected identifier or '('"),
    ("int x; void f(void)\{ __attribute__((unused)) x(1); \}\n", "S30-a7 1:46: expected identifier or '('", "error: t.c:1:46: expected identifier or '('"),
    ("int x; void f(void)\{ __attribute__((unused)) x @; \}\n", "S30-a8 1:46: expected identifier or '('", "error: t.c:1:46: expected identifier or '('"),
    ("int x; void f(int x)\{ __attribute__((unused)) x = 1; \}\n", "S30-a9 1:47: expected identifier or '('", "error: t.c:1:47: expected identifier or '('"),
    ("int x; void f(void)\{ (void)(\{ __attribute__((unused)) x = 1; 0; \}); \}\n", "S30-a10 1:55: expected identifier or '('", "error: t.c:1:55: expected identifier or '('"),
    ("int x; void f(int a)\{ switch (a) \{ case 1: __attribute__((unused)) x = 1; \} \}\n", "S30-a11 1:68: expected identifier or '('", "error: t.c:1:68: expected identifier or '('"),
    ("int x; void f(void)\{ __attribute__((unused)) __attribute__((cold)) x = 1; \}\n", "S30-a12 1:68: expected identifier or '('", "error: t.c:1:68: expected identifier or '('"),
    ("int x(void); void f(void)\{ __attribute__((unused)) x(); \}\n", "S30-a13 1:52: expected identifier or '('", "error: t.c:1:52: expected identifier or '('"),
    ("int x; void f(void)\{ \{ __attribute__((unused)) x = 1; \} \}\n", "S30-a14 1:48: expected identifier or '('", "error: t.c:1:48: expected identifier or '('"),
    ("int x; void f(void)\{ __attribute__((unused)) x; int y; \}\n", "S30-a15 1:46: expected identifier or '('", "error: t.c:1:46: expected identifier or '('"),
    ("int x; void f(void)\{ __attribute__((x)) x++; \}\n", "S30-a16 1:41: expected identifier or '('", "error: t.c:1:41: expected identifier or '('"),
    ("void f(void)\{ __attribute__((unused)) x++; \}\n", "S30-a17 1:39: unknown type name 'x'", "error: t.c:1:39: unknown type name 'x'"),
    ("void f(void)\{ __attribute__((unused)) x = 1; \}\n", "S30-a18 1:39: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int", "error: t.c:1:39: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int"),
    ("int x; void f(void)\{ __extension__ __attribute__((unused)) x = 1; \}\n", "S30-a19 1:60: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int", "error: t.c:1:60: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int"),
    ("int x; void f(void)\{ for (__attribute__((unused)) x = 1;;) break; \}\n", "S30-a20 1:51: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int", "error: t.c:1:51: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int"),
    ("int x; void f(void)\{ L: __attribute__((unused)) x = 1; \}\n", "S30-a21 accepted", ""),
    ("int x; void f(void)\{ __attribute__((unused)) const x = 1; \}\n", "S30-a22 1:52: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int", "error: t.c:1:52: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int"),
    ("int x; __attribute__((unused)) x y;\n", "S30-a23 1:32: unknown type name 'x'", "error: t.c:1:32: unknown type name 'x'"),
    ("int x; void g(__attribute__((unused)) x y);\n", "S30-a24 1:39: unknown type name 'x'", "error: t.c:1:39: unknown type name 'x'"),
    ("int x; struct S \{ __attribute__((packed)) x y; \};\n", "S30-a25 1:43: unknown type name 'x'", "error: t.c:1:43: unknown type name 'x'"),
    ("typedef int T; void f(void)\{ int T; \} int T;\n", "S30-r1 1:43: redefinition of 'T' as different kind of symbol", "error: t.c:1:43: redefinition of 'T' as different kind of symbol"),
    ("enum \{ A \}; void f(void)\{ int A; \} int A;\n", "S30-r2 1:40: redefinition of 'A' as different kind of symbol", "error: t.c:1:40: redefinition of 'A' as different kind of symbol"),
    ("enum \{ A \}; void f(int A); int A;\n", "S30-r3 1:32: redefinition of 'A' as different kind of symbol", "error: t.c:1:32: redefinition of 'A' as different kind of symbol"),
    ("enum \{ A, A \};\n", "S30-r4 1:11: redefinition of enumerator 'A'", "error: t.c:1:11: redefinition of enumerator 'A'"),
    ("int A; enum \{ A \};\n", "S30-r5 1:15: redefinition of 'A'", "error: t.c:1:15: redefinition of 'A'"),
    ("_Atomic(int) x; _Atomic(_Atomic(int) *) y;\n", "S30-r6 accepted", ""),
    ("void f(static const @);\n", "S30-r7 1:8: invalid storage class specifier in function declarator", "error: t.c:1:8: expected 'register' as a parameter's storage class, got 'static'"),
    ("void f(const @);\n", "S30-r8 1:14: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int", "error: t.c:1:14: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int"),
    ("void f(void)\{ const @; \}\n", "S30-r9 1:21: expected identifier or '('", "error: t.c:1:21: expected identifier or '('"),
    ("void f(const (void));\n", "S30-r10 1:15: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int", "error: t.c:1:15: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int"),
    ("void f(const [3]);\n", "S30-r11 1:14: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int", "error: t.c:1:14: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int"),
    ("void f(const x y);\n", "S30-r12 1:14: unknown type name 'x'", "error: t.c:1:14: unknown type name 'x'"),
    ("void f(const *);\n", "S30-r13 1:15: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int", "error: t.c:1:15: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int"),
    ("void f(__attribute__((unused)) @);\n", "S30-r14 1:8: expected parameter declarator", "error: t.c:1:8: expected parameter declarator"),
    ("int f(a) _Noreturn int a; \{ return a; \}\n", "S30-r15 1:10: '_Noreturn' keyword must precede function declarator", "error: t.c:1:10: expected 'register' as a parameter's storage class, got '_Noreturn'"),
    ("int f(a) static extern int a; \{ return a; \}\n", "S30-r16 1:17: cannot combine with previous 'static' declaration specifier", "error: t.c:1:17: expected a storage class that combines with those before it, got 'extern'"),
    ("void f(static int x);\n", "S30-r17 1:8: invalid storage class specifier in function declarator", "error: t.c:1:8: expected 'register' as a parameter's storage class, got 'static'"),
    ("void f(int a, static @);\n", "S30-r18 1:15: invalid storage class specifier in function declarator", "error: t.c:1:15: expected 'register' as a parameter's storage class, got 'static'"),
    ("typedef int T; void f(void)\{ typedef int U; \{ typedef long T; \} T x; \}\n", "S30-r19 accepted", ""),
    ("void f(void)\{ enum \{ A \}; \{ int A; \} enum \{ B = A \}; \}\n", "S30-r20 accepted", ""),
    ("typedef int T; int T(a) T a; \{ return a; \}\n", "S30-r21 1:20: redefinition of 'T' as different kind of symbol", "error: t.c:1:20: redefinition of 'T' as different kind of symbol"),
    ("typedef int T; int T(a) int a; \{ return a; \}\n", "S30-r22 1:20: redefinition of 'T' as different kind of symbol", "error: t.c:1:20: redefinition of 'T' as different kind of symbol"),
    ("enum \{ T \}; int T(a) int a; \{ return a; \}\n", "S30-r23 1:17: redefinition of 'T' as different kind of symbol", "error: t.c:1:17: redefinition of 'T' as different kind of symbol"),
    ("struct T \{ int x; \}; int T(a) struct T a; \{ return a.x; \}\n", "S30-r24 accepted", ""),
    ("typedef int T; int T(T) int T; \{ return 0; \}\n", "S30-r25 1:20: redefinition of 'T' as different kind of symbol", "error: t.c:1:20: redefinition of 'T' as different kind of symbol"),
    ("enum \{ A, ) \};\n", "S30-e1 1:11: expected identifier", "error: t.c:1:11: expected an enumerator, got ')'"),
    ("void w(foo y);\n", "S30-i1 1:8: unknown type name 'foo'", "error: t.c:1:8: expected a parameter declaration, got 'foo'"),
    ("void w(foo);\n", "S30-i2 1:8: a parameter list without types is only allowed in a function definition", "error: t.c:1:8: a parameter list without types is only allowed in a function definition"),
    ("void w(a, foo y);\n", "S30-i3 1:15: expected ')'", "error: t.c:1:15: expected ')'"),
    ("void w(foo *y);\n", "S30-i4 1:8: unknown type name 'foo'", "error: t.c:1:8: expected a parameter declaration, got 'foo'"),
    ("void w(foo y) \{\}\n", "S30-i5 1:8: unknown type name 'foo'", "error: t.c:1:8: expected a parameter declaration, got 'foo'"),
    ("int f(a, foo y) int a; \{ return a; \}\n", "S30-i6 1:14: expected ')'", "error: t.c:1:14: expected ')'"),
    ("void w(foo const y);\n", "S30-i7 1:8: unknown type name 'foo'", "error: t.c:1:8: expected a parameter declaration, got 'foo'"),
    ("void w(foo y, int z);\n", "S30-i8 1:8: unknown type name 'foo'", "error: t.c:1:8: expected a parameter declaration, got 'foo'"),
    ("void w(foo y[2]);\n", "S30-i9 1:8: unknown type name 'foo'", "error: t.c:1:8: expected a parameter declaration, got 'foo'"),
    ("void w(foo (y));\n", "S30-i10 1:8: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int", "error: t.c:1:8: expected a parameter declaration, got 'foo'"),
    ("void w(foo, bar y);\n", "S30-i11 1:17: expected ')'", "error: t.c:1:17: expected ')'"),
    ("void g(void) \{ void w(foo y); \}\n", "S30-i12 1:23: unknown type name 'foo'", "error: t.c:1:23: expected a parameter declaration, got 'foo'"),
    ("void w(foo @);\n", "S30-i13 1:8: unknown type name 'foo'", "error: t.c:1:8: expected a parameter declaration, got 'foo'"),
    ("__typeof__ x z;\n", "RF31-L5-a 1:12: expected '(' after '__typeof__'", "error: t.c:1:12: expected '(' after '__typeof__'"),
    ("typeof x z;\n", "RF31-L5-b 1:8: expected '(' after 'typeof'", "error: t.c:1:8: expected '(' after 'typeof'"),
    ("struct S \{ __typeof__ x z; \};\n", "RF31-L5-c 1:23: expected '(' after '__typeof__'", "error: t.c:1:23: expected '(' after '__typeof__'"),
    ("void f(void) \{ __typeof__ x z; \}\n", "RF31-L5-d 1:27: expected '(' after '__typeof__'", "error: t.c:1:27: expected '(' after '__typeof__'"),
    ("int x; __typeof__ x z;\n", "RF31-L5-e 1:19: expected '(' after '__typeof__'", "error: t.c:1:19: expected '(' after '__typeof__'"),
    ("__typeof__\n", "RF31-L5-f 1:11: expected '(' after '__typeof__'", "error: t.c:1:11: expected '(' after '__typeof__'"),
    ("typeof int z;\n", "RF31-L5-g 1:8: expected '(' after 'typeof'", "error: t.c:1:8: expected '(' after 'typeof'"),
    ("__typeof__ x;\n", "RF31-L5-h 1:12: expected '(' after '__typeof__'", "error: t.c:1:12: expected '(' after '__typeof__'"),
    ("void f(__typeof__ x y);\n", "RF31-L5-i 1:19: expected '(' after '__typeof__'", "error: t.c:1:19: expected '(' after '__typeof__'"),
    ("typedef int T; __typeof__ T z;\n", "RF31-L5-j 1:27: expected '(' after '__typeof__'", "error: t.c:1:27: expected '(' after '__typeof__'"),
    ("struct S \{ int a; \}", "RF31-L3-a 1:20: expected ';' after struct", "error: t.c:1:20: expected ';' after struct"),
    ("enum E \{ A \}", "RF31-L3-b 1:13: expected ';' after enum", "error: t.c:1:13: expected ';' after enum"),
    ("struct S \{ int a; \} /* c */\n", "RF31-L3-c 1:20: expected ';' after struct", "error: t.c:1:20: expected ';' after struct"),
    ("struct S \{ int a; \}\n\n", "RF31-L3-d 1:20: expected ';' after struct", "error: t.c:1:20: expected ';' after struct"),
    ("union U \{ int a; \}", "RF31-L3-e 1:19: expected ';' after union", "error: t.c:1:19: expected ';' after union"),
    ("struct S \{ int a; \}\\\n", "RF31-L3-f 1:20: expected ';' after struct", "error: t.c:1:20: expected ';' after struct"),
    ("struct S \{ int a; \}\n", "RF31-L3-g 1:20: expected ';' after struct", "error: t.c:1:20: expected ';' after struct"),
    ("enum E \{ A \}\n\n", "RF31-L3-h 1:13: expected ';' after enum", "error: t.c:1:13: expected ';' after enum"),
    ("struct T \{ struct S \{ int a; \} \}", "RF31-L3-i 1:32: expected member name or ';' after declaration specifiers", "error: t.c:1:32: expected a declarator, got '\}'"),
    ("void f(void) \{ struct S \{ int a; \} \}", "RF31-L3-j 1:36: expected identifier or '('", "error: t.c:1:36: expected a declarator, got '\}'"),
    ("void f(void) \{ struct S \{ int a; \}", "RF31-L3-k 1:35: expected ';' after struct", "error: t.c:1:35: expected ';' after struct"),
    ("struct S \{ int a; \} // c\n", "RF31-L3-l 1:20: expected ';' after struct", "error: t.c:1:20: expected ';' after struct"),
    ("struct S \{ int a; \} x", "RF31-L3-m 1:22: expected ';' after top level declarator", "error: t.c:1:22: expected ';' after top level declarator"),
    ("struct S \{ int a; \} x", "RF31-L3-n 1:22: expected ';' after top level declarator", "error: t.c:1:22: expected ';' after top level declarator"),
    ("struct T \{ struct S \{ int a; \}", "RF31-L3-o 1:31: expected ';' after struct", "error: t.c:1:31: expected ';' after struct"),
    ("void f(void) \{ enum E \{ A \}", "RF31-L3-p 1:28: expected ';' after enum", "error: t.c:1:28: expected ';' after enum"),
    ("struct S \{ int a; \} const", "RF31-L3-q 1:26: expected identifier or '('", "error: t.c:1:26: expected a declarator, got end of input"),
    ("struct S \{ int a; \} __attribute__((packed))", "RF31-L3-r 1:44: expected ';' after struct", "error: t.c:1:44: expected ';' after struct"),
    ("typedef struct S \{ int a; \}", "RF31-L3-s 1:28: expected ';' after struct", "error: t.c:1:28: expected ';' after struct"),
    ("static struct S \{ int a; \}\n/* c */\n", "RF31-L3-t 1:27: expected ';' after struct", "error: t.c:1:27: expected ';' after struct"),
    ("struct S \{ int a; \} _Alignas(4)", "RF31-L3-u 1:20: expected ';' after struct", "error: t.c:1:20: expected ';' after struct"),
    ("struct S \{ int a; \} __attribute__((packed)) const", "RF31-L3-v 1:50: expected identifier or '('", "error: t.c:1:50: expected a declarator, got end of input"),
    ("struct S \{ int a; \} __attribute__((packed))\n\n", "RF31-L3-w 1:44: expected ';' after struct", "error: t.c:1:44: expected ';' after struct"),
    ("const struct S \{ int a; \}", "RF31-L3-x 1:26: expected ';' after struct", "error: t.c:1:26: expected ';' after struct"),
    ("void w(foo y\n", "S30-i14 1:8: unknown type name 'foo'", "error: t.c:1:8: expected a parameter declaration, got 'foo'"),
    ("void w(foo\n", "S30-i15 1:8: unknown type name 'foo'", "error: t.c:1:8: expected a parameter declaration, got 'foo'"),
    ("int f(a\n", "S30-i16 1:7: unknown type name 'a'", "error: t.c:1:7: expected a parameter declaration, got 'a'"))

// the unit `text` named `t.c`, read for the msvc target when `msvc`, with no typedef name declared before it
def private bare_unit(text : string; lr : bool; msvc : bool = false) : string {
    var p : CLrParser
    c_parser_open_text(p.lexer.cp, text, "t.c", msvc)
    return unit_dump(p, lr)
}

[test(description = "units with clang's verdict in the row - a typedef cut at the end, `__extension__` before a typedef name and compound literals after a statement, old-style declarators followed by a token no body starts with, `_Alignas(` cut in a first declaration, a storage class in a declarator group inside a function body, an old-style declaration's refused specifier words, `__extension__` ending an old-style declaration list, an asm label or `=` after an old-style declarator, an unnamed bit-field with no type specifier, a bad byte where a declarator starts in a member or in a statement expression inside one, a definition's redefinition beside a parameter's `[*]` and an old-style declaration list's errors, an old-style declaration list's enumerators its body does not see, a block item of attributes alone before an ordinary name and its look-alikes elsewhere, a parameter list whose first name no `,` or `)` follows (an unknown type name, not an identifier list), a `typeof` with no `(`, a tag's body the end of input ends, names redeclared after an inner scope closed, enumerator redefinitions, `_Atomic(` types, parameters' refused words, untyped parameters and block items, a function body's declaration of a name its parameters bind (the body's outermost block is the parameter scope) and inner scopes that shadow it, a missing `;` after each construct clang names, a token where clang wants a function's body, a label's missing `:` and a missing `)`, `]`, builtin's `,` or expression, read as text, for the msvc target and through the preprocessor: both parsers give the row's error at clang's place, or take the unit with equal trees")]
def test_lr_unit_clang_rows(t : T?) {
    for (row in CLANG_UNIT_ROWS) {
        let rd = bare_unit(row._0, false)
        let lr = bare_unit(row._0, true)
        t |> equal(lr, rd, row._1)
        if (empty(row._2)) {
            t |> success(!starts_with(rd, "error:"), "{row._1}: {slice(rd, 0, 200)}")
        } else {
            t |> success(starts_with(rd, "{row._2}\n"), "{row._1}: {slice(rd, 0, 200)}")
        }
    }
    for (row in CLANG_MSVC_ROWS) {
        let rd = bare_unit(row._0, false, true)
        t |> equal(bare_unit(row._0, true, true), rd, row._1)
        t |> success(starts_with(rd, "{row._2}\n"), "{row._1}: {slice(rd, 0, 200)}")
    }
    for (row in CLANG_SOURCE_ROWS) {
        let rd = source_unit(row._0, false)
        t |> equal(source_unit(row._0, true), rd, row._1)
        t |> success(starts_with(rd, "{row._2}\n"), "{row._1}: {slice(rd, 0, 200)}")
    }
}

// units clang 22.1.8 `--target=x86_64-pc-windows-msvc` refuses, read for the msvc target
let private CLANG_MSVC_ROWS = fixed_array(
    ("int f(void) \{ extern int a; static int a = 1; return 0; \}\n", "MS-v27 1:40: non-extern declaration of 'a' follows extern declaration", "error: t.c:1:40: non-extern declaration of 'a' follows extern declaration"),
    ("int f(void) \{ extern int a; static int a; return 0; \}\n", "MS-v28 1:40: non-extern declaration of 'a' follows extern declaration", "error: t.c:1:40: non-extern declaration of 'a' follows extern declaration"))

// units clang 22.1.8 refuses as CLANG_UNIT_ROWS do, read through the preprocessor: a `;` missing after a macro
// expansion, at the end of the expansion or of its call, or inside one where it made the next token too (S29-s), and a
// label's `:`, a builtin's `,` or a type name after `sizeof` from one, or a tag's body
// that one ends (S29-l, S29-k, S29-x, S29-g)
let private CLANG_SOURCE_ROWS = fixed_array(
    ("#define A a\nint f(void) \{ int a; int A; return 0; \}\n", "NL-n79 2:26: redefinition of 'a'", "error: main.c:2:26: redefinition of 'a'"),
    ("#define DECL int a;\nint f(void) \{ DECL DECL return 0; \}\n", "NL-m36 2:20: redefinition of 'a'", "error: main.c:2:20: redefinition of 'a'"),
    ("#define E 1\nint x = E int y;\n", "S29-s35 2:10: expected ';' after top level declarator", "error: main.c:2:10: expected ';' after top level declarator"),
    ("#define D int x\nD int y;\n", "S29-s36 2:2: expected ';' after top level declarator", "error: main.c:2:2: expected ';' after top level declarator"),
    ("#define D int x int y\nD;\n", "S29-s37 2:1: expected ';' after top level declarator", "error: main.c:2:1: expected ';' after top level declarator"),
    ("#define E(x) x\nvoid f(int a) \{ a = E(1) a = 2; \}\n", "S29-s52 2:25: expected ';' after expression", "error: main.c:2:25: expected ';' after expression"),
    ("#define R return 1\nint f(void) \{ R \}\n", "S29-s53 2:16: expected ';' after return statement", "error: main.c:2:16: expected ';' after return statement"),
    ("#define SL int x\nSL\nint y;\n", "S29-s77 2:3: expected ';' after top level declarator", "error: main.c:2:3: expected ';' after top level declarator"),
    ("#define ONE 1\nvoid f(int a) \{ switch (a) \{ case ONE break; \} \}\n", "S29-l11 2:38: expected ':' after 'case'", "error: main.c:2:38: expected ':' after 'case'"),
    ("#define C 1\n_Static_assert(C \"x\");\n", "S29-k13 2:17: expected ','", "error: main.c:2:17: expected ','"),
    ("#define SZ sizeof\ntypedef int T; int a = SZ T;\n", "S29-x12 2:26: expected parentheses around type name in sizeof expression", "error: main.c:2:26: expected parentheses around type name in sizeof expression"),
    ("#define END \}\nstruct S \{ int a; END int y;\n", "S29-g46 2:22: expected ';' after struct", "error: main.c:2:22: expected ';' after struct"),
    ("#define IF if\nvoid f(int a) \{ IF a) ; \}\n", "S29-q23 2:20: expected '(' after 'if'", "error: main.c:2:20: expected '(' after 'if'"),
    ("#define S sizeof(int)\nint x = S[1];\n", "RF32-m01 2:10: expression cannot be followed by a postfix '[' operator; add parentheses", "error: main.c:2:10: expression cannot be followed by a postfix '[' operator; add parentheses"),
    ("#define S sizeof(int)\nint x = S\n[1];\n", "RF32-m02 2:10: expected ';' after top level declarator", "error: main.c:2:10: expected ';' after top level declarator"),
    ("#define L [1]\nint x = sizeof(int) L;\n", "RF32-m03 2:21: expression cannot be followed by a postfix '[' operator; add parentheses", "error: main.c:2:21: expression cannot be followed by a postfix '[' operator; add parentheses"))

// the unit `text` read through the preprocessor as `main.c`
def private source_unit(text : string; lr : bool) : string {
    var mem = new PpMemoryProvider()
    mem->add("main.c", text)
    var p : CLrParser
    c_parser_open_source(p.lexer.cp, mem, "main.c", array<string>(), array<string>())
    return unit_dump(p, lr)
}

// one row compared: counted, logged when it differs, asserted equal
def private compare_row(t : T?; text, rd, lr : string; var counts : int3&) {
    if (rd == lr) {
        counts.x += starts_with(rd, "error: ") ? 0 : 1
        counts.y += starts_with(rd, "error: ") ? 1 : 0
        return
    }
    counts.z++
    to_log(LOG_INFO, "S8-UNIT-DIFF {slice(text, 0, 200)}\n  rd: {replace(rd, "\n", " | ")}\n  lr: {replace(lr, "\n", " | ")}\n")
    t |> success(false, "{text}\n  rd: {rd}\n  lr: {lr}")
}

[test(description = "every literal unit input of test_c_parse_unit.das, the rows it builds by interpolation, the definition-scope and file-scope rows: the LR unit entry's tree, typedef-name table, side tables and error equal the RD parser's")]
def test_lr_unit_equals_rd(t : T?) {
    var counts = int3(0)
    var inscope built <- built_rows()
    for (text in TEXT_ROWS) {
        compare_row(t, text, text_unit(text, false), text_unit(text, true), counts)
    }
    for (text in built) {
        compare_row(t, text, text_unit(text, false), text_unit(text, true), counts)
    }
    for (text in SOURCE_ROWS) {
        compare_row(t, text, source_unit(text, false), source_unit(text, true), counts)
    }
    for (text in DEFINITION_ROWS) {
        compare_row(t, text, text_unit(text, false), text_unit(text, true), counts)
    }
    for (text in FILE_ROWS) {
        compare_row(t, text, source_unit(text, false), source_unit(text, true), counts)
    }
    let total = length(TEXT_ROWS) + length(built) + length(SOURCE_ROWS) + length(DEFINITION_ROWS) + length(FILE_ROWS)
    to_log(LOG_INFO, "S8-COUNT unit {counts.x + counts.y}/{total} accepted={counts.x} refused={counts.y} differ={counts.z}\n")
}

[test(description = "the rows of test_c_parse_unit.das's test_expression_depth_after_held_error - an expression 513 nodes deep before and after a held asm goto refusal and a loop hint count's read error: the LR unit entry's error and side tables equal the RD parser's")]
def test_lr_depth_after_held_error(t : T?) {
    let deep = "a{repeat(" + a", 512)}"
    let rows = fixed_array("int f(int a) \{ asm goto (\"nop\" : : : : l); l: return {deep}; \}\n",
        "int f(int a) \{ int s = {deep}; asm goto (\"nop\" : : : : l); l: return s; \}\n",
        "int f(int a) \{\n#pragma clang loop unroll_count(1e + 1)\n    for (;;) a = {deep};\n    return a;\n\}\n",
        "int f(int a) \{\n    a = {deep};\n#pragma clang loop unroll_count(1e + 1)\n    for (;;) a++;\n    return a;\n\}\n")
    var counts = int3(0)
    for (text in rows) {
        compare_row(t, text, source_unit(text, false), source_unit(text, true), counts)
    }
    t |> equal(counts, int3(0, 4, 0))
}

// typedef names shadowed and redeclared, each unit with clang 22.1.8's verdict (true: clang refuses
// it): an object, a function, a parameter or an enumerator named as a typedef in every declarator
// position - pointer, array, function, parenthesized, a parameter's parameter - and its scope's end;
// `T (T)`, `T (*T)(T)` and `int (T)(int)` at file scope and as parameters (C11 6.7.6.3p11), a
// typedef redeclared, a member and a bit-field named as one, `sizeof(T)` and `sizeof T`, casts and
// calls after shadowing, `_Atomic(T)`, `typeof(T)`, old-style definitions with typedef-named
// parameters, `for` declarations, a name in its own initializer and attribute argument, a typedef
// declared inside a statement expression in an initializer before the declaration's next declarator; a
// parameter named twice in one prototype scope or identifier list, or named as an earlier parameter's enumerator;
// an old-style declaration with no type specifier
let private SHADOW_ROWS = fixed_array(
    ("typedef int T; void f( void) \{ int T = sizeof( T) ; if( T) T ++; \}", false),
    ("typedef int T; T T ;", true),
    ("typedef int T; void f( void) \{ T T; T = 1; \}", false),
    ("typedef int T; void f( T T) \{ T = 1; \}", false),
    ("typedef int T; void f( void) \{ \{ int T; \} T x; \}", false),
    ("typedef int T; int f( void) \{ return( T) ( 1) + sizeof( T) ; \}", false),
    ("typedef int T; int f( void) \{ return( T) ( 1) + sizeof( T) + sizeof T; \}", true),
    ("typedef int T; struct T \{ T T; \} ;", false),
    ("typedef int T; void f( void) \{ T :; goto T; \}", false),
    ("typedef int T, * PT; void g( void) \{ PT T; T = 0; \}", false),
    ("typedef int T, * PT; PT T ;", true),
    ("void h( void) \{ int x, T2 = x; typedef int T3; T3 y; \}", false),
    ("typedef int T; void f( int T) \{ T = 1; \} T z ;", false),
    ("typedef int T; void f( void) \{ if( 1) \{ typedef int U; U u; \} else \{ T t; \} \}", false),
    ("void f( void) \{ \{ typedef int U; \} U u; \}", true),
    ("typedef int T; int( * fp) ( T T) , g( T x) ;", false),
    ("typedef int T; int f( int( T) ) ;", false),
    ("typedef int T; int g( int( * T) ); T z ;", false),
    ("typedef int a; int f( a) int a; \{ return a; \}", true),
    ("int f( a) int a; \{ return a; \}", false),
    ("typedef int T; void f( void) \{ for( int T = 0; T < 1; T ++) \{ T x; \} \}", true),
    ("typedef int T; void f( void) \{ for( int T = 0; T < 1; T ++) ; T x; \}", false),
    ("typedef int T; int f( void) \{ return( \{ int T = 1; T; \}) + sizeof( T) ; \}", false),
    ("typedef int T; void f( void) \{ typeof( T) x; typeof( x) T; T = 2; \}", false),
    ("typedef int T; void f( void) \{ int __attribute__( ( aligned( sizeof( T) )) ) T; T = 1; \}", false),
    ("typedef int T; void f( void) \{ int T __attribute__( ( aligned( sizeof T) )) ; \}", true),
    ("typedef int T; void f(void)\{ int *T; T = 0; \}", false),
    ("typedef int T; void f(void)\{ int T[3]; T[0] = 1; \}", false),
    ("typedef int T; void f(void)\{ int T(void); T(); \}", false),
    ("typedef int T; void f(void)\{ int (T); T = 1; \}", false),
    ("typedef int T; void f(int (*g)(int T)); T z;", false),
    ("typedef int T; void f(void)\{ int (*g)(int T); T z; \}", false),
    ("typedef int T; T (T);", true),
    ("typedef int T; void f(void)\{ T (T); T = 1; \}", false),
    ("typedef int T; void f(void)\{ _Atomic(T) x; \}", false),
    ("void f(void) \{ int x = (\{ typedef int T; 1; \}), y = 2; y = 3; \}", false),
    ("void f(void) \{ int x = (\{ typedef struct S \{ int a; \}; 1; \}), y = 2; y = 3; \}", false),
    ("typedef int T; void f(void)\{ T (*T)(T); \}", false),
    ("typedef int T; T (*T)(T);", true),
    ("typedef int T; int (T)(int);", true),
    ("typedef int T; void f(int (T)); T z;", false),
    ("typedef int T; typedef int T; T x;", false),
    ("typedef int T; void f(void)\{ enum \{ T \}; int x = T; \}", false),
    ("enum \{ E \}; void f(void)\{ typedef int E; E x; \}", false),
    ("typedef int T; enum \{ T \};", true),
    ("typedef int T; struct S \{ T T; \}; T y;", false),
    ("typedef int T; struct S \{ T T : 3; \}; T y;", false),
    ("typedef int T; int g(int); void f(void)\{ int (*T)(int) = g; int y = (T)(1); \}", false),
    ("typedef int T; void f(void)\{ int x = 1; int y = (T)(x); \}", false),
    ("typedef int T; void f(void)\{ typeof(T) T; T = 1; \}", false),
    ("typedef int T; int f(a) T a; \{ return a; \}", false),
    ("typedef int T; int f(T) T T; \{ return 0; \}", true),
    ("typedef int T; void f(void)\{ for (int T = 0; T < 1; T++) T = 2; T x; \}", false),
    ("typedef int T; void f(void)\{ int T = sizeof T; \}", false),
    ("typedef int T; int x = sizeof(T), y = sizeof x;", false),
    ("typedef int T; void f(void)\{ T *T; \}", false),
    ("typedef int T; void f(void)\{ struct T \{ int a; \} s; T t; \}", false),
    ("typedef int T; typedef T T;", false),
    ("typedef int T; void f(void)\{ typedef T T; T x; \}", false),
    ("typedef int T; void f(T); void g(void)\{ int T = 0; f(T); \}", false),
    ("typedef int T; void f(void)\{ int a[sizeof(T)], T; T = 1; \}", false),
    ("typedef int T; void f(void)\{ int T = 1, b = T; \}", false),
    ("typedef int T; void f(void)\{ T a, T; \}", false),
    ("typedef int T = 1;", true),
    ("typedef int T; void f(void)\{ T: T = 1; \}", true),
    ("typedef int T; void f(void)\{ int T; \{ T x; \} \}", true),
    ("typedef int T; int f(a) int a; \{ T x = a; return x; \}", false),
    ("typedef int T; void f(void)\{ static T T; \}", false),
    ("typedef int T; void f(void)\{ const T T = 1; \}", false),
    ("typedef int T; void f(void)\{ T const T = 1; \}", false),
    ("typedef int T; void f(int T, T x);", true),
    ("typedef int T; int f(int (*T)(T));", false),
    ("typedef int T; void f(void)\{ int (*T)[sizeof(T)]; \}", false),
    ("void f(int a, int a);", true),
    ("void f(enum \{ A \} x, int A);", true),
    ("void f(enum \{ A \} A);", true),
    ("void f(int a, int a __attribute__((unused)));", true),
    ("void f(int (*p)(enum \{ A \} A));", true),
    ("void f(int (*p)(enum \{ A \} A __attribute__((unused))));", true),
    ("void f(int (*p)(int a, int a));", true),
    ("void f(enum \{ A \} x, const A);", true),
    ("void f(int a); void g(int a, int (*h)(int a));", false),
    ("int f(a, b, a) int a, b; \{ return a; \}", true),
    ("int f(a, a);", true),
    ("void f(int a, int a @);", true),
    ("void f(int a, int (a) @);", true),
    ("void f(int a, const a @);", true),
    ("void f(int a, const a[2] @);", true),
    ("void f(int a, const *a @);", true),
    ("int f3(a) register a; \{ return a; \}", true),
    ("int f(a, b) int a; register b; \{ return a; \}", true),
    ("int f(a) const *a; \{ return 0; \}", true))

[test(description = "typedef shadowing and scope rows: the LR unit entry's tree, typedef-name table, side tables and error equal the RD parser's, and both accept exactly the units clang accepts")]
def test_lr_unit_shadow_rows(t : T?) {
    var counts = int3(0)
    for (row in SHADOW_ROWS) {
        let rd = source_unit(row._0, false)
        compare_row(t, row._0, rd, source_unit(row._0, true), counts)
        t |> equal(starts_with(rd, "error: "), row._1, "clang's verdict: {row._0}")
    }
    to_log(LOG_INFO, "S8-COUNT shadow {counts.x + counts.y}/{length(SHADOW_ROWS)} accepted={counts.x} refused={counts.y} differ={counts.z}\n")
}

// the largest C fixtures of the repo's own tests, read whole as Dumper C reads a unit
let private FIXTURES = fixed_array(
    "converter/tests/fixtures/p9_switch_table.c", "converter/tests/fixtures/p4_layout_leftovers.c",
    "converter/tests/fixtures/p7_goto_into.c", "converter/tests/fixtures/p5_lua_review.c", "converter/tests/fixtures/p4_fnptr.c",
    "converter/tests/fixtures/p4_varargs.c", "converter/tests/fixtures/p7_fused_loops.c", "converter/tests/fixtures/p9_summaries.c",
    "converter/tests/fixtures/p8_literal_nul.c", "converter/tests/fixtures/p5_lua_exprs.c", "compare/parse/fixtures/edges.c",
    "compare/parse/fixtures/types.c")

// the unit of file `path` read through the preprocessor with the own libc headers and the linux
// predefines, as Dumper C opens one
def private file_unit(path : string; lr : bool) : string {
    var error = ""
    let predefines <- read_predefined(predefined_path("linux"), error)
    return "predefines: {error}" if (!empty(error))
    var provider = new PpFioProvider()
    var p : CLrParser
    c_parser_open_source(p.lexer.cp, provider, path, predefines, [own_include_dir()], false, -1l, features_path("linux"), 0)
    return unit_dump(p, lr)
}

[test(description = "the largest C fixtures of the converter and parse comparisons read whole through the preprocessor and the own headers: the LR unit entry's tree, table, side tables and error equal the RD parser's")]
def test_lr_unit_fixtures(t : T?) {
    var equal_count = 0
    for (path in FIXTURES) {
        let rd = file_unit(path, false)
        let lr = file_unit(path, true)
        t |> success(!starts_with(rd, "error: ") && !starts_with(rd, "predefines: "), "{path}: the RD parser reads it whole: {slice(rd, 0, 300)}")
        if (rd == lr) {
            equal_count++
        } else {
            var inscope a <- split(rd, "\n")
            var inscope b <- split(lr, "\n")
            var i = 0
            while (i < length(a) && i < length(b) && a[i] == b[i]) {
                i++
            }
            to_log(LOG_INFO, "S8-FIXTURE-DIFF {path} line {i}\n  rd: {i < length(a) ? a[i] : "<end>"}\n  lr: {i < length(b) ? b[i] : "<end>"}\n")
        }
        t |> equal(lr, rd, path)
    }
    to_log(LOG_INFO, "S8-COUNT fixtures {equal_count}/{length(FIXTURES)}\n")
}

// TEMPORARY: a generated copy of `test_c_parse_unit.das`'s whole-unit program
let private PROGRAM <- fixed_array(
    "# 1 \"prog.c\"",
    "typedef struct node node_t;",
    "struct node \{",
    "    int key;",
    "    unsigned color : 1, : 0;",
    "    node_t *left, *right;",
    "    union \{ long l; double d; \} value;",
    "    struct \{ char tag[4]; int used; \} __attribute__((aligned(8)));",
    "\};",
    "enum color \{ RED, BLACK = 1, \};",
    "typedef enum \{ OP_ADD, OP_SUB = OP_ADD + 2, OP_LAST \} op_t;",
    "struct table \{ size_t count; node_t *items[]; \} __attribute__((packed));",
    "static const char *names[] = \{ \"red\", \"black\" \};",
    "_Static_assert(sizeof(op_t) == sizeof(int), \"op\");",
    "static int compare(const void *a, const void *b) \{",
    "    const node_t *x = a, *y = b;",
    "    return (x->key > y->key) - (x->key < y->key);",
    "\}",
    "static node_t *insert(node_t *root, node_t *n) \{",
    "    if (!root) \{ return n; \}",
    "    if (n->key < root->key) \{ root->left = insert(root->left, n); \} else \{ root->right = insert(root->right, n); \}",
    "    return root;",
    "\}",
    "int old_sum(count, values) int count; const int *values; \{",
    "    int s = 0; for (int i = 0; i < count; i++) \{ s += values[i]; \} return s;",
    "\}",
    "__extension__ typedef long long wide_t;",
    "wide_t total(op_t op, wide_t a, wide_t b) __attribute__((const));",
    "int main(int argc, char **argv) \{",
    "    node_t nodes[3] = \{ \{ 1 \}, \{ 2 \}, \{ 3 \} \};",
    "    node_t *root = 0;",
    "    for (int i = 0; i < 3; i++) \{ root = insert(root, &nodes[i]); \}",
    "    qsort(nodes, 3, sizeof(node_t), compare);",
    "    printf(\"%s %d\\n\", names[RED], old_sum(argc, (const int *)argv));",
    "    return 0;",
    "\}")

[test(description = "the whole units of test_c_parse_unit.das: the preprocessed own headers and its program read as one text, a unit and its header through the preprocessor, a macro expanding to a refused construct; the LR unit entry's tree, table, side tables and error equal the RD parser's")]
def test_lr_whole_units(t : T?) {
    let text = "{join(PREPROCESSED_HEADERS, "\n")}\n{join(PROGRAM, "\n")}"
    var rd_unit : CLrParser
    c_parser_open_text(rd_unit.lexer.cp, text, "x.c")
    var lr_unit : CLrParser
    c_parser_open_text(lr_unit.lexer.cp, text, "x.c")
    let rd = unit_dump(rd_unit, false)
    t |> success(!starts_with(rd, "error: "), slice(rd, 0, 300))
    t |> equal(unit_dump(lr_unit, true), rd, "headers and program")
    for (files in fixed_array(("list.h", "#define FIELD(type, name) type name;\n#define ALIGNED(n) __attribute__((aligned(n)))\ntypedef struct node \{ FIELD(int, key) FIELD(struct node *, next) \} node;\n",
                               "#include \"list.h\"\n#define SQ(x) ((x) * (x))\n#define CAT(a, b) a ## b\nint CAT(sq, r)(node *n) ALIGNED(8);\nint sqr(node *n) \{ return SQ(n->key + 1); \}\n"),
                              ("gen.h", "", "#define GEN(x) _Generic(x, int: 1)\nint v = GEN(2);\n"))) {
        var inscope dumps : array<string>
        dumps |> reserve(2)
        for (lr in fixed_array(false, true)) {
            var mem = new PpMemoryProvider()
            mem->add(files._0, files._1)
            mem->add("main.c", files._2)
            var p : CLrParser
            c_parser_open_source(p.lexer.cp, mem, "main.c", array<string>(), array<string>())
            dumps |> push(unit_dump(p, lr))
        }
        t |> equal(dumps[1], dumps[0], files._2)
    }
}

// units whose error stands at a block's, a statement expression's, a record body's or an
// initializer list's `}`
let private BRACE_ERROR_ROWS = fixed_array(
    "void f(int x) \{ x = 1 \}", "void f(void) \{ do ; while (1) \}", "int f(void) \{ switch \}",
    "void f(void) \{ if (1) \{ \} else \}", "int g(void) \{\n  int a[-1];\n  switch\n\}\n",
    "int g(void) \{\n  int a[-1];\n  int x;\n  x = 1\n\}\n", "int g(int c) \{\n  int a[-1];\n  if (c) \{ \} else\n\}\n",
    "void f(int x) \{ \{ \{ x = 1 \} \} \}", "void f(int x) \{ if (x) \{ x = 2 \} \}", "void f(int x) \{ while (x) \{ switch \} \}",
    "void f(int x) \{ for (;;) \{ int y = x \} \}", "void f(int x) \{ \{ x++; \} x = 1 \} int after;",
    "int f(int x) \{ return (\{ x = 1 \}); \}", "int f(int x) \{ return (\{ int y = x; y \}); \}",
    "int f(int x) \{ return (\{ if (x) \{ x \} 1; \}); \}", "struct S \{ int a; int b \}; int x;",
    "void f(void) \{ struct S \{ int a \} s; \}", "enum E \{ A B \};", "enum E \{ A = \};", "void f(void) \{ enum \{ A = \} e; \}",
    "int a[] = \{ 1, 2 + \};", "int a[] = \{ 1 2 \};", "void f(void) \{ int a[] = \{ 1, \}; int b[] = \{ 3 + \}; \}",
    "struct P \{ int x, y; \} p = \{ .x = 1 + \};", "int a[2][2] = \{ \{ 1, 2 \}, \{ 3 + \} \};",
    "void f(void) \{ typedef int T; \{ T x = 1 \} T y; \}")

// old-style definitions whose identifier list no declaration list types, read whole and through the
// prefix re-read; malformed old-style definitions cut at the end of input or with an error in the
// declaration list - an unterminated declaration, a missing `;` between declarations, a name the
// identifier list lacks or declares twice, a pointer or qualifier before the end, a body cut at its
// first tokens
let private KR_ROWS = fixed_array(
    "int\nf (b)\n\{\n  return (b >> 1) > 0;\n\}\n", "unsigned\nf1 (x)\n\{\n  return ((unsigned) (x != 0) - 3) / 2;\n\}\n",
    "int\nf (foo, bar, com)\n\{\n  unsigned align;\n  return 0;\n\}\n", "int f(a) \{ return a; \}", "int f(a, b) \{ \}",
    "int f(a) int a \{ return a; \}", "int f(a) int a, b \{ \}", "int f(a, b) int a int b; \{ \}",
    "int f(a) int a = 1 \{ \}", "int f(a) int a", "int f(a) int a, b", "int f(a) int a, b;", "int f(a) int",
    "int f(a) int a; int", "int f(a, b) int a, int b; \{ \}", "int f(a, b) int a; int b \{ \}",
    "int f(a, T) int a; \{ \}", "int f(a) int a; \{", "int f(a) int a; \{ return", "int f(a) int a; \{ return a",
    "int f(a) register", "int f(a) int a[", "int f(a) int (a", "int f(a, b) int a; b; \{ \}", "int f(a) int a, a",
    "int f(a) int *b", "int f(a, b) int a, b", "int f(a) int b", "int f(a) int a; int a", "int f(a) int a = b",
    "int f(a) T b", "int f(a) int a, *c", "int f(a) struct S b", "int f(a) int **b", "int f(a) int * const b",
    "int f(a) int a, b, c", "int f(a) const int b", "int f(a) int a; int *", "int f(a) long long b",
    "int f(a) int a, *c;", "int f(a) int * volatile", "int f(a) int a, * const")

// units refused in a grammar action - a loop's conflicting hints, a for declaration with a storage class,
// asm literals, qualifiers and sections, string concatenation, array declarators in type names and
// parameters, a parameter's attributes - each with a declaration after it, and units whose error
// cuts a for statement's header at each of its clauses
let private REFUSAL_ROWS = fixed_array(

    "int f(int n) \{\n#pragma clang loop unroll(enable) unroll(full)\n    while (n) n--;\n    return n;\n\}\nint g;\n",
    "int f(int n) \{\n#pragma clang loop unroll(enable) unroll(full)\n    do n--; while (n);\n    return n;\n\}\nint g;\n",
    "int f(int n) \{\n#pragma clang loop unroll(enable) unroll(full)\n    for (; n; ) n--;\n    return n;\n\}\nint g;\n",
    "int f(int n) \{\n#pragma clang loop unroll(enable) unroll(full)\n    for (int i = 0; i < n; i++) n--;\n    return n;\n\}\nint g;\n",
    "int f(int n) \{\n    for (static int i = 0; i < n; i++) n--;\n    return n;\n\}\nint g;\n",
    "void f(void) \{\n    asm (L\"nop\");\n\}\nint g;\n",
    "void f(void) \{\n    asm volatile volatile (\"nop\");\n\}\nint g;\n",
    "void f(void) \{\n    asm goto (\"jmp %%l0\" : : : );\n\}\nint g;\n",
    "void f(void) \{\n    asm goto (\"jmp %%l0\" : : );\n\}\nint g;\n",
    "void f(int x) \{\n    asm (\"\" : L\"=r\" (x));\n\}\nint g;\n",
    "void f(int x) \{\n    asm (\"\" : [o] L\"=r\" (x));\n\}\nint g;\n",
    "void f(void) \{\n    asm (\"\" : : : L\"memory\");\n\}\nint g;\n",
    "void f(void) \{\n    asm (\"\" : : : \"cc\", L\"memory\");\n\}\nint g;\n",
    "const char *s = u8\"a\" L\"b\";\nint g;\n", "int n = sizeof(int[const 3]);\nint g;\n",
    "int n = sizeof(int (*)[const 3]);\nint g;\n", "void f(int a[static]);\nint g;\n",
    "void f(int a[static *]);\nint g;\n", "void f(int a[const static const 3]);\nint g;\n",
    "void f(int a[static const static 3]);\nint g;\n", "int x asm(L\"foo\");\nint g;\n",
    "void f(int a[3][const 3], int b);\ntypedef int a;\na g;\n", "void f(int a[3][const 3]) \{ \}\nint g;\n",
    "void f(int a[3][const 3] __attribute__((aligned(4))));\nint g;\n",
    "void f(int a[3][const 3] __attribute__((aligned(4 +))));\nint g;\n",
    "void f(int a[3][const 3] __attribute__((aligned(a))));\nint g;\n",
    "void f(int a __attribute__((aligned(4 +))));\nint g;\n",
    "void f(int a __attribute__((aligned(4))) __attribute__((aligned(4 +))));\nint g;\n",
    "void f(int x) \{\n    for (@; x; ) ;\n\}\n", "void f(int x) \{\n    for (x; @; ) ;\n\}\n",
    "void f(int x) \{\n    for (x; x; @) ;\n\}\n", "void f(int x) \{\n    for (; @; ) ;\n\}\n",
    "void f(int x) \{\n    for (int i = 0; @; ) ;\n\}\n", "void f(int x) \{\n    for (x; x; x) @\n\}\n",
    "void f(int x) \{\n    for (_Thread_local int i = 0; x; ) ;\n\}\n",
    "void f(int x) \{\n    for (x = @; x; ) ;\n\}\n", "void f(int x) \{\n    while (@) ;\n\}\n",
    "void f(int x) \{\n    for (;; @) ;\n\}\n",
    "void f(int a[const static]);\nint g;\n", "void f(int a[static const *]);\nint g;\n", "void f(void) \{\n    asm __volatile__ volatile (\"nop\");\n\}\nint g;\n",
    "void f(void) \{\n    asm goto goto (\"nop\" : : : : L);\nL:;\n\}\nint g;\n")

// the operands a prefix's end cuts after their operator, each spelled after `int x, y;`
let private CUT_OPERANDS = fixed_array(
    "3 +", "(int)3 +", "g(1) +", "-3 +", "3 + 4 +", "3 ||", "3 *", "sizeof x +", "x++ +", "(int)\{1\} +", "\"a\"[0] +",
    "x ? 1 +", "x = y +", "x, y +", "&x[1] +", "!x &&")

// the places a cut operand stands in: `@` the operand
let private CUT_PLACES = fixed_array(
    "int v[] = \{ @", "int v[] = \{ 1, \{ @", "int v[] = \{ [0] = @", "struct P \{ int x; \} p = \{ .x = @",
    "void f(void) \{ int v[] = \{ 1, @", "int f(void) \{ return (\{ @", "int f(void) \{ return (\{ if (x) @",
    "int f(void) \{ return (\{ L: @", "int f(void) \{ return (\{ for (;;) @", "int f(void) \{ return (\{ switch (x) \{ case 1: @",
    "int f(void) \{ return (\{ switch (x) @", "void f(void) \{ x = @", "void f(void) \{ if (x) @", "void f(void) \{ L: @",
    "void f(void) \{ while (x) \{ @", "int z = @")

// an asm statement cut at each point of its operand and clobber lists
let private ASM_CUTS = fixed_array(
    "void f(void) \{ asm(", "void f(void) \{ asm(\"\"", "void f(void) \{ asm(\"\" :", "void f(void) \{ asm(\"\" : \"=r\"",
    "void f(void) \{ asm(\"\" : \"=r\"(", "void f(void) \{ asm(\"\" : \"=r\"(x", "void f(void) \{ asm(\"\" : \"=r\"(x)",
    "void f(void) \{ asm(\"\" : \"=r\"(x),", "void f(void) \{ asm(\"\" : \"=r\"(x) :", "void f(void) \{ asm(\"\" : \"=r\"(x) : \"r\"(y)",
    "void f(void) \{ asm(\"\" : \"=r\"(x) : \"r\"(y) :", "void f(void) \{ asm(\"\" : : : \"memory\"",
    "void f(void) \{ asm(\"\" : : : \"memory\",", "void f(void) \{ asm(\"\" : : : \"memory\")",
    "void f(void) \{ asm volatile(\"\" : [o] \"=r\"(x)", "void f(void) \{ asm goto(\"\" : : : : L",
    "int f(void) \{ return (\{ __asm__(\"\" : \"=r\"(x)", "void f(void) \{ if (x) asm(\"\" : : \"r\"(x + 1)")

// the unit `text` read as text named `t.c` by the RD parser or the LR grammar as the parser A/B
// lane reads it: the unit, then after an error the prefix re-read by the same parser, each with the
// typedef-name table and the side tables
def private reading_of(text : string; lr : bool) : string {
    var p : CParser
    c_parser_open_text(p, text, "t.c")
    let u = lr ? c_lr_unit_of(p) : c_unit(p)
    return c_reading_dump(p, u, false) $(var q) => lr ? c_lr_unit_of(q) : c_unit(q)
}

// the brace-error rows, every cut operand in every place, and the asm cuts
def private prefix_rows() : array<string> {
    var rows : array<string>
    rows |> reserve(length(BRACE_ERROR_ROWS) + length(KR_ROWS) + length(REFUSAL_ROWS) + length(CUT_PLACES) * length(CUT_OPERANDS) + length(ASM_CUTS))
    rows |> push_from(BRACE_ERROR_ROWS)
    rows |> push_from(KR_ROWS)
    rows |> push_from(REFUSAL_ROWS)
    for (place in CUT_PLACES) {
        for (operand in CUT_OPERANDS) {
            rows |> push("int a[-1];\nint x, y;\nint g(int);\n{replace(place, "@", operand)}")
        }
    }
    for (text in ASM_CUTS) {
        rows |> push("int x, y;\n{text}")
    }
    return <- rows
}

[test(description = "units with an error at a block's, statement expression's, record body's or initializer list's closing brace, old-style definitions with no declaration list and malformed ones cut in their declaration list, units a grammar action refuses and units cut in a for statement's header, units a prefix's end cuts after a binary operand in initializer lists, statement expressions and statements, and asm statements cut inside their operand and clobber lists: the LR reading, its prefix re-read and the side tables after each equal the RD parser's")]
def test_lr_unit_prefix_equals_rd(t : T?) {
    var inscope rows <- prefix_rows()
    var differ = 0
    for (text in rows) {
        let rd = reading_of(text, false)
        let lr = reading_of(text, true)
        if (rd != lr) {
            differ++
            to_log(LOG_INFO, "PREFIX-DIFF {replace(text, "\n", "\\n")}\n  rd: {replace(rd, "\n", " | ")}\n  lr: {replace(lr, "\n", " | ")}\n")
        }
        t |> success(rd == lr, "{text}\n  rd: {rd}\n  lr: {lr}")
    }
    to_log(LOG_INFO, "PREFIX-COUNT {length(rows) - differ}/{length(rows)} equal\n")
}

// units with a `;` right before a closer, clang's place in the label and its text where the repo's convention
// stands for it: the closers clang's balanced-delimiter recovery reads as `unexpected ';' before` and those it does not
let private SEMI_CLOSER_ROWS = fixed_array(
    ("void f(void) \{ __asm__(\"\" ;); \}", "S30-s1 clang 1:27: expected ')'", "1:27: expected ')'"),
    ("void f(int x) \{ __asm__(\"\" : : \"r\"(x) ;); \}", "S30-s2 clang 1:39: expected ')'", "1:39: expected ')'"),
    ("void f(void) \{ __asm__ volatile (\"\" : : : \"memory\" ;); \}", "S30-s3 clang 1:52: expected ')'", "1:52: expected ')'"),
    ("void f(int n, ...) \{ __builtin_va_list ap; int x = __builtin_va_arg(ap, int;); \}", "S30-s4 clang 1:76: expected ')'", "1:76: expected ')'"),
    ("void f(int x) \{ __asm__(\"\" : \"=r\"(x;)); \}", "S30-s5 clang 1:36: unexpected ';' before ')'", "1:36: unexpected ';' before ')'"),
    ("int x = __builtin_types_compatible_p(int, int;);", "S30-s6 clang 1:46: unexpected ';' before ')'", "1:46: unexpected ';' before ')'"),
    ("void f(void) \{ int a[2] = \{1;\}; \}", "S30-s7 clang 1:29: unexpected ';' before '\}'", "1:29: unexpected ';' before '\}'"),
    ("int a[2] = \{1;\};", "S30-s8 clang 1:14: unexpected ';' before '\}'", "1:14: unexpected ';' before '\}'"),
    ("struct P \{ int a; \} p = \{ .a = 1; \};", "S30-s9 clang 1:33: unexpected ';' before '\}'", "1:33: unexpected ';' before '\}'"),
    ("int *p = (int[])\{1;\};", "S30-s10 clang 1:19: unexpected ';' before '\}'", "1:19: unexpected ';' before '\}'"),
    ("int a[2][2] = \{\{1;\}\};", "S30-s11 clang 1:18: unexpected ';' before '\}'", "1:18: unexpected ';' before '\}'"),
    ("int a[2] = \{1, 2;\};", "S30-s12 clang 1:17: unexpected ';' before '\}'", "1:17: unexpected ';' before '\}'"),
    ("enum \{ A; \};", "S30-s13 clang 1:9: expected '= constant-expression' or end of enumerator definition", "1:9: expected '= constant-expression' or end of enumerator definition"),
    ("__asm__(\"\" ;);", "S30-s14 clang 1:12: unexpected ';' before ')'", "1:12: unexpected ';' before ')'"),
    ("int x; __asm__(\"\" ;); int y;", "S30-s15 clang 1:19: unexpected ';' before ')'", "1:19: unexpected ';' before ')'"))

[test(description = "a `;` right before a closer: before a call's, subscript's, operand's, initializer list's or file-scope asm's closer it is clang's `unexpected ';' before`, before an asm statement's `)`, `__builtin_va_arg`'s `)` or an enum body's `}` it is the token the closer was expected at; both parsers read each unit and its prefix alike")]
def test_lr_semi_closer_rows(t : T?) {
    for (row in SEMI_CLOSER_ROWS) {
        let rd = reading_of(row._0, false)
        t |> equal(reading_of(row._0, true), rd, row._1)
        t |> success(starts_with(rd, "error: t.c:{row._2}\n"), "{row._1}: {slice(rd, 0, 200)}")
    }
}

// a parameter list or declarator around a statement expression whose block holds an error: the block's and its
// statements' scopes close before the list's, which keeps its bindings, on the error's way out and in the prefix re-read;
// and a parameter list's error in a function named like a typedef - no name bound past the error
let private SCOPE_UNWIND_ROWS = fixed_array(
    "void g(void) \{\n  void h(int a[(\{ int q; q + ; \})]);\n\}",
    "void g(void) \{ void h(int a[(\{ int q; if (q) \{ int r; r + ; \} 0; \})]); \}",
    "void g(void) \{ void h(int (*p)(int b[(\{ int q; q + ; \})]), int c); \}",
    "void g(void) \{ void h(int a[(\{ int q; while (q) q + ; 0; \})], int T); \}",
    "void g(void) \{ void h(int a[(\{ int q; for (int i = 0; i < q; i +) ; 0; \})]); \}",
    "void g(void) \{ typedef int X[(\{ int X; 1 + ; \})]; \}",
    "void g(void) \{ int a = (\{ int T; T + ; \}); \}",
    "typedef int T; void g(void) \{ void h(int T, int a[(\{ T + ; \})]); \}",
    "typedef int f; int f(a, a) int a; \{ return 0; \}", "typedef int f; int f(int a, int a) \{ return 0; \}")

[test(description = "a statement expression's block holding an error inside a parameter list's array size or a declarator's: both parsers close the block's and its statements' scopes before the parameter list's - which keeps its bindings in prototype_bindings - on the error's way out and in the prefix re-read, the readings equal")]
def test_lr_scope_unwind_rows(t : T?) {
    for (text in SCOPE_UNWIND_ROWS) {
        t |> equal(reading_of(text, true), reading_of(text, false), text)
    }
}

// old-style definitions whose declaration list holds an error or ends at the end of input: both parsers read the
// unit and its prefix re-read alike - a refused word pending, an array declarator the prefix's end closes, a typedef
// name at a declaration's start - the RD error at clang's place (clang's text in the label); RF31: the end of input
// after each place of an identifier list, its `)`, a declaration list's specifier, qualifier, storage class, typedef
// name or tag, inside a declarator at `(`, `*`, a name, `[`, `[...]`, after the declarator and after `,`, and a token
// refused right after a complete list declarator
let private KR_PREFIX_ROWS = fixed_array(
    ("int f(a, b) int b; _Noreturn int a[; \{\}", "S30-k1 clang 1:36: expected expression", "1:36: expected expression"),
    ("int f(a, b) int b; _Noreturn int a; \{ return a; \}", "S30-k2 clang 1:20: '_Noreturn' can only appear on functions", "1:20: expected 'register' as a parameter's storage class, got '_Noreturn'"),
    ("int f(a, b) int b; _Noreturn", "S30-k3 clang 1:29: expected identifier or '('", "1:29: expected a declarator, got end of input"),
    ("int f(a, b) int b; int", "S30-k4 clang 1:23: expected identifier or '('", "1:23: expected a declarator, got end of input"),
    ("int f(a, b) int b; const", "S30-k5 clang 1:25: expected identifier or '('", "1:25: expected a declarator, got end of input"),
    ("int f(a, b) int b; int *", "S30-k6 clang 1:25: expected identifier or '('", "1:25: expected a declarator, got end of input"),
    ("int f(a, b) int b; unsigned long", "S30-k9 clang 1:33: expected identifier or '('", "1:33: expected a declarator, got end of input"),
    ("int f(a, b) int b; int *const", "S30-k10 clang 1:30: expected identifier or '('", "1:30: expected a declarator, got end of input"),
    ("int f(a, b) int b; const int *", "S30-k11 clang 1:31: expected identifier or '('", "1:31: expected a declarator, got end of input"),
    ("typedef int T; int f(a, b) int b; T", "S30-k12 clang 1:36: expected identifier or '('", "1:36: expected a declarator, got end of input"),
    ("typedef int T; int f(a) T", "S30-k13 clang 1:26: expected identifier or '('", "1:26: expected a declarator, got end of input"),
    ("typedef int T; int f(a, b) int b, T", "S30-k14 clang 1:35: parameter named 'T' is missing", "1:35: expected a name of the identifier list, got 'T'"),
    ("int f(", "RF31-001 clang 1:7: expected parameter declarator", "1:7: expected a parameter declaration, got end of input"),
    ("int f(a", "RF31-002 clang 1:7: unknown type name 'a'", "1:7: expected a parameter declaration, got 'a'"),
    ("int f(a,", "RF31-003 clang 1:9: expected identifier", "1:9: expected a parameter name, got end of input"),
    ("int f(a, ", "RF31-004 clang 1:10: expected identifier", "1:10: expected a parameter name, got end of input"),
    ("int f(a, b", "RF31-005 clang 1:11: expected ')'", "1:11: expected ')'"),
    ("int f(a, b,", "RF31-006 clang 1:12: expected identifier", "1:12: expected a parameter name, got end of input"),
    ("void w(a, b", "RF31-007 clang 1:12: expected ')'", "1:12: expected ')'"),
    ("void w(a, b, c", "RF31-008 clang 1:15: expected ')'", "1:15: expected ')'"),
    ("int f(a b", "RF31-009 clang 1:7: unknown type name 'a'", "1:7: expected a parameter declaration, got 'a'"),
    ("int f(a)", "RF31-010 clang 1:9: expected function body after function declarator", "1:9: expected a declaration, got end of input"),
    ("int f(a) ", "RF31-011 clang 1:10: expected function body after function declarator", "1:10: expected a declaration, got end of input"),
    ("int f(a, b)", "RF31-012 clang 1:12: expected function body after function declarator", "1:12: expected a declaration, got end of input"),
    ("int (*f(a", "RF31-013 clang 1:9: unknown type name 'a'", "1:9: expected a parameter declaration, got 'a'"),
    ("int (*f(a)", "RF31-014 clang 1:11: expected ')'", "1:11: expected ')'"),
    ("int (*f(a))", "RF31-015 clang 1:12: expected function body after function declarator", "1:12: expected a declaration, got end of input"),
    ("int (*f(a)) int", "RF31-016 clang 1:16: expected identifier or '('", "1:16: expected a declarator, got end of input"),
    ("int (*f(a)) int a", "RF31-017 clang 1:18: expected ';' at end of declaration", "1:18: expected ';' at end of declaration"),
    ("int (*f(a)) int a;", "RF31-018 clang 1:19: expected function body after function declarator", "1:19: expected a declaration, got end of input"),
    ("typedef int T; int f(a, T", "RF31-019 clang 1:25: unexpected type name 'T': expected identifier", "1:25: unexpected type name 'T': expected identifier"),
    ("typedef int T; int f(a, b) T", "RF31-020 clang 1:29: expected identifier or '('", "1:29: expected a declarator, got end of input"),
    ("int (*f(a) int", "RF31-021 clang 1:12: expected ')'", "1:12: expected ')'"),
    ("int (*f(a) int a;", "RF31-022 clang 1:12: expected ')'", "1:12: expected ')'"),
    ("int (*f(a) \{", "RF31-023 clang 1:12: expected ')'", "1:12: expected ')'"),
    ("int (*f(a)) int a; \{", "RF31-024 clang 1:21: expected '\}'", "1:21: expected '\}'"),
    ("int (*f(a) x", "RF31-025 clang 1:12: expected ')'", "1:12: expected ')'"),
    ("int f(a) _Noreturn int a", "RF31-026 clang 1:10: '_Noreturn' keyword must precede function declarator", "1:10: expected 'register' as a parameter's storage class, got '_Noreturn'"),
    ("int f(a) _Noreturn int b", "RF31-027 clang 1:10: '_Noreturn' keyword must precede function declarator", "1:10: expected 'register' as a parameter's storage class, got '_Noreturn'"),
    ("int f(a) inline int a", "RF31-028 clang 1:10: 'inline' can only appear on functions", "1:10: expected 'register' as a parameter's storage class, got 'inline'"),
    ("int f(a) inline int (*a)", "RF31-029 clang 1:10: 'inline' can only appear on functions", "1:10: expected 'register' as a parameter's storage class, got 'inline'"),
    ("int f(a) register a", "RF31-030 clang 1:19: unknown type name 'a'", "1:19: unknown type name 'a'"),
    ("int f(a) const a", "RF31-031 clang 1:16: unknown type name 'a'", "1:16: unknown type name 'a'"),
    ("int f(a) register b", "RF31-032 clang 1:19: unknown type name 'b'", "1:19: unknown type name 'b'"),
    ("int f(a) int a(b)", "RF31-033 clang 1:16: a parameter list without types is only allowed in a function definition", "1:16: a parameter list without types is only allowed in a function definition"),
    ("int f(a) int a(b, c)", "RF31-034 clang 1:16: a parameter list without types is only allowed in a function definition", "1:16: a parameter list without types is only allowed in a function definition"),
    ("int f(a) int (*a)(b)", "RF31-035 clang 1:19: a parameter list without types is only allowed in a function definition", "1:19: a parameter list without types is only allowed in a function definition"),
    ("int f(a) static int a", "RF31-036 clang 1:10: invalid storage class specifier in function declarator", "1:10: expected 'register' as a parameter's storage class, got 'static'"),
    ("int f(a) extern int a[*]", "RF31-037 clang 1:10: invalid storage class specifier in function declarator", "1:10: expected 'register' as a parameter's storage class, got 'extern'"),
    ("int f(a, b) int a, b[*]", "RF31-038 clang 1:21: star modifier used outside of function prototype", "1:21: star modifier used outside of function prototype"),
    ("int f(a, b) int a, (*b)", "RF31-039 clang 1:24: expected ';' at end of declaration", "1:24: expected ';' at end of declaration"),
    ("int f(a, b) int a, (*b", "RF31-040 clang 1:23: expected ')'", "1:23: expected ')'"),
    ("int f(a, b) int a, c", "RF31-041 clang 1:20: parameter named 'c' is missing", "1:20: expected a name of the identifier list, got 'c'"),
    ("int f(a) int a[*], b", "RF31-042 clang 1:15: star modifier used outside of function prototype", "1:15: star modifier used outside of function prototype"),
    ("int f(a) int a, a", "RF31-043 clang 1:17: redefinition of parameter 'a'", "1:17: expected a parameter declared once, got 'a'"),
    ("int f(a) int a __attribute__((unused))", "RF31-044 clang 1:39: expected ';' at end of declaration", "1:39: expected ';' at end of declaration"),
    ("int f(a) int a __asm__(\"x\")", "RF31-045 clang 1:15: expected ';' at end of declaration", "1:15: expected ';' at end of declaration"),
    ("int f(a) int", "RF31-046 clang 1:13: expected identifier or '('", "1:13: expected a declarator, got end of input"),
    ("int f(a) const", "RF31-047 clang 1:15: expected identifier or '('", "1:15: expected a declarator, got end of input"),
    ("int f(a) volatile", "RF31-048 clang 1:18: expected identifier or '('", "1:18: expected a declarator, got end of input"),
    ("int f(a) register", "RF31-049 clang 1:18: expected identifier or '('", "1:18: expected a declarator, got end of input"),
    ("int f(a) _Noreturn", "RF31-050 clang 1:10: '_Noreturn' keyword must precede function declarator", "1:10: expected 'register' as a parameter's storage class, got '_Noreturn'"),
    ("int f(a) inline", "RF31-051 clang 1:16: expected identifier or '('", "1:16: expected a declarator, got end of input"),
    ("int f(a) static", "RF31-052 clang 1:10: invalid storage class specifier in function declarator", "1:10: expected 'register' as a parameter's storage class, got 'static'"),
    ("int f(a) unsigned long", "RF31-053 clang 1:23: expected identifier or '('", "1:23: expected a declarator, got end of input"),
    ("int f(a) struct", "RF31-054 clang 1:10: declaration of anonymous struct must be a definition", "1:10: declaration of anonymous struct must be a definition"),
    ("int f(a) struct S", "RF31-055 clang 1:18: expected identifier or '('", "1:18: expected a declarator, got end of input"),
    ("int f(a) struct S \{", "RF31-056 clang 1:20: expected '\}'", "1:20: expected '\}'"),
    ("int f(a) enum E", "RF31-057 clang 1:16: expected identifier or '('", "1:16: expected a declarator, got end of input"),
    ("int f(a) __attribute__((unused))", "RF31-058 clang 1:33: expected function body after function declarator", "1:33: expected a declaration, got end of input"),
    ("int f(a) __attribute__((unused)) int", "RF31-059 clang 1:37: expected identifier or '('", "1:37: expected a declarator, got end of input"),
    ("int f(a) int (", "RF31-060 clang 1:15: expected identifier or '('", "1:15: expected a declarator, got end of input"),
    ("int f(a) int ((", "RF31-061 clang 1:16: expected identifier or '('", "1:16: expected a declarator, got end of input"),
    ("int f(a) int *(", "RF31-062 clang 1:16: expected identifier or '('", "1:16: expected a declarator, got end of input"),
    ("int f(a) int *", "RF31-063 clang 1:15: expected identifier or '('", "1:15: expected a declarator, got end of input"),
    ("int f(a) int * const", "RF31-064 clang 1:21: expected identifier or '('", "1:21: expected a declarator, got end of input"),
    ("int f(a) int a", "RF31-065 clang 1:15: expected ';' at end of declaration", "1:15: expected ';' at end of declaration"),
    ("int f(a) int b", "RF31-066 clang 1:14: parameter named 'b' is missing", "1:14: expected a name of the identifier list, got 'b'"),
    ("int f(a) int a,", "RF31-067 clang 1:16: expected identifier or '('", "1:16: expected a declarator, got end of input"),
    ("int f(a) int a, b", "RF31-068 clang 1:17: parameter named 'b' is missing", "1:17: expected a name of the identifier list, got 'b'"),
    ("int f(a) int a =", "RF31-069 clang 1:15: expected ';' at end of declaration", "1:15: expected ';' at end of declaration"),
    ("int f(a) int a[", "RF31-070 clang 1:16: expected expression", "1:16: expected expression"),
    ("int f(a) int a[2", "RF31-071 clang 1:17: expected ']'", "1:17: expected ']'"),
    ("int f(a) int a[2]", "RF31-072 clang 1:18: expected ';' at end of declaration", "1:18: expected ';' at end of declaration"),
    ("int f(a) int a[*", "RF31-073 clang 1:17: expected expression", "1:17: expected expression"),
    ("int f(a) int a[*]", "RF31-074 clang 1:15: star modifier used outside of function prototype", "1:15: star modifier used outside of function prototype"),
    ("int f(a) int a[2][*]", "RF31-075 clang 1:18: star modifier used outside of function prototype", "1:18: star modifier used outside of function prototype"),
    ("int f(a) int a[2][*", "RF31-076 clang 1:20: expected expression", "1:20: expected expression"),
    ("int f(a) int (*a", "RF31-077 clang 1:17: expected ')'", "1:17: expected ')'"),
    ("int f(a) int (*a)", "RF31-078 clang 1:18: expected ';' at end of declaration", "1:18: expected ';' at end of declaration"),
    ("int f(a) int (*a)(", "RF31-079 clang 1:19: expected parameter declarator", "1:19: expected a parameter declaration, got end of input"),
    ("int f(a) int (*a)(int", "RF31-080 clang 1:22: expected ')'", "1:22: expected ')'"),
    ("int f(a) int (*a)(int)", "RF31-081 clang 1:23: expected ';' at end of declaration", "1:23: expected ';' at end of declaration"),
    ("int f(a) int a(", "RF31-082 clang 1:16: expected parameter declarator", "1:16: expected a parameter declaration, got end of input"),
    ("int f(a) int a()", "RF31-083 clang 1:17: expected ';' at end of declaration", "1:17: expected ';' at end of declaration"),
    ("int f(a) int (a", "RF31-084 clang 1:16: expected ')'", "1:16: expected ')'"),
    ("int f(a) int (a)", "RF31-085 clang 1:17: expected ';' at end of declaration", "1:17: expected ';' at end of declaration"),
    ("int f(a) int (*b", "RF31-086 clang 1:17: expected ')'", "1:17: expected ')'"),
    ("int f(a) int (*b)", "RF31-087 clang 1:16: parameter named 'b' is missing", "1:16: expected a name of the identifier list, got 'b'"),
    ("int f(a) register int", "RF31-088 clang 1:22: expected identifier or '('", "1:22: expected a declarator, got end of input"),
    ("int f(a) register int a", "RF31-089 clang 1:24: expected ';' at end of declaration", "1:24: expected ';' at end of declaration"),
    ("int f(a) const int *", "RF31-090 clang 1:21: expected identifier or '('", "1:21: expected a declarator, got end of input"),
    ("int f(a) _Noreturn int b(", "RF31-091 clang 1:10: '_Noreturn' keyword must precede function declarator", "1:10: expected 'register' as a parameter's storage class, got '_Noreturn'"),
    ("int f(a) struct S *a", "RF31-092 clang 1:21: expected ';' at end of declaration", "1:21: expected ';' at end of declaration"),
    ("int f(a) int a __asm__(", "RF31-093 clang 1:15: expected ';' at end of declaration", "1:15: expected ';' at end of declaration"),
    ("typedef int T; int f(a) T", "RF31-094 clang 1:26: expected identifier or '('", "1:26: expected a declarator, got end of input"),
    ("typedef int T; int f(a) const T", "RF31-095 clang 1:32: expected identifier or '('", "1:32: expected a declarator, got end of input"),
    ("typedef int T; int f(a) register T", "RF31-096 clang 1:35: expected identifier or '('", "1:35: expected a declarator, got end of input"),
    ("typedef int T; int f(a) volatile T", "RF31-097 clang 1:35: expected identifier or '('", "1:35: expected a declarator, got end of input"),
    ("typedef int T; int f(a) T *", "RF31-098 clang 1:28: expected identifier or '('", "1:28: expected a declarator, got end of input"),
    ("typedef int T; int f(a) T a", "RF31-099 clang 1:28: expected ';' at end of declaration", "1:28: expected ';' at end of declaration"),
    ("typedef int T; int f(a) T (", "RF31-100 clang 1:28: expected identifier or '('", "1:28: expected a declarator, got end of input"),
    ("typedef int T; int f(a) T (*a", "RF31-101 clang 1:30: expected ')'", "1:30: expected ')'"),
    ("typedef int T; int f(a) T a[*]", "RF31-102 clang 1:28: star modifier used outside of function prototype", "1:28: star modifier used outside of function prototype"),
    ("int f(a) int a;", "RF31-103 clang 1:16: expected function body after function declarator", "1:16: expected a declaration, got end of input"),
    ("int f(a) int a; int", "RF31-104 clang 1:20: expected identifier or '('", "1:20: expected a declarator, got end of input"),
    ("int f(a) int a; const", "RF31-105 clang 1:22: expected identifier or '('", "1:22: expected a declarator, got end of input"),
    ("int f(a) int a; volatile", "RF31-106 clang 1:25: expected identifier or '('", "1:25: expected a declarator, got end of input"),
    ("int f(a) int a; register", "RF31-107 clang 1:25: expected identifier or '('", "1:25: expected a declarator, got end of input"),
    ("int f(a) int a; _Noreturn", "RF31-108 clang 1:26: expected identifier or '('", "1:26: expected a declarator, got end of input"),
    ("int f(a) int a; inline", "RF31-109 clang 1:23: expected identifier or '('", "1:23: expected a declarator, got end of input"),
    ("int f(a) int a; static", "RF31-110 clang 1:17: invalid storage class specifier in function declarator", "1:17: expected 'register' as a parameter's storage class, got 'static'"),
    ("int f(a) int a; unsigned long", "RF31-111 clang 1:30: expected identifier or '('", "1:30: expected a declarator, got end of input"),
    ("int f(a) int a; struct", "RF31-112 clang 1:17: declaration of anonymous struct must be a definition", "1:17: declaration of anonymous struct must be a definition"),
    ("int f(a) int a; struct S", "RF31-113 clang 1:25: expected identifier or '('", "1:25: expected a declarator, got end of input"),
    ("int f(a) int a; struct S \{", "RF31-114 clang 1:27: expected '\}'", "1:27: expected '\}'"),
    ("int f(a) int a; enum E", "RF31-115 clang 1:23: expected identifier or '('", "1:23: expected a declarator, got end of input"),
    ("int f(a) int a; __attribute__((unused))", "RF31-116 clang 1:40: expected identifier or '('", "1:40: expected a declarator, got end of input"),
    ("int f(a) int a; __attribute__((unused)) int", "RF31-117 clang 1:44: expected identifier or '('", "1:44: expected a declarator, got end of input"),
    ("int f(a) int a; int (", "RF31-118 clang 1:22: expected identifier or '('", "1:22: expected a declarator, got end of input"),
    ("int f(a) int a; int ((", "RF31-119 clang 1:23: expected identifier or '('", "1:23: expected a declarator, got end of input"),
    ("int f(a) int a; int *(", "RF31-120 clang 1:23: expected identifier or '('", "1:23: expected a declarator, got end of input"),
    ("int f(a) int a; int *", "RF31-121 clang 1:22: expected identifier or '('", "1:22: expected a declarator, got end of input"),
    ("int f(a) int a; int * const", "RF31-122 clang 1:28: expected identifier or '('", "1:28: expected a declarator, got end of input"),
    ("int f(a) int a; int a", "RF31-123 clang 1:21: redefinition of parameter 'a'", "1:21: expected a parameter declared once, got 'a'"),
    ("int f(a) int a; int b", "RF31-124 clang 1:21: parameter named 'b' is missing", "1:21: expected a name of the identifier list, got 'b'"),
    ("int f(a) int a; int a,", "RF31-125 clang 1:21: redefinition of parameter 'a'", "1:21: expected a parameter declared once, got 'a'"),
    ("int f(a) int a; int a, b", "RF31-126 clang 1:21: redefinition of parameter 'a'", "1:21: expected a parameter declared once, got 'a'"),
    ("int f(a) int a; int a =", "RF31-127 clang 1:21: redefinition of parameter 'a'", "1:21: expected a parameter declared once, got 'a'"),
    ("int f(a) int a; int a[", "RF31-128 clang 1:23: expected expression", "1:23: expected expression"),
    ("int f(a) int a; int a[2", "RF31-129 clang 1:24: expected ']'", "1:24: expected ']'"),
    ("int f(a) int a; int a[2]", "RF31-130 clang 1:21: redefinition of parameter 'a'", "1:21: expected a parameter declared once, got 'a'"),
    ("int f(a) int a; int a[*", "RF31-131 clang 1:24: expected expression", "1:24: expected expression"),
    ("int f(a) int a; int a[*]", "RF31-132 clang 1:22: star modifier used outside of function prototype", "1:22: star modifier used outside of function prototype"),
    ("int f(a) int a; int a[2][*]", "RF31-133 clang 1:25: star modifier used outside of function prototype", "1:25: star modifier used outside of function prototype"),
    ("int f(a) int a; int a[2][*", "RF31-134 clang 1:27: expected expression", "1:27: expected expression"),
    ("int f(a) int a; int (*a", "RF31-135 clang 1:24: expected ')'", "1:24: expected ')'"),
    ("int f(a) int a; int (*a)", "RF31-136 clang 1:23: redefinition of parameter 'a'", "1:23: expected a parameter declared once, got 'a'"),
    ("int f(a) int a; int (*a)(", "RF31-137 clang 1:26: expected parameter declarator", "1:26: expected a parameter declaration, got end of input"),
    ("int f(a) int a; int (*a)(int", "RF31-138 clang 1:29: expected ')'", "1:29: expected ')'"),
    ("int f(a) int a; int (*a)(int)", "RF31-139 clang 1:23: redefinition of parameter 'a'", "1:23: expected a parameter declared once, got 'a'"),
    ("int f(a) int a; int a(", "RF31-140 clang 1:23: expected parameter declarator", "1:23: expected a parameter declaration, got end of input"),
    ("int f(a) int a; int a()", "RF31-141 clang 1:21: redefinition of parameter 'a'", "1:21: expected a parameter declared once, got 'a'"),
    ("int f(a) int a; int (a", "RF31-142 clang 1:23: expected ')'", "1:23: expected ')'"),
    ("int f(a) int a; int (a)", "RF31-143 clang 1:22: redefinition of parameter 'a'", "1:22: expected a parameter declared once, got 'a'"),
    ("int f(a) int a; int (*b", "RF31-144 clang 1:24: expected ')'", "1:24: expected ')'"),
    ("int f(a) int a; int (*b)", "RF31-145 clang 1:23: parameter named 'b' is missing", "1:23: expected a name of the identifier list, got 'b'"),
    ("int f(a) int a; register int", "RF31-146 clang 1:29: expected identifier or '('", "1:29: expected a declarator, got end of input"),
    ("int f(a) int a; register int a", "RF31-147 clang 1:30: redefinition of parameter 'a'", "1:30: expected a parameter declared once, got 'a'"),
    ("int f(a) int a; const int *", "RF31-148 clang 1:28: expected identifier or '('", "1:28: expected a declarator, got end of input"),
    ("int f(a) int a; _Noreturn int b(", "RF31-149 clang 1:33: expected parameter declarator", "1:33: expected a parameter declaration, got end of input"),
    ("int f(a) int a; struct S *a", "RF31-150 clang 1:27: redefinition of parameter 'a'", "1:27: expected a parameter declared once, got 'a'"),
    ("int f(a) int a; int a __asm__(", "RF31-151 clang 1:21: redefinition of parameter 'a'", "1:21: expected a parameter declared once, got 'a'"),
    ("int f(a) int a; int a __attribute__((unused))", "RF31-152 clang 1:21: redefinition of parameter 'a'", "1:21: expected a parameter declared once, got 'a'"),
    ("typedef int T; int f(a) int a; T", "RF31-153 clang 1:33: expected identifier or '('", "1:33: expected a declarator, got end of input"),
    ("typedef int T; int f(a) int a; const T", "RF31-154 clang 1:39: expected identifier or '('", "1:39: expected a declarator, got end of input"),
    ("typedef int T; int f(a) int a; register T", "RF31-155 clang 1:42: expected identifier or '('", "1:42: expected a declarator, got end of input"),
    ("typedef int T; int f(a) int a; volatile T", "RF31-156 clang 1:42: expected identifier or '('", "1:42: expected a declarator, got end of input"),
    ("typedef int T; int f(a) int a; T *", "RF31-157 clang 1:35: expected identifier or '('", "1:35: expected a declarator, got end of input"),
    ("typedef int T; int f(a) int a; T a", "RF31-158 clang 1:34: redefinition of parameter 'a'", "1:34: expected a parameter declared once, got 'a'"),
    ("typedef int T; int f(a) int a; T (", "RF31-159 clang 1:35: expected identifier or '('", "1:35: expected a declarator, got end of input"),
    ("typedef int T; int f(a) int a; T (*a", "RF31-160 clang 1:37: expected ')'", "1:37: expected ')'"),
    ("typedef int T; int f(a) int a; T a[*]", "RF31-161 clang 1:35: star modifier used outside of function prototype", "1:35: star modifier used outside of function prototype"),
    ("int f(a, b) int b; int", "RF31-163 clang 1:23: expected identifier or '('", "1:23: expected a declarator, got end of input"),
    ("int f(a, b) int b; const", "RF31-164 clang 1:25: expected identifier or '('", "1:25: expected a declarator, got end of input"),
    ("int f(a, b) int b; volatile", "RF31-165 clang 1:28: expected identifier or '('", "1:28: expected a declarator, got end of input"),
    ("int f(a, b) int b; register", "RF31-166 clang 1:28: expected identifier or '('", "1:28: expected a declarator, got end of input"),
    ("int f(a, b) int b; _Noreturn", "RF31-167 clang 1:29: expected identifier or '('", "1:29: expected a declarator, got end of input"),
    ("int f(a, b) int b; inline", "RF31-168 clang 1:26: expected identifier or '('", "1:26: expected a declarator, got end of input"),
    ("int f(a, b) int b; static", "RF31-169 clang 1:20: invalid storage class specifier in function declarator", "1:20: expected 'register' as a parameter's storage class, got 'static'"),
    ("int f(a, b) int b; unsigned long", "RF31-170 clang 1:33: expected identifier or '('", "1:33: expected a declarator, got end of input"),
    ("int f(a, b) int b; struct", "RF31-171 clang 1:20: declaration of anonymous struct must be a definition", "1:20: declaration of anonymous struct must be a definition"),
    ("int f(a, b) int b; struct S", "RF31-172 clang 1:28: expected identifier or '('", "1:28: expected a declarator, got end of input"),
    ("int f(a, b) int b; struct S \{", "RF31-173 clang 1:30: expected '\}'", "1:30: expected '\}'"),
    ("int f(a, b) int b; enum E", "RF31-174 clang 1:26: expected identifier or '('", "1:26: expected a declarator, got end of input"),
    ("int f(a, b) int b; __attribute__((unused))", "RF31-175 clang 1:43: expected identifier or '('", "1:43: expected a declarator, got end of input"),
    ("int f(a, b) int b; __attribute__((unused)) int", "RF31-176 clang 1:47: expected identifier or '('", "1:47: expected a declarator, got end of input"),
    ("int f(a, b) int b; int (", "RF31-177 clang 1:25: expected identifier or '('", "1:25: expected a declarator, got end of input"),
    ("int f(a, b) int b; int ((", "RF31-178 clang 1:26: expected identifier or '('", "1:26: expected a declarator, got end of input"),
    ("int f(a, b) int b; int *(", "RF31-179 clang 1:26: expected identifier or '('", "1:26: expected a declarator, got end of input"),
    ("int f(a, b) int b; int *", "RF31-180 clang 1:25: expected identifier or '('", "1:25: expected a declarator, got end of input"),
    ("int f(a, b) int b; int * const", "RF31-181 clang 1:31: expected identifier or '('", "1:31: expected a declarator, got end of input"),
    ("int f(a, b) int b; int a", "RF31-182 clang 1:25: expected ';' at end of declaration", "1:25: expected ';' at end of declaration"),
    ("int f(a, b) int b; int b", "RF31-183 clang 1:24: redefinition of parameter 'b'", "1:24: expected a parameter declared once, got 'b'"),
    ("int f(a, b) int b; int a,", "RF31-184 clang 1:26: expected identifier or '('", "1:26: expected a declarator, got end of input"),
    ("int f(a, b) int b; int a, b", "RF31-185 clang 1:27: redefinition of parameter 'b'", "1:27: expected a parameter declared once, got 'b'"),
    ("int f(a, b) int b; int a =", "RF31-186 clang 1:25: expected ';' at end of declaration", "1:25: expected ';' at end of declaration"),
    ("int f(a, b) int b; int a[", "RF31-187 clang 1:26: expected expression", "1:26: expected expression"),
    ("int f(a, b) int b; int a[2", "RF31-188 clang 1:27: expected ']'", "1:27: expected ']'"),
    ("int f(a, b) int b; int a[2]", "RF31-189 clang 1:28: expected ';' at end of declaration", "1:28: expected ';' at end of declaration"),
    ("int f(a, b) int b; int a[*", "RF31-190 clang 1:27: expected expression", "1:27: expected expression"),
    ("int f(a, b) int b; int a[*]", "RF31-191 clang 1:25: star modifier used outside of function prototype", "1:25: star modifier used outside of function prototype"),
    ("int f(a, b) int b; int a[2][*]", "RF31-192 clang 1:28: star modifier used outside of function prototype", "1:28: star modifier used outside of function prototype"),
    ("int f(a, b) int b; int a[2][*", "RF31-193 clang 1:30: expected expression", "1:30: expected expression"),
    ("int f(a, b) int b; int (*a", "RF31-194 clang 1:27: expected ')'", "1:27: expected ')'"),
    ("int f(a, b) int b; int (*a)", "RF31-195 clang 1:28: expected ';' at end of declaration", "1:28: expected ';' at end of declaration"),
    ("int f(a, b) int b; int (*a)(", "RF31-196 clang 1:29: expected parameter declarator", "1:29: expected a parameter declaration, got end of input"),
    ("int f(a, b) int b; int (*a)(int", "RF31-197 clang 1:32: expected ')'", "1:32: expected ')'"),
    ("int f(a, b) int b; int (*a)(int)", "RF31-198 clang 1:33: expected ';' at end of declaration", "1:33: expected ';' at end of declaration"),
    ("int f(a, b) int b; int a(", "RF31-199 clang 1:26: expected parameter declarator", "1:26: expected a parameter declaration, got end of input"),
    ("int f(a, b) int b; int a()", "RF31-200 clang 1:27: expected ';' at end of declaration", "1:27: expected ';' at end of declaration"),
    ("int f(a, b) int b; int (a", "RF31-201 clang 1:26: expected ')'", "1:26: expected ')'"),
    ("int f(a, b) int b; int (a)", "RF31-202 clang 1:27: expected ';' at end of declaration", "1:27: expected ';' at end of declaration"),
    ("int f(a, b) int b; int (*b", "RF31-203 clang 1:27: expected ')'", "1:27: expected ')'"),
    ("int f(a, b) int b; int (*b)", "RF31-204 clang 1:26: redefinition of parameter 'b'", "1:26: expected a parameter declared once, got 'b'"),
    ("int f(a, b) int b; register int", "RF31-205 clang 1:32: expected identifier or '('", "1:32: expected a declarator, got end of input"),
    ("int f(a, b) int b; register int a", "RF31-206 clang 1:34: expected ';' at end of declaration", "1:34: expected ';' at end of declaration"),
    ("int f(a, b) int b; const int *", "RF31-207 clang 1:31: expected identifier or '('", "1:31: expected a declarator, got end of input"),
    ("int f(a, b) int b; _Noreturn int b(", "RF31-208 clang 1:36: expected parameter declarator", "1:36: expected a parameter declaration, got end of input"),
    ("int f(a, b) int b; struct S *a", "RF31-209 clang 1:31: expected ';' at end of declaration", "1:31: expected ';' at end of declaration"),
    ("int f(a, b) int b; int a __asm__(", "RF31-210 clang 1:25: expected ';' at end of declaration", "1:25: expected ';' at end of declaration"),
    ("int f(a, b) int b; int a __attribute__((unused))", "RF31-211 clang 1:49: expected ';' at end of declaration", "1:49: expected ';' at end of declaration"),
    ("typedef int T; int f(a, b) int b; T", "RF31-212 clang 1:36: expected identifier or '('", "1:36: expected a declarator, got end of input"),
    ("typedef int T; int f(a, b) int b; const T", "RF31-213 clang 1:42: expected identifier or '('", "1:42: expected a declarator, got end of input"),
    ("typedef int T; int f(a, b) int b; register T", "RF31-214 clang 1:45: expected identifier or '('", "1:45: expected a declarator, got end of input"),
    ("typedef int T; int f(a, b) int b; volatile T", "RF31-215 clang 1:45: expected identifier or '('", "1:45: expected a declarator, got end of input"),
    ("typedef int T; int f(a, b) int b; T *", "RF31-216 clang 1:38: expected identifier or '('", "1:38: expected a declarator, got end of input"),
    ("typedef int T; int f(a, b) int b; T a", "RF31-217 clang 1:38: expected ';' at end of declaration", "1:38: expected ';' at end of declaration"),
    ("typedef int T; int f(a, b) int b; T (", "RF31-218 clang 1:38: expected identifier or '('", "1:38: expected a declarator, got end of input"),
    ("typedef int T; int f(a, b) int b; T (*a", "RF31-219 clang 1:40: expected ')'", "1:40: expected ')'"),
    ("typedef int T; int f(a, b) int b; T a[*]", "RF31-220 clang 1:38: star modifier used outside of function prototype", "1:38: star modifier used outside of function prototype"),
    ("void g(int h(a) x", "RF31-441 clang 1:14: a parameter list without types is only allowed in a function definition", "1:14: expected a parameter declaration, got 'a'"),
    ("void g(int h(a) x);", "RF31-442 clang 1:14: a parameter list without types is only allowed in a function definition", "1:14: expected a parameter declaration, got 'a'"),
    ("void g(int h(a));", "RF31-443 clang 1:14: a parameter list without types is only allowed in a function definition", "1:14: expected a parameter declaration, got 'a'"),
    ("void g(int h(a)", "RF31-444 clang 1:14: a parameter list without types is only allowed in a function definition", "1:14: expected a parameter declaration, got 'a'"),
    ("void g(int (*h)(a) x);", "RF31-445 clang 1:17: a parameter list without types is only allowed in a function definition", "1:17: expected a parameter declaration, got 'a'"),
    ("int (*f(a)) x;", "RF31-446 clang 1:13: expected function body after function declarator", "1:13: expected a declaration, got 'x'"),
    ("void w(a, b) x;", "RF31-447 clang 1:14: expected function body after function declarator", "1:14: expected a declaration, got 'x'"),
    ("int f(a) int a, (*b) x;", "RF31-448 clang 1:19: parameter named 'b' is missing", "1:19: expected a name of the identifier list, got 'b'"),
    ("int f(a) int a \{", "RF31-449 clang 1:15: expected ';' at end of declaration", "1:15: expected ';' at end of declaration"),
    ("int f(a) int a x;", "RF31-450 clang 1:15: expected ';' at end of declaration", "1:15: expected ';' at end of declaration"),
    ("int f(a) int b x;", "RF31-451 clang 1:14: parameter named 'b' is missing", "1:14: expected a name of the identifier list, got 'b'"),
    ("int f(a) int a[*] x;", "RF31-452 clang 1:15: star modifier used outside of function prototype", "1:15: star modifier used outside of function prototype"),
    ("int f(a) int (*b) x;", "RF31-453 clang 1:16: parameter named 'b' is missing", "1:16: expected a name of the identifier list, got 'b'"),
    ("int f(a) int a @;", "RF31-454 clang 1:15: expected ';' at end of declaration", "1:15: expected ';' at end of declaration"),
    ("int f(a) int b @;", "RF31-455 clang 1:14: parameter named 'b' is missing", "1:14: expected a name of the identifier list, got 'b'"),
    ("int f(a) int a __extension__;", "RF31-456 clang 1:15: expected ';' at end of declaration", "1:15: expected ';' at end of declaration"),
    ("int f(a) int a = 1;", "RF31-457 clang 1:15: expected ';' at end of declaration", "1:15: expected ';' at end of declaration"),
    ("int f(a) int b = 1;", "RF31-458 clang 1:14: parameter named 'b' is missing", "1:14: expected a name of the identifier list, got 'b'"),
    ("int f(a) int a __asm__(\"x\");", "RF31-459 clang 1:15: expected ';' at end of declaration", "1:15: expected ';' at end of declaration"),
    ("int f(a) int a ) ;", "RF31-460 clang 1:16: extraneous ')' before ';'", "1:16: extraneous ')' before ';'"),
    ("int f(a) int b ) ;", "RF31-461 clang 1:14: parameter named 'b' is missing", "1:14: expected a name of the identifier list, got 'b'"),
    ("int f(a) int a[*] \{", "RF31-462 clang 1:15: star modifier used outside of function prototype", "1:15: star modifier used outside of function prototype"),
    ("int f(a) int a; int a \{", "RF31-463 clang 1:21: redefinition of parameter 'a'", "1:21: expected a parameter declared once, got 'a'"),
    ("int f(a) _Noreturn int a x;", "RF31-464 clang 1:10: '_Noreturn' keyword must precede function declarator", "1:10: expected 'register' as a parameter's storage class, got '_Noreturn'"),
    ("int f(a) register a x;", "RF31-465 clang 1:19: unknown type name 'a'", "1:19: unknown type name 'a'"),
    ("int f(a) int a(b) x;", "RF31-466 clang 1:16: a parameter list without types is only allowed in a function definition", "1:16: a parameter list without types is only allowed in a function definition"))

[test(description = "old-style definitions whose identifier list or declaration list holds an error or ends at the end of input: both parsers' readings of each unit, its prefix re-read included, are equal, and the RD error stands at clang's place")]
def test_lr_old_style_prefix_rows(t : T?) {
    for (row in KR_PREFIX_ROWS) {
        let rd = reading_of(row._0, false)
        t |> equal(reading_of(row._0, true), rd, row._1)
        t |> success(starts_with(rd, "error: t.c:{row._2}\n"), "{row._1}: {slice(rd, 0, 200)}")
    }
}

// units read whole with their prefix re-read, both parsers' readings equal and the RD error at clang's place (clang's
// text in the label): a file-scope asm with no `(` after its keyword, a missing token after a token a line splice
// runs through, the end of input after a file's last line splice, `\r\n` or blank line, and a run of string literals in
// an expression followed by a token its place does not take - in each place a string literal stands, the end of input
// and a splice inside the literal included -, a redefinition another declaration follows, after which both parsers'
// cursors stand at the end, and a token refused after a parameter declarator whose suffix holds a type name, which
// leaves the parameter's own specifiers deciding its implicit int, a `(` or `[` a declaration's initializer leaves to a
// missing `;`, and a postfix operator after `sizeof`, `_Alignof` or `__alignof__` of a parenthesised type name - first on
// its line, after a splice or a comment spanning lines too -, a bad byte right after a named declarator's group `(`, and
// a prefix that ends right after a type name's or a parameter's undecided `(`, which both parsers re-read as an empty group
let private CLANG_READING_ROWS = fixed_array(
    ("int x = \\\n", "RF31-L2-a clang 1:10: expected expression", "1:10: expected expression"),
    ("int x = 1 + \\\n", "RF31-L2-b clang 1:14: expected expression", "1:14: expected expression"),
    ("int x = 1 + \\\n\\\n", "RF31-L2-c clang 2:2: expected expression", "2:2: expected expression"),
    ("int x = 1 + \\\n\n", "RF31-L2-d clang 2:1: expected expression", "2:1: expected expression"),
    ("int x = 1 + /* c \\\n*/", "RF31-L2-e clang 2:3: expected expression", "2:3: expected expression"),
    ("int x = 1 + // c \\\n", "RF31-L2-f clang 1:19: expected expression", "1:19: expected expression"),
    ("int x = 1 + \\\r\n", "RF31-L2-g clang 1:14: expected expression", "1:14: expected expression"),
    ("int x = 1 +\n", "RF31-L2-h clang 1:12: expected expression", "1:12: expected expression"),
    ("int x = 1 +", "RF31-L2-i clang 1:12: expected expression", "1:12: expected expression"),
    ("int x = 1 + \\", "RF31-L2-j clang 1:13: expected expression", "1:13: expected expression"),
    ("int x = 1 + \\\n\\\n\\\n", "RF31-L2-k clang 3:2: expected expression", "3:2: expected expression"),
    ("int x = 1 +\r\n", "RF31-L2-l clang 1:12: expected expression", "1:12: expected expression"),
    ("int x = 1 + \\ \n", "RF31-L2-m clang 1:15: expected expression", "1:15: expected expression"),
    ("int x = 1 +\n\\\n", "RF31-L2-n clang 2:2: expected expression", "2:2: expected expression"),
    ("int x = 1 + \\\n\\\n\n", "RF31-L2-o clang 3:1: expected expression", "3:1: expected expression"),
    ("int x = 1\\\n2 int y;\n", "RF31-L1-a clang 2:2: expected ';' after top level declarator", "2:2: expected ';' after top level declarator"),
    ("void f(void) \{ int a; a = 1\\\n2 \}\n", "RF31-L1-b clang 2:2: expected ';' after expression", "2:2: expected ';' after expression"),
    ("int ab\\\nc int y;\n", "RF31-L1-c clang 2:2: expected ';' after top level declarator", "2:2: expected ';' after top level declarator"),
    ("int ab\\\n\\\nc int y;\n", "RF31-L1-d clang 3:2: expected ';' after top level declarator", "3:2: expected ';' after top level declarator"),
    ("int x = 1\\\r\n2 int y;\n", "RF31-L1-e clang 2:2: expected ';' after top level declarator", "2:2: expected ';' after top level declarator"),
    ("int x = 1 \\\n int y;\n", "RF31-L1-g clang 1:10: expected ';' after top level declarator", "1:10: expected ';' after top level declarator"),
    ("asm \"nop\";\n", "RF31-M2-a clang 1:5: expected '(' after 'asm'", "1:5: expected '(' after 'asm'"),
    ("__asm__ \"nop\";\n", "RF31-M2-b clang 1:9: expected '(' after 'asm'", "1:9: expected '(' after 'asm'"),
    ("int x; asm \"nop\";\n", "RF31-M2-c clang 1:12: expected '(' after 'asm'", "1:12: expected '(' after 'asm'"),
    ("asm volatile \"nop\";\n", "RF31-M2-d clang 1:5: meaningless 'volatile' on asm outside function", "1:5: meaningless 'volatile' on asm outside function"),
    ("char *x = \"a\" y;\n", "RF32-s01 clang 1:14: expected ';' after top level declarator", "1:14: expected ';' after top level declarator"),
    ("char *x = \"a\"\n", "RF32-s02 clang 1:14: expected ';' after top level declarator", "1:14: expected ';' after top level declarator"),
    ("char *x = \"a\" @;\n", "RF32-s03 clang 1:14: expected ';' after top level declarator", "1:14: expected ';' after top level declarator"),
    ("char *x = \"a\" \"b\" y;\n", "RF32-s04 clang 1:18: expected ';' after top level declarator", "1:18: expected ';' after top level declarator"),
    ("char *x = \"a\\\nb\" int y;\n", "RF32-s05 clang 2:3: expected ';' after top level declarator", "2:3: expected ';' after top level declarator"),
    ("char *x = \"a\\\nb\"\n", "RF32-s06 clang 2:3: expected ';' after top level declarator", "2:3: expected ';' after top level declarator"),
    ("void f(void) \{ \"ab\" int; \}\n", "RF32-s07 clang 1:20: expected ';' after expression", "1:20: expected ';' after expression"),
    ("void f(void) \{ \"ab\" @ \}\n", "RF32-s08 clang 1:20: expected ';' after expression", "1:20: expected ';' after expression"),
    ("void f(void) \{ \"ab\" \}\n", "RF32-s09 clang 1:20: expected ';' after expression", "1:20: expected ';' after expression"),
    ("void f(void) \{ \"ab\"", "RF32-s10 clang 1:20: expected ';' after expression", "1:20: expected ';' after expression"),
    ("int a[] = \{ \"a\" int \};\n", "RF32-s11 clang 1:17: expected '\}'", "1:17: expected '\}'"),
    ("int a[] = \{ \"a\" ; \};\n", "RF32-s12 clang 1:17: unexpected ';' before '\}'", "1:17: unexpected ';' before '\}'"),
    ("char a[2][\"ab\" x];\n", "RF32-s13 clang 1:16: expected ']'", "1:16: expected ']'"),
    ("int x = 1 ? \"a\" 2;\n", "RF32-s14 clang 1:17: expected ':'", "1:17: expected ':'"),
    ("int x = (\"a\" 2);\n", "RF32-s15 clang 1:14: expected ')'", "1:14: expected ')'"),
    ("int x = sizeof \"a\" int y;\n", "RF32-s16 clang 1:19: expected ';' after top level declarator", "1:19: expected ';' after top level declarator"),
    ("int x = sizeof(\"a\" int);\n", "RF32-s17 clang 1:20: expected ')'", "1:20: expected ')'"),
    ("int g(const char *); int x = g(\"a\" 1);\n", "RF32-s18 clang 1:36: expected ')'", "1:36: expected ')'"),
    ("void f(void) \{ if (\"a\" x) ; \}\n", "RF32-s19 clang 1:24: expected ')'", "1:24: expected ')'"),
    ("void f(void) \{ for (;\"a\" x;) ; \}\n", "RF32-s20 clang 1:26: expected ';' in 'for' statement specifier", "1:26: expected ';' in 'for' statement specifier"),
    ("int f(void) \{ return sizeof \"a\" x; \}\n", "RF32-s21 clang 1:32: expected ';' after return statement", "1:32: expected ';' after return statement"),
    ("int f(int a, int a); int y;\n", "RF32-r01 clang 1:18: redefinition of parameter 'a'", "1:18: redefinition of parameter 'a'"),
    ("typedef int T; int f(int T, int T); T y;\n", "RF32-r02 clang 1:33: redefinition of parameter 'T'", "1:33: redefinition of parameter 'T'"),
    ("int f(a, a); int y;\n", "RF32-r03 clang 1:10: redefinition of parameter 'a'", "1:10: redefinition of parameter 'a'"),
    ("typedef int a; int a; int y;\n", "RF32-r04 clang 1:20: redefinition of 'a' as different kind of symbol", "1:20: redefinition of 'a' as different kind of symbol"),
    ("int a; typedef int a; int y;\n", "RF32-r05 clang 1:20: redefinition of 'a' as different kind of symbol", "1:20: redefinition of 'a' as different kind of symbol"),
    ("enum \{ A, A \}; int y;\n", "RF32-r06 clang 1:11: redefinition of enumerator 'A'", "1:11: redefinition of enumerator 'A'"),
    ("int f(int a[sizeof(int ())] @);\n", "RF32-p01 clang 1:29: expected ')'", "1:29: expected ')'"),
    ("int f(int (*a)[sizeof(int)] @);\n", "RF32-p02 clang 1:29: expected ')'", "1:29: expected ')'"),
    ("int f(int (*a)[sizeof(int (*)())] @);\n", "RF32-p03 clang 1:35: expected ')'", "1:35: expected ')'"),
    ("int f(int (*a)[sizeof(int ())] @);\n", "RF32-p04 clang 1:32: expected ')'", "1:32: expected ')'"),
    ("int f(int (a)[sizeof(int ())] @);\n", "RF32-p05 clang 1:31: expected ')'", "1:31: expected ')'"),
    ("int f(int *a[sizeof(int ())] @);\n", "RF32-p06 clang 1:30: expected ')'", "1:30: expected ')'"),
    ("int f(int (*a)(int ()) @);\n", "RF32-p07 clang 1:24: expected ')'", "1:24: expected ')'"),
    ("int f(int (*a)[sizeof(int (void))] @);\n", "RF32-p08 clang 1:36: expected ')'", "1:36: expected ')'"),
    ("int f(int (*a)[_Alignof(int ())] @);\n", "RF32-p09 clang 1:34: expected ')'", "1:34: expected ')'"),
    ("int f(int a[sizeof(int)] @);\n", "RF32-p10 clang 1:26: expected ')'", "1:26: expected ')'"),
    ("int f(int a[sizeof(int)] x);\n", "RF32-p11 clang 1:26: expected ')'", "1:26: expected ')'"),
    ("int f(int a[(int)1] @);\n", "RF32-p12 clang 1:21: expected ')'", "1:21: expected ')'"),
    ("int f(int a(char) @);\n", "RF32-p13 clang 1:19: expected ')'", "1:19: expected ')'"),
    ("int f(int a[sizeof(struct \{ int x; \})] @);\n", "RF32-p14 clang 1:40: expected ')'", "1:40: expected ')'"),
    ("int f(int a[sizeof(int)] __attribute__((unused)) @);\n", "RF32-p15 clang 1:50: expected ')'", "1:50: expected ')'"),
    ("int f(int a[sizeof(int)] int);\n", "RF32-p16 clang 1:26: expected ')'", "1:26: expected ')'"),
    ("void g(void) \{ int f(int (*a)[sizeof(int)] @); \}\n", "RF32-p17 clang 1:44: expected ')'", "1:44: expected ')'"),
    ("struct S \{ int (*f)(int (*a)[sizeof(int)] @); \};\n", "RF32-p18 clang 1:43: expected ')'", "1:43: expected ')'"),
    ("int f(int a[sizeof(int)]\n", "RF32-p19 clang 1:25: expected ')'", "1:25: expected ')'"),
    ("int f(const a[sizeof(int)] @);\n", "RF32-p20 clang 1:13: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int", "1:13: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int"),
    ("int f(int a[sizeof(int)], const b[sizeof(int)] @);\n", "RF32-p21 clang 1:33: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int", "1:33: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int"),
    ("int x = \{1\} [2];\n", "RF32-v01 clang 1:12: expected ';' after top level declarator", "1:12: expected ';' after top level declarator"),
    ("int x = \{1\} (2);\n", "RF32-v02 clang 1:12: expected ';' after top level declarator", "1:12: expected ';' after top level declarator"),
    ("int x = \{1\}\n[2];\n", "RF32-v03 clang 1:12: expected ';' after top level declarator", "1:12: expected ';' after top level declarator"),
    ("struct S \{ int a; \} s = \{1\} [2];\n", "RF32-v04 clang 1:28: expected ';' after top level declarator", "1:28: expected ';' after top level declarator"),
    ("int x = sizeof(int)\n[1];\n", "RF32-v05 clang 1:20: expected ';' after top level declarator", "1:20: expected ';' after top level declarator"),
    ("int x = sizeof(int)\n(1);\n", "RF32-v06 clang 1:20: expected ';' after top level declarator", "1:20: expected ';' after top level declarator"),
    ("int x = 1, y = \{2\} [3];\n", "RF32-v07 clang 1:19: expected ';' after top level declarator", "1:19: expected ';' after top level declarator"),
    ("int x[2] = \{1\} [1];\n", "RF32-v08 clang 1:15: expected ';' after top level declarator", "1:15: expected ';' after top level declarator"),
    ("int x = _Alignof(int)\n[1];\n", "RF32-v09 clang 1:22: expected ';' after top level declarator", "1:22: expected ';' after top level declarator"),
    ("int x = sizeof(int)[1];\n", "RF32-q01 clang 1:20: expression cannot be followed by a postfix '[' operator; add parentheses", "1:20: expression cannot be followed by a postfix '[' operator; add parentheses"),
    ("int x = sizeof (int) [1];\n", "RF32-q02 clang 1:22: expression cannot be followed by a postfix '[' operator; add parentheses", "1:22: expression cannot be followed by a postfix '[' operator; add parentheses"),
    ("int x = sizeof(int)++;\n", "RF32-q03 clang 1:20: expression cannot be followed by a postfix '++' operator; add parentheses", "1:20: expression cannot be followed by a postfix '++' operator; add parentheses"),
    ("int x = sizeof(int)--;\n", "RF32-q04 clang 1:20: expression cannot be followed by a postfix '--' operator; add parentheses", "1:20: expression cannot be followed by a postfix '--' operator; add parentheses"),
    ("int x = sizeof(int).x;\n", "RF32-q05 clang 1:20: expression cannot be followed by a postfix '.' operator; add parentheses", "1:20: expression cannot be followed by a postfix '.' operator; add parentheses"),
    ("int x = sizeof(int)->x;\n", "RF32-q06 clang 1:20: expression cannot be followed by a postfix '->' operator; add parentheses", "1:20: expression cannot be followed by a postfix '->' operator; add parentheses"),
    ("int x = sizeof(int)(1);\n", "RF32-q07 clang 1:20: expression cannot be followed by a postfix '(' operator; add parentheses", "1:20: expression cannot be followed by a postfix '(' operator; add parentheses"),
    ("int x = _Alignof(int)[1];\n", "RF32-q08 clang 1:22: expression cannot be followed by a postfix '[' operator; add parentheses", "1:22: expression cannot be followed by a postfix '[' operator; add parentheses"),
    ("int x = __alignof__(int)[1];\n", "RF32-q09 clang 1:25: expression cannot be followed by a postfix '[' operator; add parentheses", "1:25: expression cannot be followed by a postfix '[' operator; add parentheses"),
    ("int x = sizeof(int)\n[1];\n", "RF32-q10 clang 1:20: expected ';' after top level declarator", "1:20: expected ';' after top level declarator"),
    ("int x = sizeof(int)\n.x;\n", "RF32-q11 clang 2:1: expression cannot be followed by a postfix '.' operator; add parentheses", "2:1: expression cannot be followed by a postfix '.' operator; add parentheses"),
    ("int x = sizeof(int)\\\n[1];\n", "RF32-q12 clang 1:20: expression cannot be followed by a postfix '[' operator; add parentheses", "1:20: expression cannot be followed by a postfix '[' operator; add parentheses"),
    ("void f(void) \{ int y = sizeof(int)[1]; \}\n", "RF32-q13 clang 1:35: expression cannot be followed by a postfix '[' operator; add parentheses", "1:35: expression cannot be followed by a postfix '[' operator; add parentheses"),
    ("void f(void) \{ sizeof(int)++; \}\n", "RF32-q14 clang 1:27: expression cannot be followed by a postfix '++' operator; add parentheses", "1:27: expression cannot be followed by a postfix '++' operator; add parentheses"),
    ("int x = sizeof sizeof(int)[1];\n", "RF32-q15 clang 1:27: expression cannot be followed by a postfix '[' operator; add parentheses", "1:27: expression cannot be followed by a postfix '[' operator; add parentheses"),
    ("typedef int T; int x = sizeof(T)[1];\n", "RF32-q16 clang 1:33: expression cannot be followed by a postfix '[' operator; add parentheses", "1:33: expression cannot be followed by a postfix '[' operator; add parentheses"),
    ("int x = 1 + sizeof(int)[1];\n", "RF32-q17 clang 1:24: expression cannot be followed by a postfix '[' operator; add parentheses", "1:24: expression cannot be followed by a postfix '[' operator; add parentheses"),
    ("int a[sizeof(int)[1]];\n", "RF32-q18 clang 1:18: expression cannot be followed by a postfix '[' operator; add parentheses", "1:18: expression cannot be followed by a postfix '[' operator; add parentheses"),
    ("_Static_assert(sizeof(int)[1], \"m\");\n", "RF32-q19 clang 1:27: expression cannot be followed by a postfix '[' operator; add parentheses", "1:27: expression cannot be followed by a postfix '[' operator; add parentheses"),
    ("int x = sizeof(int)\n(1);\n", "RF32-q20 clang 1:20: expected ';' after top level declarator", "1:20: expected ';' after top level declarator"),
    ("int x = sizeof(int)\n++;\n", "RF32-q21 clang 1:20: expected ';' after top level declarator", "1:20: expected ';' after top level declarator"),
    ("int x = sizeof(int)\n->x;\n", "RF32-q22 clang 2:1: expression cannot be followed by a postfix '->' operator; add parentheses", "2:1: expression cannot be followed by a postfix '->' operator; add parentheses"),
    ("int x = sizeof(int) [1\n", "RF32-q23 clang 1:21: expression cannot be followed by a postfix '[' operator; add parentheses", "1:21: expression cannot be followed by a postfix '[' operator; add parentheses"),
    ("void f(void) \{ return sizeof(int)[0]; \}\n", "RF32-q24 clang 1:34: expression cannot be followed by a postfix '[' operator; add parentheses", "1:34: expression cannot be followed by a postfix '[' operator; add parentheses"),
    ("int x = __alignof(int).x;\n", "RF32-q25 clang 1:23: expression cannot be followed by a postfix '.' operator; add parentheses", "1:23: expression cannot be followed by a postfix '.' operator; add parentheses"),
    ("int x = sizeof(int) /**/ [1];\n", "RF32-q26 clang 1:26: expression cannot be followed by a postfix '[' operator; add parentheses", "1:26: expression cannot be followed by a postfix '[' operator; add parentheses"),
    ("int x = sizeof(int)/*\n*/[1];\n", "RF32-q27 clang 2:3: expression cannot be followed by a postfix '[' operator; add parentheses", "2:3: expression cannot be followed by a postfix '[' operator; add parentheses"),
    ("int (@);\n", "RF32-g01 clang 1:6: expected identifier or '('", "1:6: expected identifier or '('"),
    ("int (*(@));\n", "RF32-g02 clang 1:8: expected identifier or '('", "1:8: expected identifier or '('"),
    ("int ((@));\n", "RF32-g03 clang 1:7: expected identifier or '('", "1:7: expected identifier or '('"),
    ("int ( @\n", "RF32-g04 clang 1:7: expected identifier or '('", "1:7: expected identifier or '('"),
    ("void f(void) \{ int (@); \}\n", "RF32-g05 clang 1:21: expected identifier or '('", "1:21: expected identifier or '('"),
    ("typedef int (@);\n", "RF32-g06 clang 1:14: expected identifier or '('", "1:14: expected identifier or '('"),
    ("int a, (@);\n", "RF32-g07 clang 1:9: expected identifier or '('", "1:9: expected identifier or '('"),
    ("void f(int (@));\n", "RF32-o01 clang 1:13: expected ')'", "1:13: expected ')'"),
    ("void f(int (+));\n", "RF32-o02 clang 1:13: expected ')'", "1:13: expected ')'"),
    ("void f(int ((@)));\n", "RF32-o03 clang 1:14: expected ')'", "1:14: expected ')'"),
    ("void f(int (__attribute__((unused)) @));\n", "RF32-o04 clang 1:37: expected ')'", "1:37: expected ')'"),
    ("int x = sizeof(int (@));\n", "RF32-o05 clang 1:21: expected ')'", "1:21: expected ')'"),
    ("int n = sizeof(int (__attribute__((unused)) @));\n", "RF32-o06 clang 1:45: expected ')'", "1:45: expected ')'"),
    ("struct S \{ void (*f)(int (@)); \} s;\n", "RF32-o07 clang 1:27: expected ')'", "1:27: expected ')'"),
    ("void f(int (\n", "RF32-o08 clang 1:13: expected ')'", "1:13: expected ')'"),
    ("void f(int ((\n", "RF32-o09 clang 1:14: expected ')'", "1:14: expected ')'"),
    ("int x = sizeof(int (\n", "RF32-o10 clang 1:21: expected ')'", "1:21: expected ')'"),
    ("void f(int ((*\n", "RF32-o11 clang 1:15: expected ')'", "1:15: expected ')'"),
    ("void f(int (((\n", "RF32-o12 clang 1:15: expected ')'", "1:15: expected ')'"),
    ("int x = sizeof(int ((\n", "RF32-o13 clang 1:22: expected ')'", "1:22: expected ')'"),
    ("void f(int (__attribute__((x))\n", "RF32-o14 clang 1:31: expected ')'", "1:31: expected ')'"),
    ("int x = sizeof(int (__attribute__((x))\n", "RF32-o15 clang 1:39: expected ')'", "1:39: expected ')'"),
    ("void f(int ((__attribute__((x))\n", "RF32-o16 clang 1:32: expected ')'", "1:32: expected ')'"),
    ("void f(int a, int (\n", "RF32-o17 clang 1:20: expected ')'", "1:20: expected ')'"),
    ("void f(int (*)(int (\n", "RF32-o18 clang 1:21: expected ')'", "1:21: expected ')'"),
    ("void f(int\n", "RF32-o19 clang 1:11: expected ')'", "1:11: expected ')'"),
    ("int x = (int (\n", "RF32-o20 clang 1:15: expected ')'", "1:15: expected ')'"),
    ("int x = (int (*)(int (\n", "RF32-o21 clang 1:23: expected ')'", "1:23: expected ')'"),
    ("static inline fu (unsigned short data) \{ return data; \}\n", "PAB-01 clang 1:15: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int", "1:15: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int"),
    ("int a[2];\n__attribute__ ((noinline)) t(int i) \{ return i; \}\n", "PAB-02 clang 2:28: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int", "2:28: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int"),
    ("_Noreturn f(int x) \{ return x; \}\n", "PAB-03 clang 1:11: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int", "1:11: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int"),
    ("static f(int x) \{ return x; \}\n", "PAB-04 clang 1:8: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int", "1:8: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int"),
    ("inline f(int x) \{ return x; \}\n", "PAB-05 clang 1:8: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int", "1:8: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int"),
    ("extern f(int x) \{ return x; \}\n", "PAB-06 clang 1:8: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int", "1:8: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int"),
    ("__attribute__((noinline)) f(int x) \{ return x; \}\n", "PAB-07 clang 1:27: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int", "1:27: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int"),
    ("const f(int x) \{ return x; \}\n", "PAB-08 clang 1:7: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int", "1:7: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int"),
    ("int y;\n__extension__ static f(int x) \{ return x; \}\n", "PAB-09 clang 2:22: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int", "2:22: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int"),
    ("static f();\n", "PAB-10 clang 1:8: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int", "1:8: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int"),
    ("int y;\nstatic f(int x);\n", "PAB-11 clang 2:8: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int", "2:8: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int"),
    ("typedef int T;\nstatic f(T x) \{ return x; \}\n", "PAB-12 clang 2:8: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int", "2:8: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int"),
    ("static (f)(int x) \{ return x; \}\n", "PAB-13 clang 1:9: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int", "1:9: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int"),
    ("static *f(int x) \{ return 0; \}\n", "PAB-14 clang 1:9: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int", "1:9: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int"),
    ("static f(int x) __attribute__((noinline)) \{ return x; \}\n", "PAB-15 clang 1:8: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int", "1:8: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int"),
    ("static f(int x) __asm__(\"g\") \{ return x; \}\n", "PAB-16 clang 1:8: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int", "1:8: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int"),
    ("static f(int x)\n", "PAB-17 clang 1:16: expected function body after function declarator", "1:16: expected function body after function declarator"),
    ("int y;\nstatic f(int x) \{\n", "PAB-18 clang 2:8: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int", "2:8: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int"),
    ("struct S \{ int a; \};\nstatic f(int x) \{ return x; \}\n", "PAB-19 clang 2:8: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int", "2:8: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int"),
    ("static f(a) int a; \{ return a; \}\n", "PAB-20 clang 1:8: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int", "1:8: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int"),
    ("void g(void) \{ int y; static f(int x); \}\n", "PAB-21 clang 1:30: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int", "1:30: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int"),
    ("static *p;\n", "PAB-22 clang 1:9: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int", "1:9: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int"))

// a header `h.h` the unit includes, read through the preprocessor: a missing token after a token of the header a line
// splice runs through - its place past the splice, read from the closed header's splice table
let private CLANG_HEADER_ROWS = fixed_array(
    ("#include \"h.h\"\nint z;\n", "int x = 1\\\n2 int y;\n", "RF31-L1-h1 clang ./h.h:2:2: expected ';' after top level declarator", "./h.h:2:2: expected ';' after top level declarator"),
    ("#include \"h.h\"\n", "int ab\\\nc int y;\n", "RF31-L1-h2 clang ./h.h:2:2: expected ';' after top level declarator", "./h.h:2:2: expected ';' after top level declarator"))

[test(description = "units with clang's error in the row read whole with their prefix re-read - a file-scope asm with no `(`, a missing token after a token a line splice runs through, in the unit and in a header it includes, the end of input after a file's last line splice or `\r\n`, a run of string literals in an expression before a token its place does not take, a redefinition another declaration follows, a token refused after a parameter declarator whose suffix holds a type name, a `(` or `[` after a declaration's initializer, a postfix operator after `sizeof` of a type name, a bad byte after a named declarator's group `(`, a prefix ending right after an undecided `(`, a file-scope declaration with no type specifier whose first declarator is a function declarator - each storage class, `inline`, `_Noreturn`, a qualifier, attributes, `__extension__`, a pointer or parentheses before its name, attributes or an asm label after it, before a body, a `;` or the end of input - whose prefix re-reads the head as a declaration, and its old-style, block-scope and object neighbours: both parsers' readings equal and the RD error stands at clang's place")]
def test_lr_clang_reading_rows(t : T?) {
    for (row in CLANG_READING_ROWS) {
        let rd = reading_of(row._0, false)
        t |> equal(reading_of(row._0, true), rd, row._1)
        t |> success(starts_with(rd, "error: t.c:{row._2}\n"), "{row._1}: {slice(rd, 0, 200)}")
    }
    for (row in CLANG_HEADER_ROWS) {
        let rd = header_unit(row._0, row._1, false)
        t |> equal(header_unit(row._0, row._1, true), rd, row._2)
        t |> success(starts_with(rd, "error: {row._3}\n"), "{row._2}: {slice(rd, 0, 200)}")
    }
}

// the unit `main.c` holding `text`, with `h.h` holding `header`, read through the preprocessor
def private header_unit(text, header : string; lr : bool) : string {
    var mem = new PpMemoryProvider()
    mem->add("main.c", text)
    mem->add("h.h", header)
    var p : CLrParser
    c_parser_open_source(p.lexer.cp, mem, "main.c", array<string>(), array<string>())
    return unit_dump(p, lr)
}

// units the end of input cuts right after a seam token - `(`, `{`, `[`, `,`, `=`, `:`, `?`, a type keyword, a
// typedef name, a label, `case`, `default`, an attribute, `typeof(`, `_Alignas(`, `;` - in a for statement
// with a statement expression, a record and an enum, an old-style definition, an asm goto, pointer attributes
let private TRUNCATED_ROWS = fixed_array(
    "int f(a,\n", "void g(void) \{ switch (1) \{ case 1: default: ; \} asm volatile goto (\"\" ::::\n", "int * __attribute__((unused))\n",
    "typedef int T; void f(\n",
    "typedef int T; void f(int n) \{ for (\n",
    "typedef int T; void f(int n) \{ for (int i = 0; i < n; i++) \{ int a[3] = \{ [1] = (\n",
    "typedef int T; void f(int n) \{ for (int i = 0; i < n; i++) \{ int a[3] = \{ [1] = (\{ L: 2; \}), 3 \}; n = n ? a[i] : (\n",
    "typedef int T; void f(int n) \{\n",
    "typedef int T; void f(int n) \{ for (int i = 0; i < n; i++) \{\n",
    "typedef int T; void f(int n) \{ for (int i = 0; i < n; i++) \{ int a[3] = \{\n",
    "typedef int T; void f(int n) \{ for (int i = 0; i < n; i++) \{ int a[3] = \{ [1] = (\{\n",
    "typedef int T; void f(int n) \{ for (int i = 0; i < n; i++) \{ int a[\n",
    "typedef int T; void f(int n) \{ for (int i = 0; i < n; i++) \{ int a[3] = \{ [\n",
    "typedef int T; void f(int n) \{ for (int i = 0; i < n; i++) \{ int a[3] = \{ [1] = (\{ L: 2; \}), 3 \}; n = n ? a[\n",
    "typedef int T; void f(int n) \{ for (int i = 0; i < n; i++) \{ int a[3] = \{ [1] = (\{ L: 2; \}),\n",
    "typedef int T; void f(int n) \{ for (int i = 0; i < n; i++) \{ int a[3] =\n",
    "typedef int T; void f(int n) \{ for (int i = 0; i < n; i++) \{ int a[3] = \{ [1] =\n",
    "typedef int T; void f(int n) \{ for (int i = 0; i < n; i++) \{ int a[3] = \{ [1] = (\{ L: 2; \}), 3 \}; n =\n",
    "typedef int T; void f(int n) \{ for (int i = 0; i < n; i++) \{ int a[3] = \{ [1] = (\{ L:\n",
    "typedef int T; void f(int n) \{ for (int i = 0; i < n; i++) \{ int a[3] = \{ [1] = (\{ L: 2; \}), 3 \}; n = n ? a[i] :\n",
    "typedef int T; void f(int n) \{ for (int i = 0; i < n; i++) \{ int a[3] = \{ [1] = (\{ L: 2; \}), 3 \}; n = n ?\n",
    "typedef int\n",
    "typedef int T; void f(int\n",
    "typedef int T; void f(int n) \{ for (int i = 0; i < n; i++) \{ int\n",
    "typedef int T; void f(int n) \{ for (int i = 0; i < n; i++) \{ int a[3] = \{ [1] = (\{ L: 2; \}), 3 \}; n = n ? a[i] : (T\n",
    "typedef int T;\n",
    "typedef int T; void f(int n) \{ for (int i = 0;\n",
    "typedef int T; void f(int n) \{ for (int i = 0; i < n;\n",
    "typedef int T; void f(int n) \{ for (int i = 0; i < n; i++) \{ int a[3] = \{ [1] = (\{ L: 2;\n",
    "typedef int T; void f(int n) \{ for (int i = 0; i < n; i++) \{ int a[3] = \{ [1] = (\{ L: 2; \}), 3 \};\n",
    "typedef int T; void f(int n) \{ for (int i = 0; i < n; i++) \{ int a[3] = \{ [1] = (\{ L: 2; \}), 3 \}; n = n ? a[i] : (T)n;\n",
    "struct S \{ int a : 3; union \{ int b; \}; \} s = \{ .a = 1 \}; enum E \{ A = sizeof(\n",
    "struct S \{\n",
    "struct S \{ int a : 3; union \{\n",
    "struct S \{ int a : 3; union \{ int b; \}; \} s = \{\n",
    "struct S \{ int a : 3; union \{ int b; \}; \} s = \{ .a = 1 \}; enum E \{\n",
    "struct S \{ int a : 3; union \{ int b; \}; \} s = \{ .a = 1 \}; enum E \{ A = sizeof(int),\n",
    "struct S \{ int a : 3; union \{ int b; \}; \} s = \{ .a = 1 \}; enum E \{ A = sizeof(int), B,\n",
    "struct S \{ int a : 3; union \{ int b; \}; \} s =\n",
    "struct S \{ int a : 3; union \{ int b; \}; \} s = \{ .a =\n",
    "struct S \{ int a : 3; union \{ int b; \}; \} s = \{ .a = 1 \}; enum E \{ A =\n",
    "struct S \{ int a :\n",
    "struct S \{ int\n",
    "struct S \{ int a : 3; union \{ int\n",
    "struct S \{ int a : 3; union \{ int b; \}; \} s = \{ .a = 1 \}; enum E \{ A = sizeof(int\n",
    "struct S \{ int a : 3;\n",
    "struct S \{ int a : 3; union \{ int b;\n",
    "struct S \{ int a : 3; union \{ int b; \};\n",
    "struct S \{ int a : 3; union \{ int b; \}; \} s = \{ .a = 1 \};\n",
    "struct S \{ int a : 3; union \{ int b; \}; \} s = \{ .a = 1 \}; enum E \{ A = sizeof(int), B, \};\n",
    "int f(\n",
    "int f(a, b) int a; char *b; \{\n",
    "int f(a, b) int a; char *b; \{ lab:\n",
    "int\n",
    "int f(a, b) int\n",
    "int f(a, b) int a;\n",
    "int f(a, b) int a; char *b;\n",
    "int f(a, b) int a; char *b; \{ lab: return a;\n",
    "void g(\n",
    "void g(void) \{ switch (\n",
    "void g(void) \{ switch (1) \{ case 1: default: ; \} asm volatile goto (\n",
    "void g(void) \{\n",
    "void g(void) \{ switch (1) \{\n",
    "void g(void) \{ switch (1) \{ case 1:\n",
    "void g(void) \{ switch (1) \{ case 1: default:\n",
    "void g(void) \{ switch (1) \{ case 1: default: ; \} asm volatile goto (\"\" :\n",
    "void g(void) \{ switch (1) \{ case 1: default: ; \} asm volatile goto (\"\" ::\n",
    "void g(void) \{ switch (1) \{ case 1: default: ; \} asm volatile goto (\"\" :::\n",
    "void g(void) \{ switch (1) \{ case 1: default: ; \} asm volatile goto (\"\" :::: x); x:\n",
    "void g(void) \{ switch (1) \{ case 1: default: ;\n",
    "void g(void) \{ switch (1) \{ case 1: default: ; \} asm volatile goto (\"\" :::: x);\n",
    "void g(void) \{ switch (1) \{ case 1: default: ; \} asm volatile goto (\"\" :::: x); x: ;\n",
    "int * __attribute__(\n",
    "int * __attribute__((\n",
    "int * __attribute__((unused)) p = (\n",
    "int * __attribute__((unused)) p = (int *)0, q[(\n",
    "int * __attribute__((unused)) p = (int *)0, q[(2)] = \{ 1 \}; _Alignas(8) typeof(\n",
    "int * __attribute__((unused)) p = (int *)0, q[(2)] = \{ 1 \}; _Alignas(8) typeof((\n",
    "int * __attribute__((unused)) p = (int *)0, q[(2)] = \{\n",
    "int * __attribute__((unused)) p = (int *)0, q[\n",
    "int * __attribute__((unused)) p =\n",
    "int * __attribute__((unused)) p = (int *)0, q[(2)] =\n",
    "int * __attribute__((unused)) p = (int\n",
    "int * __attribute__((unused)) p = (int *)0, q[(2)] = \{ 1 \};\n",
    "int * __attribute__((unused)) p = (int *)0, q[(2)] = \{ 1 \}; _Alignas(8) typeof((p)) r;\n")

// units across the adapter's seams, read through the preprocessor with the own headers: every `for`
// header form, statement expressions, labels, pragmas, old-style definitions, enum and record bodies,
// specifiers, abstract declarators, initializers, asm, `#embed`, a declaration across headers, pointer
// attributes
let private SEAM_SOURCES = fixed_array(
    "typedef int T;\nint g(int);\nvoid f(void) \{\n  int s = 0;\n  for (int i = 0; i < 3; i++) s += i;\n  for (struct S \{ int a; \} s2 = \{1\}; s2.a < 3; s2.a++) s += s2.a;\n  for (typeof(s) y = 0; y < 2; y++) \{ s++; \}\n  for ((void)0;;) break;\n  for (;;) \{ break; \}\n  for (__extension__ int q = 1; q; q = 0) ;\n  for (__attribute__((unused)) int z = 0; z < 1; z++) ;\n  for (int w = (\{ int t = 2; t; \}); w < (\{ int u = 3; u; \}); w += (\{ 1; \})) s++;\n  for (int a = (\{ int r = 0; for (int b = 0; b < 2; b++) r += b; r; \}); a < 1; a++) ;\n  for (T t = 0; t < 1; t++) ;\n  for (T * p = 0; p; ) ;\n  for (s = 0, s++; s < 3; s++) ;\n  for (int (*fp)(int) = g; fp; fp = 0) ;\n  for (enum E \{ E1, E2, \} e = E1; e != E2; e++) ;\n  for (_Alignas(8) int al = 0; al; ) ;\n  for (static int st = 0; st; ) ;\n\}\n",
    "typedef int T;\nint g(int);\nint a = sizeof((\{ int x = 1; x; \}));\nvoid f(int n) \{\n  int b = (\{ int x = 1; lab: x++; x; \});\n  int c[(\{ 3; \})];\n  int d = sizeof((\{ T t = 1; t; \}));\n  typeof((\{ int q = 1; q; \})) e = 0;\n  _Alignas((\{ 8; \})) int h = 0;\n  int i = (int)(\{ int z = 2; z; \});\n  int *j = (int[])\{ (\{ 1; \}), 2 \};\n  int k = (\{ int m = (\{ int o = 1; o; \}); m; \});\n  int l = (\{ switch (n) \{ case 1: (\{ 2; \}); default: ; \} 3; \});\n  int m2 = (\{ L1: ; L2: n; \});\n  int o = (\{ T T2; 1; \});\n  void h2(int p[(\{ 4; \})]);\n  int r = (\{ int s; s = 1; if (s) s = 2; else s = 3; s; \});\n  int u = (\{ ; \});\n  int v = (\{ __label__ lb; lb: 1; \});\n  int w = (\{ do n++; while (n < 2); n; \});\n\}\n",
    "typedef int T;\nvoid f(int n) \{\n  if (n) L1: n++;\n  while (n) L2: n--;\n  for (;;) L3: break;\n  switch (n) case 1: n++;\n  switch (n) \{ case 1: case 2 ... 3: default: ; \}\n  if (n) ; else L4: n++;\n  do L5: n++; while (0);\n  \{ L6: \}\n  \{ n++; L7: ; \}\n  L8: __attribute__((unused)) n++;\n  L9: __attribute__((unused));\n  T: n++;\n  L10: int x = 1;\n  L11: \{ \}\n  switch (n) \{ default: L12: case 4: ; \}\n  goto L1;\n  L13: L14: L15: ;\n\}\n",
    "#pragma pack(push, 1)\nstruct A \{\n#pragma pack(2)\n  char a;\n#pragma pack(4)\n  int b;\n#pragma pack()\n\};\n#pragma pack(pop)\n#pragma align(4)\n#pragma ms_struct on\nstruct B \{ char c; int d; \};\n#pragma ms_struct off\nvoid f(int n) \{\n#pragma pack(1)\n  int x = 0;\n  L1:\n#pragma pack(2)\n  x++;\n  for (int i = 0; i < 2; i++) \{\n#pragma pack(4)\n    x++;\n  \}\n  int y = (\{\n#pragma pack(1)\n    int z = 1; z; \});\n  \{\n    x++;\n#pragma pack(8)\n  \}\n  if (n)\n#pragma pack(1)\n    x++;\n#pragma clang loop unroll(enable)\n  for (int i = 0; i < 2; i++) x++;\n\}\nvoid g(void) \{\n#pragma STDC FP_CONTRACT ON\n  int q = 0;\n\}\nstruct C \{\n  int a;\n#pragma pack(1)\n\};\n",
    "int f(a, b) int a; char *b; \{ return a; \}\nint g(a, b) int a __attribute__((unused)); register b; \{ return b; \}\nint h(a) int a; __attribute__((noinline)); \{ return a; \}\nint k(a, b, c) int a, b; double c; \{ return a + b; \}\nint m(x) struct S \{ int q; \} *x; \{ return x->q; \}\nint n(x) int x[]; \{ return x[0]; \}\n",
    "enum E1 \{ A, B, C, \};\nenum __attribute__((packed)) E2 \{ D = 1, E __attribute__((deprecated)) = 2, F \};\nenum E3 \{ G = sizeof(enum \{ H, I \}), J = sizeof(struct \{ int a; \}) \};\nenum E4 \{ K = (int)\{ 3 \}, L = (\{ 4; \}) \};\nint x = sizeof(enum E5 \{ M, N, \});\nenum E6 \{ O = 1 ? 2 : 3, P = (char)4, Q = sizeof(int[2]) \};\n",
    "struct A \{ int a : 3, : 0, b : 4; unsigned c : 1; \};\nstruct B \{ struct \{ int x; \}; union \{ int y; float z; \}; int w; \};\nstruct C \{ _Static_assert(1, \"x\"); int a; \};\nstruct D \{ int a; int b \};\nstruct E \{ int a __attribute__((aligned(8))); char *__attribute__((unused)) p; \};\nstruct F \{ int (*fp)(int); int arr[sizeof(struct \{ char c; \})]; \};\nstruct G \{ struct H \{ int q; \} h; enum \{ K1, K2 \} k; \};\nstruct I \{ int a; ; int b; \};\n",
    "typedef int T;\nint x;\ntypeof(x) a;\ntypeof((x)) b;\ntypeof(((x))) c;\ntypeof(int (*)(int)) d;\n__typeof__(typeof(x)) e;\n_Alignas(8) int f;\n_Alignas(int) int g2;\n_Alignas((8)) int h;\n_Atomic int i;\n_Atomic(int) j;\nint * __attribute__((aligned(8))) k;\nint * const __attribute__((unused)) * volatile l;\nint (* __attribute__((unused)) m)(void);\ntypeof(T) n;\ntypeof(sizeof(int)) o;\n",
    "#include <stdarg.h>\n#include <stddef.h>\nstruct S \{ int a; int b[3]; \};\nint (*fpf(int))(int);\nint (*(*fpp)(int))(int);\nvoid f(int n, ...) \{\n  va_list ap;\n  va_start(ap, n);\n  int x = va_arg(ap, int);\n  int (*q)(int) = va_arg(ap, int (*)(int));\n  va_end(ap);\n  int y = (int)(long)(char *)0;\n  int z = sizeof(int (*)[3]);\n  int w = sizeof(int (*(*)(int))(int));\n  size_t o = offsetof(struct S, b[1]);\n  int g = _Generic(n, int : 1, int (*)(int) : 2, default : 3);\n  int t = __builtin_types_compatible_p(int (*)(void), int (*)());\n  int u = (int (*)(int))0 != 0;\n  void *v = (void *)(int (*[2])(int))\{ 0, 0 \};\n\}\n",
    "int a[10] = \{ [0 ... 3] = 1, [5] = 2, 3 \};\nstruct S \{ int x, y; struct \{ int p; \} q; \} s = \{ .x = 1, y: 2, .q.p = 3 \};\nstruct S s2 = \{ x: 1, .q = \{ p: 4 \} \};\nint b[] = \{ [1] = 1, [2 ... 4] = \{ 2 \} \};\nstruct S s3[2] = \{ [0].x = 1, [1] = \{ .y = 2 \} \};\nint c = \{ 3 \};\n",
    "__asm__(\"nop\");\nasm(\".globl x\");\nint f(int a) \{\n  int r;\n  __asm__ volatile (\"mov %1, %0\" : \"=r\"(r) : \"r\"(a) : \"memory\");\n  asm inline (\"nop\");\n  asm goto (\"jmp %l0\" : : : : out);\n  asm volatile goto (\"jmp %l0\" :::: out);\n  asm (\"\" : : \"r\"((\{ a; \})));\nout:\n  return r;\n\}\nint g asm(\"gg\") = 1;\n",
    "unsigned char a[] = \{\n#embed \"f12_data.bin\"\n\};\nunsigned char b[] = \{ 1,\n#embed \"f12_data.bin\"\n, 2 \};\nint n = sizeof((unsigned char[])\{\n#embed \"f12_data.bin\"\n\});\n",
    "#include \"f13_inc.h\"\n  int b; \};\nint x = \n#include \"f13_val.h\"\n;\nint y = 1 +\n#include \"f13_bad.h\"\n",
    "int * __attribute__((unused)) a, * __attribute__((aligned(8))) const b;\nvoid f(int * __attribute__((unused)) p, char ** __attribute__((unused)) * q);\nint (* __attribute__((noinline)) * r)(void);\ntypedef int * __attribute__((unused)) TP;\nvoid g(void) \{ int x = sizeof(int * __attribute__((unused))); int * __attribute__((unused)) y = 0; \}\n")

// a `#pragma pack` between the specifiers of a type name: in `sizeof`, a cast, `typeof`, `_Generic`,
// `_Alignof`, `va_arg`, a compound literal, parameters and `__builtin_types_compatible_p`
let private PACK_ROWS = fixed_array(
    "int c = sizeof(const\n#pragma pack(4)\nint);\n",
    "long d = (unsigned\n#pragma pack()\nlong)3;\n",
    "void f(void) \{ int a = (int)sizeof(unsigned\n#pragma pack(1)\nint); \}\n",
    "int x;\ntypeof(const\n#pragma pack(1)\nint) y;\n",
    "void f(int n) \{ int (*p)[2] = (int (*)[2])0; unsigned long z = (unsigned\n#pragma pack(1)\nlong)n; \}\n",
    "int g = _Generic(1, const\n#pragma pack(1)\nint: 1, default: 2);\n",
    "int a = _Alignof(const\n#pragma pack(2)\nint);\n",
    "void f(int n, ...) \{ __builtin_va_list ap; __builtin_va_start(ap, n); unsigned v = __builtin_va_arg(ap, unsigned\n#pragma pack(1)\nint); __builtin_va_end(ap); \}\n",
    "int *c = (const\n#pragma pack(1)\nint[])\{ 1, 2 \};\n",
    "void h(const\n#pragma pack(1)\nint);\nvoid k(int (*)(unsigned\n#pragma pack()\nlong));\n",
    "int z = __builtin_types_compatible_p(unsigned\n#pragma pack(1)\nint, unsigned);\n")

// units whose error stands in a file other than the unit's first token's: an identifier list in a
// header refused, an error in a header after a record opened in another, a cut in a header
let private CROSS_FILE_ROWS = fixed_array(
    "#include \"idl.h\"\n)\n",
    "#include \"idp.h\"\n)\n",
    "#include \"idl.h\"\n;\n",
    "#include \"m_open.h\"\n  int b;\n#include \"m_bad.h\"\n\};\n",
    "#include \"m_open.h\"\n  int b @\n\};\n",
    "int y =\n#include \"m_cut.h\"\n",
    "#include \"m_cut.h\"\n2;\nint z = @;\n",
    "#include \"m_bad.h\"\n",
    "#include \"m_open.h\"\n")

// units the end of input cuts right after an array declarator's `[` or a prefix operator
let private UNARY_CUTS = fixed_array(
    "void f(int n) \{ int a[",
    "int x = -",
    "int x = !",
    "int x = ~",
    "int x = * &",
    "void f(int *p) \{ *",
    "void f(int n) \{ n = ++",
    "void f(int n) \{ int b[n][",
    "int x = (int)-")

// the files the seam, pack and cross-file units include
let private SEAM_HEADERS = fixed_array(
    ("f13_bad.h", "int int\n"),
    ("f13_inc.h", "struct Hdr \{ int a;\n"),
    ("f13_val.h", "42\n"),
    ("f12_data.bin", "ABC"),
    ("idl.h", "int x, f(a)\n"),
    ("idp.h", "int (*g)(b)\n"),
    ("m_bad.h", "int a b;\n"),
    ("m_cut.h", "int q = 1 +\n"),
    ("m_open.h", "struct M \{\n"))
// every seam row: the truncated rows, parentheses, blocks and statement expressions nested to around
// the nesting bound, the seam sources, the pack, cross-file and unary-cut rows
def private seam_rows() : array<string> {
    var rows : array<string>
    rows |> reserve(length(TRUNCATED_ROWS) + 12 + length(SEAM_SOURCES) + length(PACK_ROWS) + length(CROSS_FILE_ROWS) + length(UNARY_CUTS))
    rows |> push_from(TRUNCATED_ROWS)
    for (n in fixed_array(250, 255)) {
        rows |> push("int x = {repeat("(", n)}1{repeat(")", n)};\n")
    }
    for (n in fixed_array(250, 255, 256, 257, 300)) {
        rows |> push("void f(void) {repeat("\{", n)}{repeat("\}", n)}\n")
        rows |> push("int y = {repeat("(\{", n)}1;{repeat("\})", n)};\n")
    }
    rows |> push_from(SEAM_SOURCES)
    rows |> push_from(PACK_ROWS)
    rows |> push_from(CROSS_FILE_ROWS)
    rows |> push_from(UNARY_CUTS)
    return <- rows
}

// the memory files of a seam unit, any other path read from the disk: the own headers
class private SeamProvider : PpMemoryProvider {
    def override exists(path : string) : bool => key_exists(files, identity(path)) || stat(path).is_reg
    def override read(path : string; var bytes : array<uint8>) : bool {
        return pp_read_file(path, bytes) if (!key_exists(files, identity(path)))
        return PpMemoryProvider`read(self, path, bytes)
    }
}

// the seam unit `text` read as `main.c` beside the seam headers through the preprocessor with the
// linux predefines and the own headers, by the RD parser or the LR grammar: the unit, then after an
// error the prefix re-read by the same parser, each with the typedef-name table and the side tables
def private seam_reading(text : string; predefines : array<string>; lr : bool) : string {
    var mem = new SeamProvider()
    for (h in SEAM_HEADERS) {
        mem->add(h._0, h._1)
    }
    mem->add("main.c", text)
    var p : CParser
    c_parser_open_source(p, mem, "main.c", predefines, [own_include_dir()], false, -1l, features_path("linux"), 0)
    let u = lr ? c_lr_unit_of(p) : c_unit(p)
    return c_reading_dump(p, u, false) $(var q) => lr ? c_lr_unit_of(q) : c_unit(q)
}

[test(description = "units across the adapter's seams read through the preprocessor - for headers, statement expressions, labels, pragmas, old-style definitions, enum and record bodies, abstract declarators, asm, `#embed`, declarations and errors across headers, a `#pragma pack` between a type name's specifiers, cuts after each seam token and after a prefix operator, nesting around the bound: the LR reading, its prefix re-read, the error's file, text and place and the side tables equal the RD parser's")]
def test_lr_seam_rows_equal_rd(t : T?) {
    var error = ""
    let predefines <- read_predefined(predefined_path("linux"), error)
    t |> success(empty(error), error)
    var inscope rows <- seam_rows()
    var differ = 0
    for (text in rows) {
        let rd = seam_reading(text, predefines, false)
        let lr = seam_reading(text, predefines, true)
        if (rd != lr) {
            differ++
            to_log(LOG_INFO, "SEAM-DIFF {replace(slice(text, 0, 200), "\n", "\\n")}\n  rd: {replace(rd, "\n", " | ")}\n  lr: {replace(lr, "\n", " | ")}\n")
        }
        t |> success(rd == lr, "{text}\n  rd: {rd}\n  lr: {lr}")
    }
    to_log(LOG_INFO, "SEAM-COUNT {length(rows) - differ}/{length(rows)} equal\n")
}

// units the end of input cuts right after an init-declarator list's or a member declarator list's `,`:
// at file scope, in a block, a statement expression, a record, a nested record, an old-style
// definition's declaration list, after an initializer, a bit-field, an attribute, `__extension__`, a
// typedef name, a pointer
let private LIST_CUTS = fixed_array(
    "int x,\n", "int x = 1,\n", "int * __attribute__((unused)) p = (int *)0,\n", "void f(void) \{ int x,\n",
    "struct S \{ int x,\n", "typedef int T,\n", "struct S \{ int x, y,\n", "int f(a) int a,\n",
    "int x, __attribute__((unused))\n", "typedef int T; T x,\n", "int x, y[2] = \{1\},\n", "void f(void) \{ (\{ int x,\n",
    "__extension__ int x,\n", "int x, *\n", "void f(void) \{ static int x = 1,\n", "struct S \{ __extension__ int x,\n",
    "struct S \{ int x : 3,\n", "union U \{ struct \{ int a, b,\n", "void f(void) \{ struct S \{ int x,\n",
    "struct S \{ int *p __attribute__((unused)),\n")

// statements of `void g(int i) \{` the end of input cuts in a `for` header - in its declaration or
// expression clause, at and in its condition and step, after a unary operator or a cast - and in an
// expression statement and a `while` condition
let private FOR_CUTS = fixed_array(
    "for (int i =", "for (int", "for (int i = 0, j,", "for (i = (", "for (int a[2", "for (int a[", "for (i =",
    "for (int i = (", "for (int i = f(", "for (;", "for (int i = 0; i <", "for (int i = 0;", "for (int i = 0",
    "for (int i = 0, *", "for (struct S \{", "for (int (*p", "for (int i = \{", "for (int i = 0; i < 3;",
    "for (static int i = 1 ?", "for (int i = 0; i < 3; i++", "for (int i = sizeof", "for (; i <",
    "for (int i = 0; i +", "i <", "for (int i = 0; i", "for (i = 0; i <", "for (int i = 0; i < 3; i +",
    "for (int i = 0; i < 3; i++) i <", "for (int i = 0; (i <", "for (int i = 0; !", "for (int i = 0; i ? 1 :",
    "while (i <", "for (int i = 0; i, j +", "for (int i = 0; -", "for (int i = 0; (i) <", "for (int i = 0; (int)",
    "for (int i = 0; sizeof", "for (int i = 0; i < 3; -", "for (int i = 0; *&", "for (int i = 0; (int)-",
    "for (int i = 0; ++", "for (i = 0; i < 3; -")

// first declarations the end of input cuts right after a unary operator or a cast inside an array
// declarator, a subscript, a call, parentheses or an initializer list, whose prefix re-read fails there
let private FAILED_CUTS = fixed_array(
    "int a[sizeof", "int x = (sizeof", "int x = f(sizeof", "int a[(int)", "int a[-", "int a[3][sizeof",
    "int x[] = \{ sizeof", "void f(void) \{ int a[sizeof", "struct S \{ int a[sizeof", "int a[!",
    "int a[sizeof(int) + sizeof", "int x = a[sizeof", "void f(int a[sizeof", "int a[_Alignof", "int (*p)[sizeof",
    "int a[(sizeof")

// declarations after `int x; int f(int);` the end of input cuts inside a specifier's parentheses -
// `_Alignas(`, `typeof(`, an attribute's - at file scope, in a record, a block, a `for` header, a
// parameter list and a type name, with and without a type specifier before
let private ALIGNAS_CUTS = fixed_array(
    "_Alignas(", "_Alignas(int", "_Alignas(8", "_Alignas((", "typeof(", "typeof(x", "int _Alignas(",
    "const _Alignas(", "static _Alignas(8", "struct S \{ _Alignas(", "void g(void) \{ _Alignas(",
    "void g(void) \{ for (_Alignas(", "struct S \{ int _Alignas(", "_Alignas(8) typeof(", "void h(_Alignas(",
    "int x = sizeof(_Alignas(", "__attribute__((aligned(", "const typeof(x", "_Alignas(f(", "typedef _Alignas(",
    "int * __attribute__((unused)) p = (int *)0, q[(2)] = \{ 1 \}; _Alignas(")

[test(description = "units the end of input cuts inside a declaration, a declarator list, a specifier's parentheses or a `for` header, and first declarations whose prefix re-read fails inside a construct the end closes: the LR reading, its prefix re-read, the error's file, text and place and the side tables equal the RD parser's")]
def test_lr_cut_rows_equal_rd(t : T?) {
    var error = ""
    let predefines <- read_predefined(predefined_path("linux"), error)
    t |> success(empty(error), error)
    var inscope rows <- [for (text in LIST_CUTS); text]
    rows |> push_from([for (text in FOR_CUTS); "int f(int);\nvoid g(int i) \{ {text}\n"], [for (text in FAILED_CUTS); "{text}\n"], [for (text in ALIGNAS_CUTS); "int x;\nint f(int);\n{text}\n"])
    for (text in rows) {
        let rd = seam_reading(text, predefines, false)
        let lr = seam_reading(text, predefines, true)
        if (rd != lr) {
            to_log(LOG_INFO, "SEAM-DIFF {replace(slice(text, 0, 200), "\n", "\\n")}\n  rd: {replace(rd, "\n", " | ")}\n  lr: {replace(lr, "\n", " | ")}\n")
        }
        t |> success(rd == lr, "{text}\n  rd: {rd}\n  lr: {lr}")
    }
}


// the readings' digest seed and step (FNV-1a over the bytes)
let private DIGEST_SEED = 14695981039346656037ul

// `digest` with the bytes of `text` folded in
def private folded(digest : uint64; text : string) : uint64 {
    var d = digest
    peek_data(text) $(bytes) {
        for (b in bytes) {
            d = (d ^ uint64(b)) * 1099511628211ul
        }
    }
    return d
}

// statements, expressions and type names read by their own entries, whole and cut by the end of input
let private READ_STATEMENTS = fixed_array(
    "x = 1;", "if (x) y = 2; else \{ T z = 3; \}", "for (int i = 0; i < x; i++) y += i;", "for (;;) break;",
    "while (x) \{ x--; continue; \}", "do x++; while (x < 3);", "switch (x) \{ case 1: y = 1; break; default: ; \}",
    "L: x = 1;", "\{ int a[2] = \{ 1, 2 \}; a[0] = (\{ int b = 3; b; \}); \}", "asm volatile (\"\" : \"=r\"(x) : \"r\"(y));",
    "return (T)x;", "goto L;", "if (x", "for (int i = 0;", "while (x) \{ y = ", "switch (x) \{ case", "do x++; while",
    "\{ T a[", "L:", "x = -")

let private READ_EXPRESSIONS = fixed_array(
    "x + y * 3", "f(1, (T)2, sizeof(T))", "x ? y : (int)\{ 1 \}", "a[1].b->c++", "(\{ int q = 1; q; \})", "x = y, y = 3",
    "_Generic(x, int: 1)", "sizeof x + 3 +", "f(x,", "(T)", "x ? y :", "!", "a[", "(\{ int q")

let private READ_TYPE_NAMES = fixed_array(
    "int", "const T *", "int (*)(int, ...)", "struct S \{ int a; \}", "enum \{ A, B \}", "int [3]", "typeof(x) *",
    "_Atomic(int)", "unsigned long long", "int (*[2])(void)", "int (", "struct \{", "T [")

// the entry `entry` (0 statement, 1 expression, 2 type name) of the LR grammar over `text` read as
// text named `t.c` with `T` a typedef name and `x`, `y`, `a`, `f` ordinary names: its tree and the side
// tables, or the error and the side tables
def private entry_reading(text : string; entry : int) : string {
    var p : CLrParser
    c_parser_open_text(p.lexer.cp, text, "t.c")
    c_declare(p.lexer.cp, c_symbol(p.lexer.cp.unit, "T"), CBinding.TYPEDEF)
    for (name in fixed_array("x", "y", "a", "f")) {
        c_declare(p.lexer.cp, c_symbol(p.lexer.cp.unit, name), CBinding.ORDINARY)
    }
    let n = entry == 0 ? c_lr_statement(p) : entry == 1 ? c_lr_expression(p) : c_lr_type_name(p)
    let side = c_side_dump(p.lexer.cp)
    return p.lexer.cp.failed ? "error: {p.lexer.cp.err}\n{side}" : "{c_tree_dump(p.lexer.cp.ast, n)}\n{side}"
}

// the digest of `reading` over each of `rows`
def private readings_digest(rows; reading : block<(text : string) : string>) : uint64 {
    var digest = DIGEST_SEED
    for (text in rows) {
        digest = folded(digest, invoke(reading, text))
    }
    return digest
}

// what the LR grammar reads from the unit inputs - tree, table, side tables, error text and place - one
// digest per input set
let private READING_DIGESTS <- {
    "text" => 0xf0c6f6a9922bd409ul, "built" => 0x5834001762d66d5eul, "source" => 0xf08ecb7680e96211ul,
    "definition" => 0x1c3d64a7aa8f2448ul, "file" => 0x22036d03eeb7d4b3ul, "fixtures" => 0x2b4fd8131040b56dul,
    "program" => 0x97678e468ad26a29ul, "prefix" => 0x5ef8402b85f1acfaul, "seam" => 0x44a2f9be751171b7ul,
    "statements" => 0xaca8b300087d221eul, "expressions" => 0x55b51b5298997f77ul, "type names" => 0xc5be1c3dd1e704a8ul
}

[test(description = "what the LR grammar reads - the tree, typedef-name table and side tables, or the error's text and place and the side tables - over every unit input of this file (text, built, source, definition, file-scope and whole-program rows, and the fixtures that include no file - the own headers move the others' readings, and test_lr_unit_fixtures holds LR == RD on all of them), the prefix and seam rows each read with its prefix re-read, and statements, expressions and type names read by their own entries, whole and cut, folds into the pinned digest of each input set")]
def test_lr_reading_digests(t : T?) {
    var got : table<string; uint64>
    var inscope built <- built_rows()
    got |> insert("text", readings_digest(TEXT_ROWS) $(text) => text_unit(text, true))
    got |> insert("built", readings_digest(built) $(text) => text_unit(text, true))
    got |> insert("source", readings_digest(SOURCE_ROWS) $(text) => source_unit(text, true))
    got |> insert("definition", readings_digest(DEFINITION_ROWS) $(text) => text_unit(text, true))
    got |> insert("file", readings_digest(FILE_ROWS) $(text) => source_unit(text, true))
    var inscope own <- [for (path in FIXTURES); path; where find(fread(path), "#include") < 0]
    got |> insert("fixtures", readings_digest(own) $(path) => file_unit(path, true))
    var whole : CLrParser
    c_parser_open_text(whole.lexer.cp, "{join(PREPROCESSED_HEADERS, "\n")}\n{join(PROGRAM, "\n")}", "x.c")
    got |> insert("program", folded(DIGEST_SEED, unit_dump(whole, true)))
    var error = ""
    let predefines <- read_predefined(predefined_path("linux"), error)
    var inscope rows <- prefix_rows()
    got |> insert("prefix", readings_digest(rows) $(text) => reading_of(text, true))
    var inscope seam <- seam_rows()
    got |> insert("seam", readings_digest(seam) $(text) => seam_reading(text, predefines, true))
    got |> insert("statements", readings_digest(READ_STATEMENTS) $(text) => entry_reading(text, 0))
    got |> insert("expressions", readings_digest(READ_EXPRESSIONS) $(text) => entry_reading(text, 1))
    got |> insert("type names", readings_digest(READ_TYPE_NAMES) $(text) => entry_reading(text, 2))
    for (k, v in keys(got), values(got)) {
        to_log(LOG_INFO, "LR-READING {k} => 0x{fmt(":x", v)}ul\n")
        t |> equal(READING_DIGESTS?[k] ?? 0ul, v, k)
    }
}

def private ref_prefix(k : int) : bool {
    return (k == int(CTok.INC) || k == int(CTok.DEC) || k == int(CTok.AMP) || k == int(CTok.STAR) || k == int(CTok.PLUS)
        || k == int(CTok.MINUS) || k == int(CTok.TILDE) || k == int(CTok.EXCLAIM) || k == int(CTok.SIZEOF)
        || k == int(CTok.ALIGNOF) || k == int(CTok.GNU_ALIGNOF) || k == int(CTok.EXTENSION))
}

def private ref_type_keyword(k : int) : bool => k >= int(CTok.VOID) && k <= int(CTok.COMPLEX)

def private ref_qualifier(k : int) : bool => k >= int(CTok.CONST) && k <= int(CTok.ATOMIC)

def private ref_size_word(k : int) : bool => k == int(CTok.SIZEOF) || k == int(CTok.ALIGNOF) || k == int(CTok.GNU_ALIGNOF)

def private ref_assign_op(k : int) : bool => k == int(CTok.ASSIGN) || (k >= int(CTok.MUL_ASSIGN) && k <= int(CTok.OR_ASSIGN))

def private ref_statement_word(k : int) : bool {
    return (k == int(CTok.LBRACE) || k == int(CTok.RBRACE) || k == int(CTok.IF) || k == int(CTok.SWITCH) || k == int(CTok.WHILE)
        || k == int(CTok.FOR) || k == int(CTok.DO) || k == int(CTok.ASM) || k == int(CTok.GOTO) || k == int(CTok.CONTINUE)
        || k == int(CTok.BREAK) || k == int(CTok.RETURN) || k == int(CTok.CASE) || k == int(CTok.DEFAULT) || k == int(CTok.SEMI)
        || k == int(CTok.ATTRIBUTE) || k == int(CTok.ELSE) || k == int(CTok.EOF))
}

def private ref_operand_after(k : int) : bool {
    return (ref_prefix(k) || (k >= int(CTok.SHL) && k <= int(CTok.OR_OR)) || k == int(CTok.SLASH) || k == int(CTok.PERCENT)
        || k == int(CTok.LESS) || k == int(CTok.GREATER) || k == int(CTok.CARET) || k == int(CTok.PIPE)
        || k == int(CTok.CASE) || k == int(CTok.RETURN) || k == int(CTok.SEMI))
}

[test(description = "the adapter's class table by token kind holds, for every kind up to the last CTok value, exactly the prefix, assignment operator, size word, statement word, operand-after, type keyword and qualifier classes the token tests spelled one by one decide")]
def test_lr_scan_class_table(t : T?) {
    t |> equal(length(SCAN_CLASS), int(CTok.IMAG_PART) + 1)
    for (k in range(length(SCAN_CLASS))) {
        let c = SCAN_CLASS[k]
        t |> success(((c & SCAN_PREFIX) != 0) == ref_prefix(k), "prefix {k}")
        t |> success(((c & SCAN_SIZE_WORD) != 0) == ref_size_word(k), "size word {k}")
        t |> success(((c & SCAN_ASSIGN_OP) != 0) == ref_assign_op(k), "assignment operator {k}")
        t |> success(((c & SCAN_STATEMENT_WORD) != 0) == ref_statement_word(k), "statement word {k}")
        t |> success(((c & SCAN_OPERAND_AFTER) != 0) == ref_operand_after(k), "operand after {k}")
        t |> success(((c & SCAN_TYPE_KEYWORD) != 0) == ref_type_keyword(k), "type keyword {k}")
        t |> success(((c & SCAN_QUALIFIER) != 0) == ref_qualifier(k), "qualifier {k}")
    }
}

[test(description = "the node-end table holds, for every node kind, whether its nodes carry `last` and which of its fields a, b and c NODE_FORMS makes nodes")]
def test_lr_node_ends_table(t : T?) {
    t |> equal(length(NODE_ENDS), length(NODE_FORMS))
    for (i in range(length(NODE_FORMS))) {
        let m = NODE_ENDS[i]
        t |> success(((m & NODE_HAS_LAST) != 0) == c_node_has_last(unsafe(reinterpret<CNode>(i))), "last {NODE_FORMS[i]._0}")
        let roles = NODE_FORMS[i]._1
        t |> success(((m & (1 << 1)) != 0) == (slice(roles, 1, 2) == "n"), "a {NODE_FORMS[i]._0}")
        t |> success(((m & (1 << 2)) != 0) == (slice(roles, 2, 3) == "n"), "b {NODE_FORMS[i]._0}")
        t |> success(((m & (1 << 3)) != 0) == (slice(roles, 3, 4) == "n"), "c {NODE_FORMS[i]._0}")
        t |> equal(m & ~(NODE_HAS_LAST | (1 << 1) | (1 << 2) | (1 << 3)), 0)
    }
}
