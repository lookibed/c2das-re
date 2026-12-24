options gen2
options stack = 262144
require dastest/testing_boost public
require strings
require daslib/strings_boost
require ../c_grammar.das
require ../c_dump.das

//! `frontend/c_grammar.das`'s declaration entry against `frontend/c_parser.das`'s `c_declaration`:
//! every declaration input of `test_c_parse_decl.das` read by both, declaration after declaration,
//! the trees dumped by `c_tree_dump` byte for byte, the cursor after each, the typedef-name table
//! after the last, and each error's text and place.

// the inputs of `test_c_parse_decl.das`'s declaration rows, a generated copy: that file exports no row
// table; then a typedef name and an ordinary one in parentheses in a parameter list, and an
// attribute in each place a declaration holds one, its refusals and its `aligned` argument; a name
// inside its own declarator's attribute argument, and the prototype bindings an error leaves
let private ROWS = fixed_array(
    "static const int x;",
    "extern volatile unsigned long y;",
    "auto int a; register int r;",
    "inline static int f(void);",
    "__inline__ _Noreturn void e(void);",
    "_Alignas(16) int al; _Alignas(T) char c;",
    "__attribute__((unused)) static int u;",
    "__extension__ __extension__ long long ll;",
    "_Complex int ci;",
    "_Thread_local static int t; __thread extern int u; __thread int v;",
    "static static int s;",
    "static extern int x;",
    "typedef static int x;",
    "_Thread_local auto int v;",
    "register _Thread_local int v;",
    "void m(static int x);",
    "void m(inline int x);",
    "void m(register int x);",
    "static x;",
    "const;",
    "const *p;",
    "static (y);",
    "static x2, *x3;",
    "static x4 = 1;",
    "static x[2];",
    "static x(void);",
    "static x asm(\"y\");",
    "static x)",
    "static *x ++;",
    "static x[2] ++;",
    "static (*x)(void) ++;",
    "static x = +;",
    "static x ++;",
    "static x y;",
    "static x *y;",
    "static x __attribute__((unused));",
    "static x 1;",
    "static;",
    "void f(const q);",
    "void f(const);",
    "void f(const x y);",
    "void f(const x ++);",
    "void f(const *p);",
    "void f(const (*p)[2]);",
    "void f(const [2]);",
    "void f(const (*)(int));",
    "void f(int, const (int));",
    "void f(const *);",
    "void f(const * const);",
    "void f(const (*)[3], int);",
    "typeof(const) w;",
    "_Atomic(const) z;",
    "_Atomic(const *) z;",
    "_Alignas(const) int q;",
    "_Alignas(const *) int q;",
    "_Alignas(volatile) int q;",
    "void f(register x, int y);",
    "static x[+];",
    "static (x ++;",
    "static x(void) ++;",
    "static *x[+];",
    "static x(int +);",
    "void f(void) \{ static x ++; \}",
    "void f(void) \{ static x; \}",
    "int f3(a) register a; \{ return a; \}",
    "x;",
    "int int x;",
    "int *const *volatile p;",
    "int ((x));",
    "int (*(*x)(void))[3];",
    "int (x, y);",
    "int (x = 1);",
    "int (x asm(\"y\"));",
    "int (f(void) @",
    "struct S \{ int (x : 3); \};",
    "struct S \{ int (T); \};",
    "struct S \{ int (); \};",
    "struct S \{ int (int); \};",
    "int x T y;",
    "int f(int) T x;",
    "int (x) T;",
    "int a[2] T;",
    "struct S x y;",
    "void f(struct S x y);",
    "void f(struct S @);",
    "struct R \{ struct S @; \} r;",
    "struct R \{ enum E @; \} r;",
    "typedef int U; int U const;",
    "typedef int U; int U _Static_assert(1, \"\");",
    "typedef int U; int U 5;",
    "typedef int U; int x, U const;",
    "typedef int U; int (U) const;",
    "int * const x;",
    "int __label__ x;",
    "void f(__auto_type);",
    "struct S \{ _Imaginary x; \};",
    "int * __label__;",
    "int x __label__;",
    "static __auto_type y;",
    "void f(int (__label__));",
    "_Generic x;",
    "int f(a) __label__ a; \{\}",
    "int (x;",
    "int ((x), y);",
    "void f(int g(a));",
    "int y = sizeof(int (*)(a));",
    "void f(int g(), int h); int x;",
    "void f(int (), int h); int x;",
    "int a = sizeof(int (*)()) + sizeof(int (*)(void));",
    "void f(int (*)(), int); int y;",
    "typeof(int ()) *fp; int z;",
    "int n = sizeof(int (*)(int ())), m;",
    "int x[], y[3][4];",
    "void z(int a[static const 3], int b[*], int c[const]);",
    "extern int f(int, char *, ...);",
    "int g(void), h();",
    "int (*fp)(int x, T (*cb)(T));",
    "char *s __asm__(\"real\" \"_name\") __attribute__((unused));",
    "int a, __attribute__((x)) b __attribute__((y));",
    "void k(int x __attribute__((unused)));",
    "void n(void) __attribute__((noreturn));",
    "static const int *p = 0, a[3] = \{1, [2] = 2\};",
    "T s = \{ .x = 1, .y = \{ 2 \} \};",
    "T s = \{ x: 1, y : \{ 2 \} \};",
    "T s = \{ x: \};",
    "int x = 1, y = x + 1;",
    "int;",
    "_Static_assert(sizeof(int) == 4, \"int\");",
    "_Static_assert(1);",
    "typedef int U; U u; typedef int U; U *v;",
    "typedef int U, *P; P q;",
    "typedef int U = 1;",
    "T a;",
    "T (x);",
    "T * x;",
    "void f6(T T); T after;",
    "void f9(int T, int (*g)(int (T)));",
    "int f12(T);",
    "int T = T;",
    "__builtin_va_list ap;",
    "int f(void) \{ return 0; \}",
    "int h(a, b);",
    "int f(a) int a; \{\}",
    "__int128 x;",
    "__auto_type x = 1;",
    "_Atomic(int) x;",
    "__label__ l;",
    "int x = _Generic(1, int: 2);",
    "int",
    "int x",
    "int x y;",
    "int = 3;",
    "int x = ;",
    "int x = \{1,",
    "int (x;",
    "int *;",
    "int x[3;",
    "int f(int,);",
    "int f(int x",
    "int f(a,);",
    "int x, ;",
    "char *s __asm__(x);",
    "char *s __asm__(\"n\";",
    "int x __attribute__((u);",
    "__attribute__((section(\"x\") int g = 5;",
    "int g __attribute__((cold, unused = 5;",
    "int g __attribute__((aligned(4) = 5;",
    "_Static_assert(1, 2);",
    "_Static_assert(1",
    "_Static_assert(1, \"m\")",
    "long long long x;",
    "__builtin_ms_va_list a; __NSConstantString s;",
    "int n = sizeof(__builtin_ms_va_list);",
    "size_t n;",
    "__int128_t x;",
    "const __uint128_t y;",
    "void f(int a[*], int b[3][*], int c[*][3], int d[const], int e[const *], int (*p)(int q[*]));",
    "void g(int (a)[const 3]);",
    "void f(int a[static const static 3]);",
    "void f(int a[static]);",
    "void f(int a[static *]);",
    "int a[const 3];",
    "int a[static 3];",
    "void f(int a[3][const 3]);",
    "void f(int (*a)[const 3]);",
    "int a[*];",
    "typedef int T[*];",
    "int (*q)[*];",
    "int n = sizeof(int[*]);",
    "int f(...);",
    "void (*p)(...);",
    "int n = sizeof(void (*)(...));",
    "int x asm(u8\"y\");",
    "int q asm(L\"w\");",
    "int h asm(u8\"a\" \"b\");",
    "char *s __asm__(\"a\" L\"b\");",
    "int g asm(u\"a\" U\"b\");",
    "int *f(void);",
    "int (f)(int);",
    "int (*fp)(int);",
    "int x;",
    "typedef int U, A[sizeof(U)];",
    "int typedef U; U x;",
    "int *f(a);",
    "_Static_assert 1);",
    "int x __asm__ \"s\");",
    "int a, __attribute__((x)) __attribute__((y)) b __attribute__((z));",
    "int f(a, T);",
    "int (f)(void) \{\}",
    "int x \{\}",
    "int x, f(void) \{\}",
    "void f(int (T));",
    "void f(int (*)(T), int (x));",
    "void f(int (struct S *)); struct S *p;",
    "void f(int (struct S \{ int a; \} *));",
    "void f(int (enum E \{ A \} x));",
    "void f(int (typeof(int) x)); int y;",
    "void f(int (_Atomic(int) x));",
    "void f(int (T x)); T y;",
    "void f(int (struct S T)); T y;",
    "void f(int (typeof(int) T)); T y;",
    "void f(int (const, int));",
    "void f(int (const *));",
    "void f(int (x T));",
    "void f(int (struct __attribute__((packed)) S *));",
    "void f(int (struct *));",
    "void f(int (struct;));",
    "void f(int (struct S \{ int a; \} __attribute__((packed)) *));",
    "void f(int (struct S typeof(int) x));",
    "void f(int (struct S int x));",
    "struct *p;",
    "union *p;",
    "struct 1 x;",
    "struct (x);",
    "struct }",
    "struct",
    "enum *p;",
    "void f(struct *p);",
    "int * __attribute__((x)) const p;",
    "int * __attribute__((x)) __attribute__((y)) * const __attribute__((z)) p;",
    "int (__attribute__((x)) *p);",
    "void f(int __attribute__((x)) a, __attribute__((y)) int b);",
    "void f(int (__attribute__((x)) *)(int));",
    "void f(int (__attribute__((unused)) a, b));",
    "void f(int (__attribute__((unused)) *a = 1));",
    "void f(int (__attribute__((unused)) a;));",
    "void f(int (*(__attribute__((unused)) a, b)));",
    "int n = sizeof(int (__attribute__((unused)) *, b));",
    "void f(int (__attribute__((unused)) a), int b);",
    "void f(int (__attribute__((unused)) * __attribute__((noderef)) a));",
    "void f(int (* __attribute__((noderef)) a));",
    "void f(int (*(__attribute__((unused)) * __attribute__((noderef)) a)));",
    "int n = sizeof(int (__attribute__((unused)) * __attribute__((noderef))));",
    "void f(int (__label__ x));",
    "void f(int (__real__ x));",
    "void f(int (...));",
    "void f(int (,));",
    "void f(int (;));",
    "int n = sizeof(int (=));",
    "void f(int (@));",
    "int n = sizeof(int (__attribute__((unused)) x));",
    "int n = sizeof(int (__attribute__((unused)) x[2]));",
    "int n = sizeof(int (__attribute__((unused)) foo bar));",
    "int n = sizeof(int (__attribute__((unused)) foo)",
    "void f(int (__attribute__((unused)) @));",
    "int n = sizeof(int (__attribute__((unused)) @));",
    "void f(int (__attribute__((unused)) ,));",
    "void f(int (__attribute__((unused)) __attribute__((unused)) ,));",
    "void f(int (__attribute__((unused))));",
    "int n = sizeof(int (__attribute__((unused))));",
    "void f(int (__attribute__((unused)) ;));",
    "void f(int (__attribute__((unused)) = 1));",
    "void f(int (__attribute__((unused)) ...));",
    "void f(int (__attribute__((unused))",
    "void f(int (...));", "void f(int (,));", "void f(int (1));", "void f(int (",
    "int n = sizeof(int (x));", "int n = sizeof(int (*x));", "int n = sizeof(int ((x)));", "int n = sizeof(int (*T));",
    "int n = sizeof(int (*x)(int));", "int n = sizeof(int (__attribute__((unused)) *x));",
    "int n = sizeof(int (__attribute__((unused))));", "int n = sizeof(int (__attribute__((unused)) ...));",
    "void f(int x;);", "void f(int (;));", "void f(int (*x;));", "int n = sizeof(int;);", "int a[3;];", "int a = (1;);",
    "int a = (1; 2);", "int a[3;",
    "int n = sizeof(int (__attribute__((unused)) __label__ x));",
    "void f(int (*(__attribute__((unused)) ,)));",
    "void f(int (x T));",
    "void f(int (x y));",
    "void f(int (x *));",
    "void f(int (__attribute__((unused)) x T));",
    "void f(int x, __attribute__((unused)) ,);",
    "void f(int x, __attribute__((unused)));",
    "void f(__attribute__((unused)));",
    "void f(int x, __attribute__((unused)) ;);",
    "void f(int x, __attribute__((unused)) ...);",
    "void f(int x, __attribute__((unused)) = 1);",
    "void f(int x, __attribute__((unused)) 5);",
    "void f(int x, __attribute__((unused))",
    "void f(__attribute__((unused)) ,int);",
    "void f(__attribute__((unused)) ...);",
    "int n = sizeof(int (*)(__attribute__((unused))));",
    "void f(int (*)(__attribute__((unused)) ,));",
    "void f(int x, __attribute__((unused)) __attribute__((unused)));",
    "void f(int x, __attribute__((unused)) @);",
    "void f(__attribute__((unused)) @);",
    "void f(int x, __attribute__((unused)) *);",
    "void f(int x, __attribute__((unused)) x);",
    "void f(int x, __attribute__((unused)) [3]);",
    "void f(int x, __attribute__((unused)) (int));",
    "void f(int x, __attribute__((unused)) const);",
    "void f(int * __attribute__((x)));",
    "__extension__ __attribute__((x));",
    "__attribute__((x));",
    "int x __attribute__((aligned(sizeof(T))));",
    "int x __attribute__((aligned(+)));",
    "int x __attribute__((vector_size(16), aligned));",
    "int x __attribute__((availability(macos, introduced=10.4)));",
    "int x __attribute__((section(1)));",
    "int x __attribute__(x);",
    "int x __attribute__((x)) = 1, y __attribute__((y)) = 2;",
    "typedef int U __attribute__((aligned(8))); U u;",
    "void f(int T __attribute__((aligned(sizeof(T)))));",
    "int __attribute__((x)) T;",
    "T __attribute__((x)) y;",
    "int (x __attribute__((y)));",
    "int x __attribute__((vector_size(sizeof(x))));",
    "void f(int x __attribute__((vector_size(sizeof(x)))));",
    "void f(T __attribute__((aligned(sizeof(T)))));",
    "void f(T T __attribute__((aligned(sizeof(T)))));",
    "void f(int T __attribute__((aligned(sizeof(T)))), T y);",
    "void f(int (T) __attribute__((aligned(sizeof(T)))));",
    "void f(int *T __attribute__((aligned(sizeof(T)))));",
    "void f(int T, int a __attribute__((aligned(sizeof(T)))));",
    "void f(int T __attribute__((x)) __attribute__((aligned(sizeof(T)))));",
    "void f(int x __attribute__((aligned(+))) __attribute__((y);",
    "void f(int x __attribute__((aligned(+))));",
    "void f(int x[sizeof(x)]);",
    "typedef int A __attribute__((aligned(sizeof(A))));",
    "int f(int x, int y",
    "int f(int (*g)(int a",
    "int f(int (x",
    "int f(int x, int x",
    "void f(int (*g)(int T __attribute__((aligned(sizeof(T))))), T z);",
    "typeof(int) a; typeof(T) b; __typeof__(1 + 2) c; __typeof(a) *d;",
    "typeof(int *) p, q;",
    "typeof(a, b) x;",
    "typeof(T [3]) arr;",
    "typeof(int (*)(void)) fp;",
    "int typeof(x) y;",
    "typeof(x) typeof(y) z;",
    "int _Atomic(int) x;",
    "_Atomic(int) typeof(int) x;",
    "typeof(int) _Atomic(int) x;",
    "struct S \{ int a; \} typeof(int) x;",
    "enum E _Atomic(int) x;",
    "const typeof(int) volatile x;",
    "_Atomic const _Atomic(int) x;",
    "void f(long _Atomic(int) x);",
    "int x = sizeof(int typeof(int));",
    "int x = sizeof(_Atomic(int) _Atomic(int));",
    "typedef int T; typeof(int) T;",
    "typedef int T; _Atomic(int) T;",
    "typedef int T; void f(typeof(int) T);",
    "typedef int T; void f(_Atomic(int) T);",
    "int struct S x;",
    "long union U \{ int a; \} u;",
    "_Atomic(int) enum E e;",
    "typedef int T; struct S T;",
    "typedef int T; struct S \{ int a; \} T;",
    "typedef int T; void f(enum E T);",
    "typedef int T; typeof(int) T, U;",
    "typedef int T; _Atomic(int) T[2];",
    "typedef int T; void f(typeof(int) T, int x);",
    "typedef int U; void f(int (T U, int x));",
    "typedef int U; void f(int (T U[2]));",
    "typedef int U; void f(int (const T U, int x));",
    "typedef int U; int x = sizeof(int (T U, int));",
    "typedef int U; T U, V;",
    "typedef int U; T U[2];",
    "typedef int U; const T U, *V;",
    "typedef int U; void f(T U, int x);",
    "typedef int U; struct R \{ T U, V; \} r;",
    "typedef int T; struct S T, U;",
    "typedef int T; struct S T[2];",
    "typedef int T; struct S \{ int a; \} T = \{ 1 \};",
    "typedef int T; void f(enum E T, int x);",
    "typedef int T; struct R \{ struct S T, *U; \} r;",
    "typedef int T; union U T(int);",
    "void f(int () @);",
    "void f(int () _Generic);",
    "void f(int () __int128 x);",
    "void f(int (), int ());",
    "int x = sizeof(int () @);",
    "int x = sizeof(int () _Generic);",
    "int x = sizeof(int ()) @;",
    "void f(int (*)() @);",
    "void f(int ()(int) @);",
    "void f(int (@));",
    "void f((@));",
    "int x = sizeof(int (@));",
    "void f(int (__attribute__((unused)) @));",
    "typeof x;",
    "typeof(int x;",
    "typeof() x;",
    "typeof(1 +) x;",
    "_Alignas(int) char c;",
    "_Alignas(8) _Alignas(T) int a;",
    "_Alignas(1 + 2 * 3) static int s;",
    "_Alignas(a, b) int x;",
    "_Atomic(_Alignas(8) int) f; typeof(const _Alignas(8) int) o; _Alignas(const _Alignas(8) int) int x;",
    "typeof(_Alignas(8) int) e;",
    "_Alignas(_Alignas(8) int) int l;",
    "void f(void) \{ int x = (_Alignas(8) int)1; \}",
    "_Alignas(a = 1) int x;",
    "_Alignas int x;",
    "_Alignas() int x;",
    "_Alignas(int x;",
    "int _Alignas(4) x;",
    "void f(_Alignas(4) int a, typeof(a) b);",
    "void f(typeof(int) a);",
    "static typeof(int) const x = 1;",
    "typeof(int) x = (typeof(int))1;",
    "typeof((T)\{1\}) c;",
    "typeof(sizeof(int)) n;",
    "typeof(_Generic(1, int: 2)) g;",
    "typeof(int[2]) a = \{1, 2\};",
    "typeof(x ? y : z) w;",
    "_Atomic(int) a;",
    "_Atomic int a;",
    "int _Atomic(x) a;",
    "const _Atomic(T) b;",
    "void f(_Atomic(int) a);",
    "int x @;",
    "_Static_assert(1, \"m\") @",
    "int x = 1 @;",
    "int x, y @;",
    "enum E \{ A, B = 2, C \} e;",
    "enum E \{ A, \} x;",
    "enum \{ A = 1, B = A + 1, C = B * 2 \};",
    "enum E e;",
    "enum E;",
    "enum \{ T, U = T + 1 \} v; T w;",
    "enum \{ A = sizeof(T) \} x;",
    "enum \{ T = sizeof(T) \} x;",
    "enum E \{ A __attribute__((deprecated)) = 1, B __attribute__((unused)) \};",
    "enum __attribute__((packed)) E \{ A \} x;",
    "enum E \{ A \} __attribute__((packed)) x;",
    "enum E \{\} x;",
    "enum E \{ , A \} x;",
    "enum E \{ A B \} x;",
    "enum E \{ A = \} x;",
    "enum E \{ A = 1 @ \} x;",
    "enum E \{ A @ \} x;",
    "enum \{ 1 \} x;",
    "enum;",
    "enum E \{ A = 1, B = (A, 2) \} x;",
    "enum E \{ A = 1 ? 2 : 3 \} x;",
    "enum E \{ A = x++ \} y;",
    "typedef enum \{ A \} T2; T2 t;",
    "int n = sizeof(enum E);",
    "enum E \{ A \} const x, *y;",
    "const enum E x;",
    "enum E int x;",
    "int enum E x;",
    "void f(enum E \{ P, Q \} a, int b);",
    "void f(enum E a);",
    "enum E \{ A = 1,, B \} x;",
    "enum E \{ A \} enum F \{ B \} x;",
    "enum E \{ A",
    "enum E \{ A = 1",
    "enum E \{ T \} a; T b;",
    "enum E \{ A = 1 \} __attribute__((x)) __attribute__((y)) e;",
    "enum E \{ A = _Alignof(int), B = __alignof__(A) \} e;",
    "enum @ x;",
    "enum E \{ A, B, \} __attribute__(x) e;",
    "enum E \{ A = __attribute__((x)) 1 \} e;",
    "enum E \{ A __attribute__((x)) __attribute__((y)), B \} e;",
    "enum E \{ A = (1 __attribute__((x))) \} e;",
    "enum E \{ A \} f(enum F \{ B = A \} b);",
    "struct S s;",
    "union U u, *pu;",
    "struct S;",
    "union U;",
    "struct T t;",
    "struct S const *p, **q;",
    "const struct S s;",
    "struct __attribute__((packed)) S s;",
    "struct __attribute__((x)) __attribute__((y)) S s;",
    "struct;",
    "union;",
    "struct @ x;",
    "union @;",
    "struct 1 x;",
    "struct S struct T x;",
    "int struct S x;",
    "struct S int x;",
    "typedef struct S T2; T2 *t;",
    "void f(struct S *a, union U b);",
    "int n = sizeof(struct S *);",
    "struct S __attribute__((x)) s;",
    "struct S s = \{1, 2\};",
    "extern struct S s[];",
    "struct S (*f)(struct S);",
    "struct S T3, *T4;",
    "struct S",
    "struct S \{ int a; \} s;",
    "struct S \{ int a, *b, c[3]; char d; \} s2;",
    "union U \{ int i; float f; \} u2;",
    "struct \{ int a; \} anon;",
    "struct S \{\} e;",
    "struct S \{ ; int a;; \} s;",
    "struct S \{ int a : 3, : 0, b : 5; unsigned : 2; \} bf;",
    "struct S \{ int : 3; \} s;",
    "struct S \{ int a : 1 + 2; \} s;",
    "struct S \{ int a : ; \} s;",
    "struct S \{ int a : 3 @ \} s;",
    "struct S \{ int n; int data[]; \} *fam;",
    "struct S \{ struct T \{ int x; \} t; struct \{ int y; \}; union \{ int z; float w; \}; \} s;",
    "struct S \{ _Static_assert(1, \"ok\"); int a; \} s;",
    "struct S \{ __extension__ int a; __extension__ struct \{ int b; \}; \} s;",
    "struct S \{ int a __attribute__((aligned(8))), __attribute__((x)) b; \} s;",
    "struct S \{ int a : 3 __attribute__((packed)); \} s;",
    "struct __attribute__((packed)) S \{ int a; \} __attribute__((aligned(4))) s;",
    "struct S \{ int a; \} __attribute__((x)) __attribute__((y)) s;",
    "struct S \{ static int a; \} s;",
    "struct S \{ typedef int a; \} s;",
    "struct S \{ int a = 1; \} s;",
    "struct S \{ int a \} s;",
    "struct S \{ int a; s;",
    "struct S \{ x; \} s;",
    "struct S \{ T a; T *T; \} s;",
    "struct S \{ int T; \} s; T after;",
    "struct S \{ int (*fp)(int a, T b); \} s;",
    "struct S \{ int f(a); \} s;",
    "struct S \{ int a asm(\"x\"); \} s;",
    "int x asm();",
    "int x asm(1);",
    "int x asm(\"a\" 1);",
    "int x asm(\"a\" @);",
    "int x asm(\"a\") __attribute__((unused)) = 1, y asm(\"b\"), z;",
    "int f(int) asm(\"g\"), (*p)[2] asm(\"q\");",
    "struct S \{ const; \} s;",
    "struct S \{ __attribute__((x)); \} s;",
    "struct S \{ @ \} s;",
    "struct S \{ int @; \} s;",
    "struct S \{ int a, @; \} s;",
    "struct S \{ int *@; \} s;",
    "struct S \{ int (@); \} s;",
    "struct S \{ int a : @; \} s;",
    "struct S \{ int (*@)(void); \} s;",
    "void f(void) \{ struct S \{ int *@; \} s; \}",
    "struct S \{ int (x); \} s;",
    "struct S \{ void (*f)(int *@); \} s;",
    "struct S \{ void (*f)(int (@)); \} s;",
    "struct S \{ int f(a); \} s;",
    "void g(void) \{ struct S \{ int a : sizeof((\{ int *@; 1; \})); \} s; \}",
    "struct S \{ int a[*]; \} s;",
    "struct S \{ int a[static 3]; \} s;",
    "int n = sizeof(struct \{ int a; \});",
    "int n = sizeof(struct S \{ int a; \} *);",
    "void f(struct S \{ int a; \} *p);",
    "typedef struct S \{ int a; struct S *next; \} Node; Node *head;",
    "struct S \{ int a; \} const s, *ps;",
    "struct \{ int a; \}",
    "struct S \{ int a;",
    "struct S \{ enum E \{ A, B \} e; int c[B]; \} s;",
    "struct S \{ int a, ; \} s;",
    "struct S \{ _Alignas(8) int a; typeof(int) b; \} s;",
    "struct S \{ int a; \} s = \{ 1 \};",
    "struct S \{ char c; \} __attribute__((packed));",
    "const __attribute__((unused)) int a1; int * const __attribute__((unused)) a2;",
    "int * __attribute__((unused)) const __attribute__((unused)) a4; int (* const __attribute__((unused)) a5);",
    "void f(const __attribute__((unused)) int p, int * volatile __attribute__((unused)) q);",
    "struct S \{ int x : 2 * sizeof(int); unsigned long y : 1, z; \} s;",
    "union \{ struct \{ int a, b; \} p; int q[2]; \} v;")

// the inputs of `test_c_parse_decl.das`'s rows built by interpolation: the nesting bound
def private built_rows() : array<string> {
    return <- [
        "int {repeat("(", 256)}x{repeat(")", 256)};", "int {repeat("(", 257)}x{repeat(")", 257)};",
        "int {repeat("*", 256)}x;", "int {repeat("*", 257)}x;",
        "int f{repeat("(int (", 128)}x{repeat("))", 128)};", "int *f{repeat("(int (", 128)}x{repeat("))", 128)};",
        "int {repeat("(*", 3000)}x", "int f{repeat("(int (*g)", 3000)}", "int f{repeat("(int (", 3000)}",
        "int x[{repeat("sizeof(int[", 3000)}", "int x = {repeat("\{", 3000)}", "typeof({repeat("typeof(", 3000)}",
        "int x = {repeat("(int)\{", 252)}1{repeat("\}", 252)};"]
}

// `p` over `text` with `T` a typedef name, as `test_c_parse_decl.das` opens it
def private opened(var p : CParser; text : string; msvc : bool) {
    c_parser_open_text(p, text, "t.c", msvc)
    if (!msvc) {
        c_declare(p, c_symbol(p.unit, "T"), CBinding.TYPEDEF)
    }
}

// the declarations of `text` to its end read by the RD parser (`lr` false) or the LR grammar: each
// tree with the cursor after it, then the table; or the first error
def private decls(text : string; lr : bool; msvc : bool = false) : string {
    var p : CLrParser
    opened(p.lexer.cp, text, msvc)
    var parts : array<string>
    while (!p.lexer.cp.failed && p.lexer.cp.unit.toks[p.lexer.cp.pos].kind != int(CTok.EOF)) {
        let d = lr ? c_lr_declaration(p) : c_declaration(p.lexer.cp)
        if (!p.lexer.cp.failed) {
            parts |> push("pos={p.lexer.cp.pos} depth={p.lexer.cp.depth}\n{c_tree_dump(p.lexer.cp.ast, d)}")
        }
    }
    let side = c_side_dump(p.lexer.cp)
    return p.lexer.cp.failed ? "error: {p.lexer.cp.err}\n{side}" : "{join(parts, "\n")}\ntable={c_typedef_table(p.lexer.cp)}\n{side}"
}

// the rows of `texts` whose LR result differs from the RD result, logged; the equal accepted and refused counts
def private compare(t : T?; texts : array<string>; tag : string; msvc : bool = false) {
    var accepted = 0
    var refused = 0
    for (text in texts) {
        let rd = decls(text, false, msvc)
        let lr = decls(text, true, msvc)
        if (rd == lr) {
            if (starts_with(rd, "error:")) {
                refused++
            } else {
                accepted++
            }
        } else {
            to_log(LOG_INFO, "S3-DIFF {slice(text, 0, 60)}\n  rd: {slice(replace(rd, "\n", " | "), 0, 300)}\n  lr: {slice(replace(lr, "\n", " | "), 0, 300)}\n")
        }
        t |> equal(lr, rd, slice(text, 0, 60))
    }
    to_log(LOG_INFO, "S3-COUNT {tag} {accepted + refused}/{length(texts)} accepted={accepted} refused={refused}\n")
}

[test(description = "every declaration input of test_c_parse_decl.das, and declarations whose `;` is missing before a `}`, `(` or `[`: the LR declaration entry's trees, cursors, typedef-name table and error equal the RD parser's")]
def test_lr_decl_equals_rd(t : T?) {
    var inscope texts <- [for (text in ROWS); text]
    compare(t, texts, "rows")
    var inscope msvc <- ["size_t n;"]
    compare(t, msvc, "msvc", true)
    var inscope type_args <- [for (text in TYPE_ARG_ROWS); text]
    compare(t, type_args, "type-arg")
    var inscope semi_words <- [for (text in SEMI_WORD_ROWS); text]
    compare(t, semi_words, "semi-words")
}

[test(description = "the nesting-bound inputs test_c_parse_decl.das builds: the LR declaration entry's result equals the RD parser's")]
def test_lr_decl_built_rows(t : T?) {
    var inscope texts <- built_rows()
    compare(t, texts, "built")
}

// parameter groups and parameter lists nested to the nesting bound, an attribute right after the
// innermost `(` whose argument is read at the bound: the level the `(` enters stands while it is read,
// and so do the levels of the groups around it - pointer groups, and a group whose `(` comes right
// before the attributed one; a parameter's `(` before a bad byte, a group whose level reaches the bound;
// and a record's and an enum's body whose `{` stands at the bound
def private attribute_depth_rows() : array<string> {
    var rows : array<string>
    rows |> reserve(60)
    for (n in range(124, 130)) {
        rows |> push("int f{repeat("(int (", n)}__attribute__((aligned(sizeof(int)))) x{repeat("))", n)};")
        rows |> push("int f{repeat("(int (", n)}__attribute__((aligned(sizeof(int)))) int y{repeat("))", n)};")
        rows |> push("int f(int {repeat("(*", n)}(__attribute__((aligned(sizeof(int)))) x){repeat(")", n)});")
        rows |> push("int f(int {repeat("(*", n)}(__attribute__((aligned(sizeof(int)))) int y){repeat(")", n)});")
        rows |> push("int f(int {repeat("(*", n)}((__attribute__((aligned(sizeof(int)))) x)){repeat(")", n)});")
        rows |> push("int f(int {repeat("(*", n)}(__attribute__((unused)) x){repeat(")", n)});")
        rows |> push("int f{repeat("(int (", n)}@ x{repeat("))", n)};")
        rows |> push("int f{repeat("(int (", n)}(@ x){repeat("))", n)};")
        rows |> push("int f{repeat("(int (", n)}struct S \{ int a; \} x{repeat("))", n)};")
        rows |> push("int f{repeat("(int (", n)}enum E \{ A \} x{repeat("))", n)};")
    }
    return <- rows
}

[test(description = "parameter groups and lists nested to the nesting bound with an attribute right after the innermost ( whose argument is read at the bound, inside parameter lists, inside pointer groups and right after a group's (, a parameter's ( before a bad byte and record and enum bodies at the bound: the LR declaration entry's result equals the RD parser's")]
def test_lr_decl_attribute_depth(t : T?) {
    var inscope texts <- attribute_depth_rows()
    compare(t, texts, "attribute-depth")
}

// parameter lists that fail after a parameter's name was read - after its declarator, inside its array
// size or attribute, in a statement expression's block or statement inside an array size, in a nested parameter
// list, in an old-style declaration list: the names the RD parser
// has bound by its error are kept in `prototype_bindings` (the side tables), so the LR reading binds them too
let private FAILED_PARAMETER_ROWS = fixed_array(
    "void f(int a, int b +);", "void f(int a +);", "void f(int a, int b, +);",
    "void f(int (*g)(int x, int y +), int z);", "void f(int (*g)(int x +));", "void f(int a[3 +]);",
    "void f(int a, int b __attribute__((aligned(+))));", "void f(int a, int (b) +);", "void f(int a, int *b +);",
    "void f(T T, int b +); T x;", "int f(a, b) int a; int b +; \{ return a; \}",
    "void h(int a[(\{ int q; q + ; \})]);", "void h(int a[(\{ int q; if (q) \{ int r; r + ; \} 0; \})]);",
    "void h(int (*p)(int b[(\{ int q; q + ; \})]), int c);", "void h(int a[(\{ int q; for (int i = 0; i < q; i +) ; 0; \})]);",
    "void h(int a[(\{ int q; while (q) q + ; 0; \})], int T);")

// a declarator's name against the attributes after it, `T` a typedef name: the input, clang 22.1.8's first
// diagnostic with `typedef int T ;` before the input (logs_db/s17, its column less that prefix's 16), and
// both parsers' answer, "" for a declaration they take; clang's error past the parser is
// test_c_types.das's `test_attribute_binding`
let private BINDING_ROWS = fixed_array(
    ("void f ( int T __attribute__((aligned(sizeof T))) ) ;", "1:45: expected parentheses around type name in sizeof expression", "error: t.c:1:45: expected parentheses around type name in sizeof expression"),
    ("void * f ( int T ) __attribute__((aligned(sizeof T))) ;", "1:49: expected parentheses around type name in sizeof expression", "error: t.c:1:49: expected parentheses around type name in sizeof expression"),
    ("void f(int T __attribute__((aligned(sizeof(T)))), T y);", "1:51: unknown type name 'T'", "error: t.c:1:51: expected a parameter declaration, got 'T'"),
    ("void f(int T __attribute__((x)) __attribute__((aligned(sizeof(T)))), T y);", "1:70: unknown type name 'T'", "error: t.c:1:70: expected a parameter declaration, got 'T'"),
    ("void f ( int n __attribute__((aligned(sizeof n))) ) ;", "1:46: use of undeclared identifier 'n'", ""),
    ("void f ( int n , char c __attribute__((aligned(sizeof n))) ) ;", "accepted", ""),
    ("void f(int T __attribute__((aligned(sizeof(T)))));", "accepted", ""),
    ("void f(int T __attribute__((x)) __attribute__((aligned(sizeof(T)))));", "accepted", ""),
    ("void f(int (*g)(int T __attribute__((aligned(sizeof(T))))), T z);", "accepted", ""))

[test(description = "a parameter's name binds after the attributes after its declarator, as clang binds it: an argument naming it reads the typedef, a later parameter reads the parameter - both parsers' answer, each row with clang's verdict")]
def test_lr_decl_binding_rows(t : T?) {
    for (row in BINDING_ROWS) {
        for (lr in [false, true]) {
            let got = decls(row._0, lr)
            if (empty(row._2)) {
                t |> success(!starts_with(got, "error:"), "{row._0} ({row._1}): {got}")
            } else {
                t |> success(starts_with(got, "{row._2}\n"), "{row._0} ({row._1}): {got}")
            }
        }
    }
}

[test(description = "parameter lists failing after a parameter's name - after its declarator, in its array size or attribute, in a nested list, in an old-style declaration list: the LR declaration entry's error and side tables, the prototype bindings among them, equal the RD parser's")]
def test_lr_decl_failed_parameter_lists(t : T?) {
    var inscope texts <- [for (text in FAILED_PARAMETER_ROWS); text]
    compare(t, texts, "failed-parameters")
}

// a parameter after one whose abstract declarator `()` or `(*)` closed its undecided bracket: the next parameter
// is read in the parameter list, not in a type name
let private CLOSED_BRACKET_ROWS = fixed_array(
    ("void f(int (), +);", "1:16: expected parameter declarator", "error: t.c:1:16: expected a parameter declaration, got '+'"),
    ("void f(int (*), +);", "1:17: expected parameter declarator", "error: t.c:1:17: expected a parameter declaration, got '+'"),
    ("void f(int (*)(), +);", "1:19: expected parameter declarator", "error: t.c:1:19: expected a parameter declaration, got '+'"))

// rows of an input, clang 22.1.8's first diagnostic (logs_s24) and both parsers' error line, "" for a declaration
// they take: the RD answer checked against it, the LR answer equal to the RD one byte for byte
def private clang_rows(t : T?; rows) {
    for (row in rows) {
        let rd = decls(row._0, false)
        let lr = decls(row._0, true)
        if (empty(row._2)) {
            t |> success(!starts_with(rd, "error:"), "{row._0} ({row._1}): {rd}")
        } else {
            t |> success(starts_with(rd, "{row._2}\n"), "{row._0} ({row._1}): {rd}")
        }
        t |> equal(lr, rd, row._0)
    }
}

// a `_Static_assert` whose condition is followed by neither `,` nor `)`: clang's `expected ','` where clang places the
// missing `,`, at the end of input of a whole unit too (a prefix's end closes the `)`), and after a condition whose type
// name ends in an empty parameter list, which closes its undecided `(`
let private STATIC_ASSERT_ROWS = fixed_array(
    ("_Static_assert(1;);", "1:17: expected ','", "error: t.c:1:17: expected ','"),
    ("_Static_assert(1;", "1:17: expected ','", "error: t.c:1:17: expected ','"),
    ("_Static_assert(1 2);", "1:17: expected ','", "error: t.c:1:17: expected ','"),
    ("_Static_assert(1 @);", "1:17: expected ','", "error: t.c:1:17: expected ','"),
    ("struct S \{ _Static_assert(1;); int a; \};", "1:28: expected ','", "error: t.c:1:28: expected ','"),
    ("_Static_assert(1, \"m\";);", "1:22: unexpected ';' before ')'", "error: t.c:1:22: unexpected ';' before ')'"),
    ("_Static_assert(1 + (2;));", "1:22: unexpected ';' before ')'", "error: t.c:1:22: unexpected ';' before ')'"),
    ("_Static_assert(1);", "accepted", ""),
    ("_Static_assert(1", "1:17: expected ','", "error: t.c:1:17: expected ','"),
    ("struct S \{ _Static_assert(1", "1:28: expected ','", "error: t.c:1:28: expected ','"),
    ("_Static_assert(1,", "1:18: expected string literal for diagnostic message in static_assert", "error: t.c:1:18: expected a string literal, got end of input"),
    ("_Static_assert(1, \"m\"", "1:22: expected ')'", "error: t.c:1:22: expected ')'"),
    ("_Static_assert(", "1:16: expected expression", "error: t.c:1:16: expected expression"),
    ("_Static_assert(sizeof(int ()) @);", "1:30: expected ','", "error: t.c:1:30: expected ','"),
    ("_Static_assert(sizeof(int ()) ;);", "1:30: expected ','", "error: t.c:1:30: expected ','"),
    ("_Static_assert(sizeof(int ());", "1:30: expected ','", "error: t.c:1:30: expected ','"))

[test(description = "a `_Static_assert` whose condition is followed by neither `,` nor `)`, the end of a whole unit's input included and a condition whose type name ends in an empty parameter list, is clang's `expected ','`: both parsers' answer, each row with clang's")]
def test_lr_decl_static_assert_rows(t : T?) {
    clang_rows(t, STATIC_ASSERT_ROWS)
}

// a storage class or function specifier in a declarator group or a parameter: a named declarator's `(` groups,
// where clang's `expected identifier or '('` is `expected a declarator`; a parameter's or type name's `(` before a
// specifier word opens a parameter list, whose parameter clang refuses a word in once its declarator is read - after
// the specifiers' own errors and the declarator's, before the token after it (`c_parameter_words_first`)
let private PARAMETER_WORD_ROWS = fixed_array(
    ("int (static x);", "1:6: expected identifier or '('", "error: t.c:1:6: expected a declarator, got 'static'"),
    ("int (typedef T);", "1:6: expected identifier or '('", "error: t.c:1:6: expected a declarator, got 'typedef'"),
    ("int (extern a), b;", "1:6: expected identifier or '('", "error: t.c:1:6: expected a declarator, got 'extern'"),
    ("int (register r);", "1:6: expected identifier or '('", "error: t.c:1:6: expected a declarator, got 'register'"),
    ("int (_Thread_local t);", "1:6: expected identifier or '('", "error: t.c:1:6: expected a declarator, got '_Thread_local'"),
    ("int (inline f)(void);", "1:6: expected identifier or '('", "error: t.c:1:6: expected a declarator, got 'inline'"),
    ("int (*(static p));", "1:8: expected identifier or '('", "error: t.c:1:8: expected a declarator, got 'static'"),
    ("struct S \{ int (static m); \};", "1:17: expected member name or ';' after declaration specifiers", "error: t.c:1:17: expected a declarator, got 'static'"),
    ("void f(int (extern a));", "1:13: invalid storage class specifier in function declarator", "error: t.c:1:13: expected 'register' as a parameter's storage class, got 'extern'"),
    ("void f(int (inline a));", "1:13: 'inline' can only appear on functions", "error: t.c:1:13: expected 'register' as a parameter's storage class, got 'inline'"),
    ("void f(int (_Thread_local a));", "1:13: '_Thread_local' is only allowed on variable declarations", "error: t.c:1:13: expected 'register' as a parameter's storage class, got '_Thread_local'"),
    ("void f(int (register a));", "1:22: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int", "error: t.c:1:22: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int"),
    ("void f(int (*(register a)));", "1:24: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int", "error: t.c:1:24: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int"),
    ("int n = (int (static))0;", "1:15: invalid storage class specifier in function declarator", "error: t.c:1:15: expected 'register' as a parameter's storage class, got 'static'"),
    ("int n = sizeof(int (static));", "1:21: invalid storage class specifier in function declarator", "error: t.c:1:21: expected 'register' as a parameter's storage class, got 'static'"),
    ("void f(int (static register a));", "1:20: cannot combine with previous 'static' declaration specifier", "error: t.c:1:20: expected a storage class that combines with those before it, got 'register'"),
    ("void f(int (inline static a));", "1:20: invalid storage class specifier in function declarator", "error: t.c:1:20: expected 'register' as a parameter's storage class, got 'static'"),
    ("int n = sizeof(int (static register));", "1:28: cannot combine with previous 'static' declaration specifier", "error: t.c:1:28: expected a storage class that combines with those before it, got 'register'"),
    ("void f(int (static @));", "1:13: invalid storage class specifier in function declarator", "error: t.c:1:13: expected 'register' as a parameter's storage class, got 'static'"),
    ("void f(static register int x);", "1:15: cannot combine with previous 'static' declaration specifier", "error: t.c:1:15: expected a storage class that combines with those before it, got 'register'"),
    ("void f(static int int x);", "1:19: cannot combine with previous 'int' declaration specifier", "error: t.c:1:19: expected a type specifier that combines with those before it, got 'int'"),
    ("void f(static int [3);", "1:21: expected ']'", "error: t.c:1:21: expected ']'"),
    ("void f(inline int [);", "1:20: expected expression", "error: t.c:1:20: expected expression"),
    ("void f(static int (*)(extern int y));", "1:23: invalid storage class specifier in function declarator", "error: t.c:1:23: expected 'register' as a parameter's storage class, got 'extern'"),
    ("void f(inline static int x);", "1:15: invalid storage class specifier in function declarator", "error: t.c:1:15: expected 'register' as a parameter's storage class, got 'static'"),
    ("void f(_Thread_local static int x);", "1:22: invalid storage class specifier in function declarator", "error: t.c:1:22: expected 'register' as a parameter's storage class, got 'static'"),
    ("void f(inline _Thread_local int x);", "1:15: '_Thread_local' is only allowed on variable declarations", "error: t.c:1:15: expected 'register' as a parameter's storage class, got '_Thread_local'"),
    ("void f(_Noreturn inline int x);", "1:18: 'inline' can only appear on functions", "error: t.c:1:18: expected 'register' as a parameter's storage class, got 'inline'"),
    ("void f(static int x @);", "1:8: invalid storage class specifier in function declarator", "error: t.c:1:8: expected 'register' as a parameter's storage class, got 'static'"),
    ("void f(static int x y);", "1:8: invalid storage class specifier in function declarator", "error: t.c:1:8: expected 'register' as a parameter's storage class, got 'static'"),
    ("void f(static int x = 1);", "1:8: invalid storage class specifier in function declarator", "error: t.c:1:8: expected 'register' as a parameter's storage class, got 'static'"),
    ("void f(static @);", "1:8: invalid storage class specifier in function declarator", "error: t.c:1:8: expected 'register' as a parameter's storage class, got 'static'"),
    ("void f(static const @);", "1:8: invalid storage class specifier in function declarator", "error: t.c:1:8: expected 'register' as a parameter's storage class, got 'static'"),
    ("void f(static __attribute__((unused)) @);", "1:8: invalid storage class specifier in function declarator", "error: t.c:1:8: expected 'register' as a parameter's storage class, got 'static'"),
    ("void f(static x);", "1:8: invalid storage class specifier in function declarator", "error: t.c:1:8: expected 'register' as a parameter's storage class, got 'static'"),
    ("void f(register register int x);", "accepted", ""),
    ("void f(register int x);", "accepted", ""))

[test(description = "a storage class or function specifier in a declarator group or a parameter: a group refuses it as a declarator, a parameter list's parameter refuses it once its declarator is read: both parsers' answer, each row with clang's")]
def test_lr_decl_parameter_word_rows(t : T?) {
    clang_rows(t, PARAMETER_WORD_ROWS)
}

[test(description = "a parameter after an abstract `()` or `(*)` declarator is read in the parameter list: both parsers' answer, each row with clang's")]
def test_lr_decl_closed_bracket_rows(t : T?) {
    clang_rows(t, CLOSED_BRACKET_ROWS)
}

// the steps of `script` over `text` - `d` a declaration, `e` an expression and its `;`, `(` a scope
// opened, `)` closed - read by the RD parser or, for the declarations, the LR grammar
def private steps(text, script : string; lr : bool) : string {
    var p : CLrParser
    opened(p.lexer.cp, text, false)
    var parts : array<string>
    for (step in script) {
        if (step == '(') {
            c_scope_open(p.lexer.cp)
        } elif (step == ')') {
            c_scope_close(p.lexer.cp)
        } elif (step == 'd') {
            let d = lr ? c_lr_declaration(p) : c_declaration(p.lexer.cp)
            parts |> push(p.lexer.cp.failed ? "error: {p.lexer.cp.err}" : c_tree_dump(p.lexer.cp.ast, d))
        } else {
            let e = c_expression(p.lexer.cp)
            if (!p.lexer.cp.failed && p.lexer.cp.unit.toks[p.lexer.cp.pos].kind == int(CTok.SEMI)) {
                p.lexer.cp.pos++
            }
            parts |> push(p.lexer.cp.failed ? "error: {p.lexer.cp.err}" : c_tree_dump(p.lexer.cp.ast, e))
        }
    }
    parts |> push(c_side_dump(p.lexer.cp))
    return join(parts, "\n")
}

[test(description = "the scope rows of test_c_parse_decl.das: a block-scope object or typedef shadowing `T` until its scope closes, the declared name ordinary from its declarator on - the expressions after each LR declaration read as after the RD parser's")]
def test_lr_decl_scopes(t : T?) {
    let cases = fixed_array(
        ("int T; T = 1; T b;", "(de)d"),
        ("typedef char T; T c; T d;", "(dd)d"),
        ("unsigned T; T = 3;", "(de"),
        ("T T; T = 6;", "(de"),
        ("int x = sizeof(T), T = 1; T = 2;", "(de"),
        ("int T = 1; T * 2;", "(d(e"))
    for (c in cases) {
        t |> equal(steps(c._0, c._1, true), steps(c._0, c._1, false), c._0)
    }
}

// a type-argument attribute holding a bad byte or not closed, whose argument the attribute's error
// path reads as a type name: well formed, malformed, with a typedef name, and with a tag
// a declaration the declaration entry reads whose `;` is missing before a `}`, `(` or `[` the scan took: the entry's
// words, `at end of declaration`, in both parsers
let private SEMI_WORD_ROWS = fixed_array("int x = 1 \};", "int x = sizeof(int) \};", "int x = sizeof(int ()) \};", "int x \};",
    "int x = \{1\} [2];", "int x = \{1\} (2);", "int x = sizeof(int)\n[1];")

let private TYPE_ARG_ROWS = fixed_array(
    "int x __attribute__((vec_type_hint(int), @));", "int x __attribute__((vec_type_hint(int @)));",
    "int x __attribute__((vec_type_hint(T *), @));", "int x __attribute__((preferred_type(struct S), @));",
    "int x __attribute__((vec_type_hint(@)));", "int x __attribute__((vec_type_hint(int)", "int x __attribute__((vec_type_hint(",
    "int x __attribute__((vec_type_hint(int (*)(int)), @));", "int x __attribute__((vec_type_hint(T T), @));")

// the inputs read through the preprocessor: the `#embed` declarations of test_c_inits.das and their
// neighbours - `hi.bin` holds "hi!", `one.bin` "h" - and pragma annotations among the specifiers
let private EMBED_ROWS = fixed_array(
    "unsigned char a[] = \{\n#embed \"hi.bin\"\n\};\n",
    "char e[4] = \{\n#embed \"hi.bin\"\n,\};\n",
    "unsigned char d[] = \{\n#embed \"one.bin\"\n\};\n",
    "signed char k[] = \{\n#embed \"hi.bin\" limit(1)\n\};\n",
    "int h = \{\n#embed \"one.bin\"\n\};\n",
    "unsigned char c[] = \{\n#embed \"hi.bin\"\n, 7\};\n",
    "int s[] = \{\n#embed \"hi.bin\" limit(1) suffix(+1)\n\};\n",
    "int s[] = \{\n#embed \"hi.bin\" suffix(+1)\n\};\n",
    "int s[] = \{ 1,\n#embed \"hi.bin\"\n, 2 \};\n",
    "int s[] = \{ [0] =\n#embed \"hi.bin\"\n\};\n",
    "int s[] = \{ x:\n#embed \"one.bin\"\n\};\n",
    "int s[] = \{\n#embed \"hi.bin\" prefix(0,)\n\};\n",
    "char s[2][3] = \{ \{\n#embed \"hi.bin\"\n\}, \{\n#embed \"one.bin\"\n\} \};\n",
    "int n = (int[])\{\n#embed \"hi.bin\"\n\}[1];\n",
    "int s[] = \{\n#embed \"empty.bin\" if_empty(7)\n\};\n",
    "int s[] =\n#embed \"one.bin\"\n;\n",
    "int _Pragma(\"pack(1)\") x;",
    "_Pragma(\"pack(push, 2)\") int x;",
    "void f(int _Pragma(\"pack(1)\") a);",
    "void f(_Pragma(\"pack(1)\"));",
    "int x _Pragma(\"pack(1)\");",
    "_Pragma(\"pack(1)\") __extension__ int x;",
    "__extension__ _Pragma(\"pack(1)\") int x;",
    "_Pragma(\"pack(1)\") _Static_assert(1, \"\");",
    "int _Pragma(\"STDC FP_CONTRACT ON\") x;",
    "_Pragma(\"pack(1)\");",
    "const _Pragma(\"pack(pop)\") _Pragma(\"pack(4)\") int y, *z;",
    "void f(int a, _Pragma(\"pack(2)\") char b);",
    "int _Pragma(\"pack(1)\") (x);",
    "int _Pragma(\"pack(1)\") __attribute__((unused)) x;",
    "int f(void _Pragma(\"pack(1)\"));",
    "int _Pragma(\"pack(1)\")",
    "_Static_assert(1, \"m\") _Pragma(\"pack(1)\")",
    "#define P _Pragma(\"pack(1)\")\nint x P;",
    "struct S \{ _Pragma(\"pack(1)\") int a; _Pragma(\"pack(pop)\") \} s;",
    "struct S \{ int _Pragma(\"pack(1)\") a; \} s;",
    "struct S \{ _Pragma(\"STDC FP_CONTRACT ON\") int a; \} s;",
    "struct S \{\n#pragma options align=packed\nint a; \} s;",
    "struct S \{\n#pragma ms_struct on\nint a; \} s;",
    "struct S \{ int a; _Pragma(\"clang loop unroll(enable)\") \} s;",
    "struct S \{ int a, b _Pragma(\"pack(1)\"); \} s;",
    "struct S \{ int a\n#embed \"one.bin\"\n; \} s;")

// the declarations of `text` read with the `#embed` files of `EMBED_ROWS` by the RD parser or the LR grammar
def private embed_decls(text : string; lr : bool) : string {
    var mem = new PpMemoryProvider()
    mem->add("t.c", text)
    mem->add("hi.bin", "hi!")
    mem->add("one.bin", "h")
    mem->add("empty.bin", "")
    var p : CLrParser
    c_parser_open_source(p.lexer.cp, mem, "t.c", array<string>(), array<string>())
    var parts : array<string>
    while (!p.lexer.cp.failed && p.lexer.cp.unit.toks[p.lexer.cp.pos].kind != int(CTok.EOF)) {
        let d = lr ? c_lr_declaration(p) : c_declaration(p.lexer.cp)
        if (!p.lexer.cp.failed) {
            parts |> push("pos={p.lexer.cp.pos} depth={p.lexer.cp.depth}\n{c_tree_dump(p.lexer.cp.ast, d)}")
        }
    }
    let side = c_side_dump(p.lexer.cp)
    return p.lexer.cp.failed ? "error: {p.lexer.cp.err}\n{side}" : "{join(parts, "\n")}\n{side}"
}

[test(description = "#embed byte lists as initializer list items and pragma annotations among specifiers, read through the preprocessor: the LR declaration entry's trees, cursors, side tables and errors equal the RD parser's")]
def test_lr_decl_embed(t : T?) {
    var accepted = 0
    var refused = 0
    for (text in EMBED_ROWS) {
        let rd = embed_decls(text, false)
        let lr = embed_decls(text, true)
        if (rd == lr) {
            if (starts_with(rd, "error:")) {
                refused++
            } else {
                accepted++
            }
        } else {
            to_log(LOG_INFO, "S3-DIFF {slice(text, 0, 60)}\n  rd: {slice(replace(rd, "\n", " | "), 0, 300)}\n  lr: {slice(replace(lr, "\n", " | "), 0, 300)}\n")
        }
        t |> equal(lr, rd, text)
    }
    to_log(LOG_INFO, "S3-COUNT embed {accepted + refused}/{length(EMBED_ROWS)} accepted={accepted} refused={refused}\n")
}

// the heap blocks and strings one LR parse of `text` allocates, and whether it read the declaration
def private lr_allocations(text : string) : tuple<heap : int; strings : int; read : bool> {
    var p : CLrParser
    opened(p.lexer.cp, text, false)
    let heap = int(heap_allocation_count())
    let strings = int(string_heap_allocation_count())
    let d = c_lr_declaration(p)
    return (heap = int(heap_allocation_count()) - heap, strings = int(string_heap_allocation_count()) - strings, read = !p.lexer.cp.failed && d >= 0)
}

[test(description = "the heap blocks and strings one LR parse of a 2000-declarator declaration, a 2000-enumerator enum and a 2000-member struct allocates, logged; each read")]
def test_lr_decl_allocations(t : T?) {
    let declarators = build_string() $(var w) {
        w |> write("int x0")
        for (i in range(1, 2000)) {
            w |> write(", *x{i}[{i}]")
        }
        w |> write(";")
    }
    let enumerators = build_string() $(var w) {
        w |> write("enum E \{ A0")
        for (i in range(1, 2000)) {
            w |> write(", A{i} = A{i - 1} + 1")
        }
        w |> write(" \} e;")
    }
    let members = build_string() $(var w) {
        w |> write("struct S \{")
        for (i in range(2000)) {
            w |> write(" int m{i} : 3;")
        }
        w |> write(" \} s;")
    }
    for (text in fixed_array(declarators, enumerators, members)) {
        let a = lr_allocations(text)
        to_log(LOG_INFO, "S4B-ALLOC {slice(text, 0, 12)} heap={a.heap} strings={a.strings}\n")
        t |> success(a.read, slice(text, 0, 40))
    }
}

// inputs cut where a prefix ends (`c_parse_prefix`): the constructs the end closes
let private PREFIX_ROWS = fixed_array(
    "int x", "int x, y", "int a[3", "int a[3][", "int f(int a", "int f(int a,", "int x = (1", "int x = f(1",
    "int x = f(1,", "int x = a[1", "int x = \{1", "int x = \{1,", "int x = \{ \{1", "struct S \{ int a", "struct S \{ int a;",
    "enum E \{ A", "enum E \{ A,", "int x = sizeof(int", "int (*fp)(int", "int x;", "int x =", "int x = (", "int x = f(",
    "int a[", "int x = \{", "enum E \{", "int x = a[", "struct S \{", "int f(", "int x = a +", "int x = a * b + c *",
    "int x = a ?", "int x = a ? b :", "int x = (int)", "int x = sizeof", "int x = -", "int x = a, y = b", "int x = a + -",
    "int x = f(a, b", "int x = a[1] +", "int x = (a +", "int x = a ? b : c +", "int x = a || b &&", "int x = (int",
    "struct S \{ int a : 3", "int x = \{ .a =", "int x = a.", "int x = a->", "_Static_assert(1",
    "int x = sizeof(", "int x = ++", "int x = a++", "int x = !a +", "int x = a = b +", "int x = (int)a +", "int (*fp)(int,",
    "int a[2][3", "int x = \{ \{1, 2\},", "typedef int T; T x = (T)", "int x = (int *", "int x = (int (*)(int)",
    "int x = \{ [1", "int x = \{ \{ [1", "int x = \{ .a", "int x = \{ [1][2", "int x = \{ [1 ... 2",
    "int f(void) \{", "int f(void) \{ int i;", "int f(void) \{ i;", "int f(void) \{ int i; i = 1;", "int f(void) \{ if (1) \{\}",
    "int f(void) \{ if (1)", "int f(void) \{ \{", "int f(void) \{ while (1)", "int f(void) \{ x:", "int f(void) \{ do",
    "int f(void) \{ for (;;)", "int f(void) \{ switch (1) case 1:", "int f(void) \{ if (1) ; else", "int f(void) \{ return",
    "int f(void) \{ x =", "int f(void) \{ do x; while (1",
    "int f(void) \{ int g", "int f(void) \{ int i = 0; int g(int *p)", "int f(void) \{ int a[] = \{", "int f(void) \{ struct S \{ int a", "typedef", "static", "const", "typedef int", "int f(void) \{ typedef")

// every node with a depth as `kind@tok:depth`, sorted
def private depth_dump(ast : CAst) : string {
    var words <- [for (n in ast.nodes); "{n.kind}@{n.tok}:{n.depth}"; where n.depth > 0]
    sort(words)
    return join(words, " ")
}

// `text` read as a prefix by the RD parser or the LR grammar, one declaration in `decls`' form or
// the `whole` unit, with every node's depth
def private prefix_decls(text : string; lr : bool; whole : bool = false) : string {
    var p : CLrParser
    opened(p.lexer.cp, text, false)
    p.lexer.cp.prefix = true
    let d = (whole ? (lr ? c_lr_unit(p) : c_unit(p.lexer.cp))
        : lr ? c_lr_declaration(p) : c_declaration(p.lexer.cp))
    let side = c_side_dump(p.lexer.cp)
    return (p.lexer.cp.failed ? "error: {p.lexer.cp.err}\n{side}"
        : "pos={p.lexer.cp.pos}\n{c_tree_dump(p.lexer.cp.ast, d)}\n{depth_dump(p.lexer.cp.ast)}\n{side}")
}

[test(description = "declarations read as a prefix the end closes: the LR entry equals the RD parser - the tree, each node's depth, the open nodes, the cursor and the side tables")]
def test_lr_decl_prefix(t : T?) {
    var equal_rows = 0
    var refused = 0
    for (text in PREFIX_ROWS) {
        let rd = prefix_decls(text, false)
        let lr = prefix_decls(text, true)
        refused += starts_with(rd, "error: ") ? 1 : 0
        if (rd == lr) {
            equal_rows++
        } else {
            to_log(LOG_INFO, "S5-PREFIX-DIFF {text}\n  rd: {replace(rd, "\n", " | ")}\n  lr: {replace(lr, "\n", " | ")}\n")
        }
        t |> success(rd == lr, text)
    }
    to_log(LOG_INFO, "S5-COUNT prefix {equal_rows}/{length(PREFIX_ROWS)} accepted={length(PREFIX_ROWS) - refused} refused={refused}\n")
}

// a member chain `k` nodes deep
def private chain(k : int) : string => "p{repeat("->n", k - 1)}"

// cut declarations, each with the place the depth refusal stands at, another error whole, or "CALL@tok:depth" of
// the open call where it is taken
def private depth_rows() : array<tuple<string; string>> {
    var rows <- [
        ("int x = {chain(510)} +", "CALL@1023:511"), ("int x = {chain(511)} +", "CALL@1025:512"), ("int x = {chain(512)} +", "1:1545"),
        ("int x = {chain(510)} ?", "CALL@1023:511"), ("int x = {chain(511)} ?", "CALL@1025:512"), ("int x = {chain(512)} ?", "1:1545"),
        // each operand of the call counts, whichever joins last
        ("int x = a + b[1] *", "CALL@10:3"), ("int x = (a + {chain(511)} *", "1:9"), ("int x = (a || {chain(511)} && c |", "1:9"),
        ("int x = a || a && a | a ^ a & {chain(512)} == a < a << a + a *", "1:1585"),
        ("int x = {chain(512)} || a && a | a ^ a & a == a < a << a + a *", "1:1585"),
        ("int x = a || a && a | a ^ a & a == a < a << a + a *", "CALL@23:2"),
        // a node over the call, at its own place
        ("int x = (a+{chain(510)} +", "1:9"), ("int x = {repeat("(", 100)}{chain(500)} +", "1:97"), ("int x = (a, {chain(511)} +", "1:11"),
        ("int x = (a, {chain(510)} +", "1:9"), ("int x = c = {chain(511)} +", "1:11"), ("int x = c += {chain(511)} *", "1:11"),
        ("int x = c ? b : {chain(511)} +", "1:9"), ("int x = c ? b : {chain(510)} +", "CALL@1027:511"),
        ("int x = c ? b : {chain(511)} ?", "1:9"), ("int x = c ? b : {chain(512)} ?", "1:1553"),
        // another token wanted after the call
        ("int x = c ? {chain(512)} +", "1:1549"), ("int x = c ? a +", "1:16: expected ':'"), ("int x[] = \{ [{chain(512)} +", "1:1550"),
        ("int x[] = \{ [1 ... {chain(512)} +", "1:1556"), ("int x __attribute__((aligned({chain(512)} +", "1:1566"),
        ("int x __attribute__((aligned({chain(511)} +", "1:1563: expected ')'"),
        // an operation reduced before the cut
        ("int x = {chain(511)} * q +", "1:1546"), ("int x = {chain(512)} * q +", "1:1544"),
        ("int x = a{repeat(" + a", 511)} +", "1:2056"), ("int x = a{repeat(" + a", 511)} *", "CALL@1027:512"),
        // a deep operand outside the call, and the count started again in an initializer list
        ("int x = f({chain(511)}, b +", "CALL@1029:2"), ("int x = f({chain(512)}, b +", "1:9"), ("int x = f((T)\{ {chain(511)} +", "CALL@1031:512"),
        // no call holding an operand is made
        ("int x = {chain(512)} + -", "1:1547: expected expression"), ("int x = {chain(512)} + (T)", "1:1549: expected expression"),
        ("int x = {chain(512)} + sizeof", "1:1552: expected expression"), ("int x = {chain(511)} + (", "CALL@1026:1"),
        ("int x = {chain(512)} + (", "1:1544"), ("int x = {chain(512)}(", "1:9"), ("int x = {chain(512)}[", "1:9"),
        ("int x = {chain(512)} + 1e", "1:1547: exponent has no digits"),
        // each place an expression stands in
        ("int x[] = \{ {chain(512)} +", "1:1549"), ("struct S x = \{ .a = {chain(512)} +", "1:1557"), ("int a[{chain(512)} +", "1:1543"),
        ("int f(int a[{chain(512)} +", "1:1549"), ("struct S \{ int a : {chain(512)} +", "1:1556"), ("enum E \{ A = {chain(512)} +", "1:1550"),
        ("_Static_assert({chain(512)} +", "1:1552"), ("typeof({chain(512)} +", "1:1544"), ("_Alignas({chain(512)} +", "1:1546"),
        ("int x = b +c, y = {chain(512)} +", "1:1555"),
        // short ones
        ("int x = a + b * c +", "CALL@9:4"), ("int x = f(g(a +", "CALL@9:2"), ("int x = c ? b : d +", "CALL@9:2"),
        ("int x = (T)a +", "CALL@8:3"), ("int x = (a, b +", "CALL@8:2")]
    let ops = fixed_array("*", "/", "%", "+", "-", "<<", ">>", "<", ">", "<=", ">=", "==", "!=", "&", "^", "|", "&&", "||")
    rows |> reserve(length(rows) + length(ops))
    for (op in ops) {
        rows |> push(("int x = {chain(512)} {op}", "1:{1544 + length(op)}"))
    }
    return <- rows
}

// cut units, in `depth_rows`' form, `zz`'s 908 nodes deep, then complete ones
def private depth_unit_rows() : array<tuple<string; string>> {
    let f = "int f(int c) \{ "
    var rows <- [
        ("{f}asm goto(\"nop\" : : : : l); l: c = {chain(512)} +", "1:20: asm goto is not parsed"),
        ("{f}c = {chain(509)} + (\{ {chain(511)} +", "CALL@2051:512"),
        ("int f(struct N *p) \{ return {repeat("(1+", 253)}zz{repeat("->n", 400)} +", "1:622"),
        ("int f(struct N *p) \{ return {chain(511)}->v + 1; \}", "1:1564"),
        ("int f(struct N *p) \{ return {repeat("(1+", 250)}{chain(511)}->v + 1{repeat(")", 250)}; \}", "1:778"),
        ("int f(int c) \{ switch (c) \{ case {repeat("1 + ", 512)}1: ; \} \}", "1:2080")]
    let sites = fixed_array("switch (c) \{ case ", "switch (c) \{ case 1 ... ", "c = __builtin_va_arg(", "for (", "for (; ", "for (;; ",
        "for (int i = ", "if (", "switch (", "do c; while (", "l: ", "return ", "c = (\{ ", "asm(\"\" : \"=r\"(", "asm(\"\" : : \"r\"(")
    rows |> reserve(length(rows) + length(sites) + 1)
    for (site in sites) {
        rows |> push(("{f}{site}{chain(512)} +", "1:{length(f) + length(site) + 1537}"))
    }
    rows |> push(("int f(a) int a; \{ return {chain(512)} +", "1:1562"))
    return <- rows
}

def private check_depth_rows(t : T?; rows : array<tuple<string; string>>; whole : bool) {
    let refusal = "an expression deeper than 512 levels is not converted (a converter limit: clang accepts it)"
    for (row in rows) {
        let rd = prefix_decls(row._0, false, whole)
        let name = length(row._0) > 60 ? "{slice(row._0, 0, 60)}.. {length(row._0)}" : row._0
        if (starts_with(row._1, "CALL")) {
            t |> success(find(rd, " {row._1} ") >= 0 || find(rd, "\n{row._1} ") >= 0, "{name}: {row._1}")
        } else {
            let want = find(row._1, ": ") >= 0 ? row._1 : "{row._1}: {refusal}"
            t |> equal("error: t.c:{want}", slice(rd, 0, find(rd, "\n")), name)
        }
        t |> success(prefix_decls(row._0, true, whole) == rd, "{name}: the LR grammar")
    }
}

[test(description = "the depth of the open call a prefix's end makes of the waiting operands: 512 taken and 513 refused at the end, a node over it refused at its own place, in both parsers alike, each node's depth and the open nodes included")]
def test_prefix_cut_depth(t : T?) {
    var inscope rows <- depth_rows()
    check_depth_rows(t, rows, false)
}

[test(description = "as `test_prefix_cut_depth`, in a function's body: every statement that holds an expression, a tree 908 nodes deep, and complete expressions past the bound")]
def test_prefix_cut_depth_units(t : T?) {
    var inscope rows <- depth_unit_rows()
    check_depth_rows(t, rows, true)
}

// the reading of the unit `text` and of its prefix (`c_reading_dump`)
def private unit_reading(text : string; lr : bool) : string {
    var p : CParser
    var mem = new PpMemoryProvider()
    mem->add("t.c", text)
    c_parser_open_source(p, mem, "t.c", array<string>(), array<string>())
    let u = lr ? c_lr_unit_of(p) : c_unit(p)
    return c_reading_dump(p, u, false) $(var q) => lr ? c_lr_unit_of(q) : c_unit(q)
}

[test(description = "a unit whose prefix is refused for its depth, at the end of the text, a parenthesis or a macro's token: no prefix tree, and the LR grammar's reading equals the RD parser's, the open nodes left by the refused prefix included")]
def test_prefix_depth_reading(t : T?) {
    for (row in [("int x = {chain(512)} + @;", "1:1548"), ("int x = {chain(512)} ? @;", "1:1548"), ("int x = {chain(512)}( @;", "1:9"),
            ("int x = ({chain(511)} + @;", "1:9"), ("int a[{chain(512)} + @];", "1:1547"),
            ("#define OPEN (a +\n#define D {chain(510)}\nint x = OPEN D + @;", "3:9")]) {
        let rd = unit_reading(row._0, false)
        let name = "{slice(row._0, 0, 12)}.. {row._1}"
        t |> success(find(rd, "prefix:\nnone\nerror: t.c:{row._1}: an expression deeper") >= 0, name)
        t |> success(unit_reading(row._0, true) == rd, "{name}: the LR grammar")
    }
}
