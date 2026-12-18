options gen2
options stack = 262144
require dastest/testing_boost public
require strings
require daslib/strings_boost
require daslib/fio
require ../c_parser.das
require _preprocessed_headers

//! `frontend/c_parser.das`, its records, enums, function definitions and units: every member,
//! bit-field, enumerator and definition form as a dumped tree, the tag and enumerator scopes, the
//! old-style declaration list, the scope a body is read in, the
//! file-scope forms, every refusal and malformed input as a located error, the nesting bound of the
//! new recursive forms, and a unit of preprocessed headers and a program parsed with no allocation
//! per token.

// a parser over `text`, read for the msvc target when `msvc`, with `T` a typedef name
def private opened(var p : CParser; text : string; msvc : bool = false) {
    c_parser_open_text(p, text, "t.c", msvc)
    c_declare(p, c_symbol(p.unit, "T"), CBinding.TYPEDEF)
}

// the external declarations of the unit `text`, read for the msvc target when `msvc`, each tree and a blank
// between them, or `error: <message>`; `T` is a typedef name before the first
def private unit(text : string; msvc : bool = false) : string {
    var p : CParser
    opened(p, text, msvc)
    let u = c_unit(p)
    return "error: {p.err}" if (p.failed)
    var parts : array<string>
    var at = p.ast.nodes[u].a
    while (at >= 0) {
        parts |> push(c_dump(p.ast, p.unit, at))
        at = p.ast.nodes[at].next
    }
    return join(parts, " ")
}

// the next declaration of `p` as a tree, or `error: <message>`
def private next_decl(var p : CParser) : string {
    let d = c_declaration(p)
    return p.failed ? "error: {p.err}" : c_dump(p.ast, p.unit, d)
}

[test(description = "struct and union bodies: member declarators, bit-fields named, unnamed and zero-width, anonymous members, nested definitions, forward and incomplete tags, a flexible array member, function pointer members, an empty body, `;` and `_Static_assert` among the members")]
def test_records(t : T?) {
    t |> run("members, several declarators, a union") @(t : T?) {
        t |> equal(unit("struct S \{ int a; char *b, c[3]; \} s; union U \{ int i; float f; \};"),
                   "(decl 0 [(record struct S 1 [(member_decl 0 [(spec int)] [(member (d_name a) -)]) (member_decl 0 [(spec char)] [(member (d_pointer (d_name b) []) -) (member (d_array 0 (d_name c) (int 3) []) -)])])] [(init_decl (d_name s) - -)]) (decl 0 [(record union U 1 [(member_decl 0 [(spec int)] [(member (d_name i) -)]) (member_decl 0 [(spec float)] [(member (d_name f) -)])])] [])")
    }
    t |> run("bit-fields: named, unnamed, zero-width") @(t : T?) {
        // the last member's `;` missing before the `}`: clang warns and takes the member
        t |> equal(unit("struct S \{ int a \}; struct T \{ int a; __extension__ int b, c \} t;"),
                   "(decl 0 [(record struct S 1 [(member_decl 0 [(spec int)] [(member (d_name a) -)])])] []) (decl 0 [(record struct T 1 [(member_decl 0 [(spec int)] [(member (d_name a) -)]) (member_decl 1 [(spec int)] [(member (d_name b) -) (member (d_name c) -)])])] [(init_decl (d_name t) - -)])")
        t |> equal(unit("struct B \{ unsigned a : 3, : 0; int : 2; signed b : 1; \};"),
                   "(decl 0 [(record struct B 1 [(member_decl 0 [(spec unsigned)] [(member (d_name a) (int 3)) (member - (int 0))]) (member_decl 0 [(spec int)] [(member - (int 2))]) (member_decl 0 [(spec signed)] [(member (d_name b) (int 1))])])] [])")
    }
    t |> run("anonymous members, a nested definition, `__extension__` before a member") @(t : T?) {
        t |> equal(unit("struct O \{ struct I \{ int x; \} i; union \{ int u; \}; __extension__ struct \{ int y; \}; \};"),
                   "(decl 0 [(record struct O 1 [(member_decl 0 [(record struct I 1 [(member_decl 0 [(spec int)] [(member (d_name x) -)])])] [(member (d_name i) -)]) (member_decl 0 [(record union - 1 [(member_decl 0 [(spec int)] [(member (d_name u) -)])])] []) (member_decl 1 [(record struct - 1 [(member_decl 0 [(spec int)] [(member (d_name y) -)])])] [])])] [])")
    }
    t |> run("a named member placed at its declarator, an unnamed bit-field at its colon") @(t : T?) {
        var p : CParser
        opened(p, "struct S \{ int *p; unsigned :0; \};")
        let u = c_unit(p)
        t |> equal(c_dump(p.ast, p.unit, p.ast.nodes[u].a, true),
                   "(decl@1:1 0 [(record@1:1 struct S 1 [(member_decl@1:12 0 [(spec@1:12 int)] [(member@1:16 (d_pointer@1:16 (d_name@1:17 p) []) -)]) (member_decl@1:20 0 [(spec@1:20 unsigned)] [(member@1:29 - (int@1:30 0))])])] [])")
    }
    t |> run("forward and incomplete tags, a flexible array member, a function pointer member, an empty body") @(t : T?) {
        t |> equal(unit("struct F; struct F *p; union U;"), "(decl 0 [(record struct F 0 [])] []) (decl 0 [(record struct F 0 [])] [(init_decl (d_pointer (d_name p) []) - -)]) (decl 0 [(record union U 0 [])] [])")
        t |> equal(unit("struct V \{ int n; int a[]; \};"), "(decl 0 [(record struct V 1 [(member_decl 0 [(spec int)] [(member (d_name n) -)]) (member_decl 0 [(spec int)] [(member (d_array 0 (d_name a) - []) -)])])] [])")
        t |> equal(unit("struct C \{ int (*cb)(T, int); \};"),
                   "(decl 0 [(record struct C 1 [(member_decl 0 [(spec int)] [(member (d_function 0 (d_paren (d_pointer (d_name cb) []) []) [(param [(typedef_name T)] -) (param [(spec int)] -)]) -)])])] [])")
        t |> equal(unit("struct E \{\};"), "(decl 0 [(record struct E 1 [])] [])")
    t |> equal(unit("struct P \{ __attribute__((packed)); int x; \};"),
               "(decl 0 [(record struct P 1 [(member_decl 0 [(attribute __attribute__((packed)))] []) (member_decl 0 [(spec int)] [(member (d_name x) -)])])] [])")
    }
    t |> run("`;` alone and `_Static_assert` among the members") @(t : T?) {
        t |> equal(unit("struct A \{ ; int a; _Static_assert(1, \"x\"); \};"),
                   "(decl 0 [(record struct A 1 [(member_decl 0 [(spec int)] [(member (d_name a) -)]) (static_assert (int 1) (string \"x\"))])] [])")
    }
}

[test(description = "attributes on a record and its members are kept as nodes: after the keyword, after the body, before a later member declarator and after a member, a bit-field's included; several in a row keep their order")]
def test_record_attributes(t : T?) {
    t |> equal(unit("struct __attribute__((packed)) P \{ int a __attribute__((aligned(8))), __attribute__((x)) b; \} __attribute__((aligned(16)));"),
               "(decl 0 [(record struct P 1 [(member_decl 0 [(spec int)] [(member (d_name a) - [(attribute __attribute__((aligned(8))))]) (member (d_name b) - [(attribute __attribute__((x)))])])] [(attribute __attribute__((packed))) (attribute __attribute__((aligned(16))))])] [])")
    t |> equal(unit("struct Q \{ int a : 3 __attribute__((packed)); \} __attribute__((packed)) __attribute__((aligned(4))) q;"),
               "(decl 0 [(record struct Q 1 [(member_decl 0 [(spec int)] [(member (d_name a) (int 3) [(attribute __attribute__((packed)))])])] [(attribute __attribute__((packed))) (attribute __attribute__((aligned(4))))])] [(init_decl (d_name q) - -)])")
    t |> equal(unit("struct __attribute__((a)) __attribute__((b)) R \{ int x, __attribute__((c)) __attribute__((d)) y __attribute__((e)); \} __attribute__((f));"),
               "(decl 0 [(record struct R 1 [(member_decl 0 [(spec int)] [(member (d_name x) -) (member (d_name y) - [(attribute __attribute__((c))) (attribute __attribute__((d))) (attribute __attribute__((e)))])])] [(attribute __attribute__((a))) (attribute __attribute__((b))) (attribute __attribute__((f)))])] [])")
}

[test(description = "enum bodies: enumerators with and without constant expressions, a trailing comma, attributes on the enum and an enumerator; each enumerator an ordinary identifier from the end of its own definition on")]
def test_enums(t : T?) {
    t |> run("enumerators, values, a trailing comma") @(t : T?) {
        t |> equal(unit("enum E \{ A, B = 2, C = B + 1, \} e;"),
                   "(decl 0 [(enum E 1 [(enumerator A -) (enumerator B (int 2)) (enumerator C (binary + (ident B) (int 1)))])] [(init_decl (d_name e) - -)])")
        t |> equal(unit("enum \{ X \};"), "(decl 0 [(enum - 1 [(enumerator X -)])] [])")
        t |> equal(unit("enum E; enum E e;"), "(decl 0 [(enum E 0 [])] []) (decl 0 [(enum E 0 [])] [(init_decl (d_name e) - -)])")
    }
    t |> run("attributes after the keyword, after the body and after an enumerator's name") @(t : T?) {
        t |> equal(unit("enum __attribute__((packed)) E \{ A __attribute__((deprecated)) = 1, B \} __attribute__((aligned(4)));"),
                   "(decl 0 [(enum E 1 [(enumerator A (int 1) [(attribute __attribute__((deprecated)))]) (enumerator B -)] [(attribute __attribute__((packed))) (attribute __attribute__((aligned(4))))])] [])")
    }
    t |> run("an enumerator shadows a typedef name after its own value: `enum \{ T = sizeof(T) \}` in a block reads the type, the next use the constant; in the typedef's own scope it is clang's redefinition") @(t : T?) {
        t |> equal(unit("void f(void) \{ enum \{ T = sizeof(T), U = T \}; int x = T; \}"),
                   "(func_def 0 [(spec void)] (init_decl (d_function 0 (d_name f) [(param [(spec void)] -)]) - -) [] (compound [(decl 0 [(enum - 1 [(enumerator T (sizeof_type (type_name [(typedef_name T)] -))) (enumerator U (ident T))])] []) (decl 0 [(spec int)] [(init_decl (d_name x) (ident T) -)])]))")
        t |> equal(unit("enum \{ T = sizeof(T), U = T \}; int x = T;"), "error: t.c:1:8: redefinition of 'T'")
    }
}

[test(description = "tag and enumerator scopes: a tag binds nothing in the ordinary name space, a record body opens no scope, a tag defined in a parameter list, and the probe's cases s1, f10 and f13")]
def test_scopes(t : T?) {
    t |> run("s1 `struct s1 \{ T T; int z; \};`: a member named as the typedef binds nothing") @(t : T?) {
        t |> equal(unit("struct s1 \{ T T; int z; \}; T after;"),
                   "(decl 0 [(record struct s1 1 [(member_decl 0 [(typedef_name T)] [(member (d_name T) -)]) (member_decl 0 [(spec int)] [(member (d_name z) -)])])] []) (decl 0 [(typedef_name T)] [(init_decl (d_name after) - -)])")
    }
    t |> run("f10 `\{ enum \{ T = 5 \}; int q = T; \}`: an enumerator in a block shadows the typedef until the block closes") @(t : T?) {
        var p : CParser
        opened(p, "enum \{ T = 5 \}; int q = T; T r;")
        c_scope_open(p)
        t |> equal(next_decl(p), "(decl 0 [(enum - 1 [(enumerator T (int 5))])] [])")
        t |> equal(next_decl(p), "(decl 0 [(spec int)] [(init_decl (d_name q) (ident T) -)])")
        c_scope_close(p)
        t |> equal(next_decl(p), "(decl 0 [(typedef_name T)] [(init_decl (d_name r) - -)])")
    }
    t |> run("f13 `\{ struct T \{ int a; \} s; T t; \}`: a tag named as the typedef leaves it a type") @(t : T?) {
        var p : CParser
        opened(p, "struct T \{ int a; \} s; T t;")
        c_scope_open(p)
        t |> equal(next_decl(p), "(decl 0 [(record struct T 1 [(member_decl 0 [(spec int)] [(member (d_name a) -)])])] [(init_decl (d_name s) - -)])")
        t |> equal(next_decl(p), "(decl 0 [(typedef_name T)] [(init_decl (d_name t) - -)])")
    }
    t |> run("an enumerator of a member's enum binds in the scope around the record") @(t : T?) {
        t |> equal(unit("struct S \{ enum \{ U \} e; \} s; int x = U;"),
                   "(decl 0 [(record struct S 1 [(member_decl 0 [(enum - 1 [(enumerator U -)])] [(member (d_name e) -)])])] [(init_decl (d_name s) - -)]) (decl 0 [(spec int)] [(init_decl (d_name x) (ident U) -)])")
        t |> equal(unit("struct S \{ enum \{ T \} e; \} s; int x = T;"), "error: t.c:1:19: redefinition of 'T'")
    }
    t |> run("a tag defined in a parameter list; an enumerator declared there ends with the prototype") @(t : T?) {
        t |> equal(unit("void f(struct S \{ int a; \} x);"),
                   "(decl 0 [(spec void)] [(init_decl (d_function 0 (d_name f) [(param [(record struct S 1 [(member_decl 0 [(spec int)] [(member (d_name a) -)])])] (d_name x))]) - -)])")
        t |> equal(unit("void g(enum \{ T \} e, int a[T]); T y;"),
                   "(decl 0 [(spec void)] [(init_decl (d_function 0 (d_name g) [(param [(enum - 1 [(enumerator T -)])] (d_name e)) (param [(spec int)] (d_array 0 (d_name a) (ident T) []))]) - -)]) (decl 0 [(typedef_name T)] [(init_decl (d_name y) - -)])")
    }
}

[test(description = "a malformed record or enum ends with a located error at each position: the tag, a member's specifiers, declarator, width and end, the body's end, an enumerator, its value and the list")]
def test_malformed_records(t : T?) {
    let cases = fixed_array(
        ("struct;", "t.c:1:1: declaration of anonymous struct must be a definition"),
        ("union *p;", "t.c:1:1: declaration of anonymous union must be a definition"),
        ("struct 1 x;", "t.c:1:1: declaration of anonymous struct must be a definition"),
        ("void f(struct *p);", "t.c:1:8: declaration of anonymous struct must be a definition"),
        ("struct", "t.c:1:1: declaration of anonymous struct must be a definition"),
        ("enum *p;", "t.c:1:6: expected a tag name or '\{' after 'enum', got '*'"),
        ("enum = 1;", "t.c:1:6: expected a tag name or '\{' after 'enum', got '='"),
        ("struct S \{ int a;", "t.c:1:18: expected '\}'"),
        ("struct S \{ static int a; \};", "t.c:1:12: expected a member declaration, got 'static'"),
        ("struct S \{ x; \};", "t.c:1:12: expected a member declaration, got 'x'"),
        ("struct S \{ int a : ; \};", "t.c:1:20: expected expression"),
        ("struct S \{ int a, ; \};", "t.c:1:19: expected a declarator, got ';'"),
        ("struct S \{ int a __asm__(\"x\"); \};", "t.c:1:17: expected ';' at end of declaration list"),
        ("struct S __attribute__((packed)) \{ int a; \};", "t.c:1:34: expected a declarator, got '\{'"),
        ("enum E \{ \};", "t.c:1:10: expected an enumerator, got '\}'"),
        ("enum E \{ A B \};", "t.c:1:11: missing ',' between enumerators"),
        ("enum E \{ A = \};", "t.c:1:14: expected expression"),
        ("enum E \{ 1 \};", "t.c:1:10: expected an enumerator, got '1'"),
        ("enum E \{ A,, \};", "t.c:1:12: expected an enumerator, got ','"),
        ("enum E \{ A", "t.c:1:11: expected '= constant-expression' or end of enumerator definition"))
    for (c in cases) {
        t |> equal(unit(c._0), "error: {c._1}", c._0)
    }
    t |> success(!starts_with(unit("struct S \{ const; \};"), "error"), unit("struct S \{ const; \};"))
    t |> equal(unit("struct S \{ int (*fp)(a); \};"), "error: t.c:1:22: a parameter list without types is only allowed in a function definition")
    t |> equal(unit("struct S \{ __attribute__((packed)) x; \};"), "error: t.c:1:36: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int")
    t |> success(!starts_with(unit("struct S \{ __attribute__((unused)) const; \};"), "error"), unit("struct S \{ __attribute__((unused)) const; \};"))
    // clang 22.1.8: a member list with no type specifier reads as a declaration's - unknown type name, implicit int
    t |> equal(unit("struct S \{ const m; \};"), "error: t.c:1:18: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int")
    t |> equal(unit("struct S \{ const x ++; \};"), "error: t.c:1:18: unknown type name 'x'")
    t |> equal(unit("struct S \{ const x : 3; \};"), "error: t.c:1:18: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int")
    t |> equal(unit("struct S \{ const *p; \};"), "error: t.c:1:19: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int")
    t |> equal(unit("struct S \{ const x y; \};"), "error: t.c:1:18: unknown type name 'x'")
    t |> equal(unit("struct S \{ const (x); \};"), "error: t.c:1:19: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int")
    t |> equal(unit("struct S \{ const x[2] ++; \};"), "error: t.c:1:18: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int")
    t |> success(!starts_with(unit("struct S \{ const; int a; \};"), "error"), unit("struct S \{ const; int a; \};"))

}

[test(description = "function definitions: a prototype's, with specifiers, attributes after the declarator and `__extension__`, one returning a function pointer; the body a compound statement")]
def test_definitions(t : T?) {
    t |> equal(unit("int main(void) \{ return 0; \}"), "(func_def 0 [(spec int)] (init_decl (d_function 0 (d_name main) [(param [(spec void)] -)]) - -) [] (compound [(return (int 0))]))")
    t |> equal(unit("static inline void f(int a) __attribute__((noinline)) \{ \{ a; \} \{\} \} int x;"),
               "(func_def 0 [(spec static) (spec inline) (spec void)] (init_decl (d_function 0 (d_name f) [(param [(spec int)] (d_name a))]) - - [(attribute __attribute__((noinline)))]) [] (compound [(compound [(expr_stmt (ident a))]) (compound [])])) (decl 0 [(spec int)] [(init_decl (d_name x) - -)])")
    t |> equal(unit("__extension__ int (*h(int a))(int) \{ return 0; \}"),
               "(func_def 1 [(spec int)] (init_decl (d_function 0 (d_paren (d_pointer (d_function 0 (d_name h) [(param [(spec int)] (d_name a))]) []) []) [(param [(spec int)] -)]) - -) [] (compound [(return (int 0))]))")
    t |> equal(unit("int (f)(void) \{\}"), "(func_def 0 [(spec int)] (init_decl (d_function 0 (d_paren (d_name f) []) [(param [(spec void)] -)]) - -) [] (compound []))")
    t |> equal(unit("int f(void) \{\} int g(void) \{\}"),
               "(func_def 0 [(spec int)] (init_decl (d_function 0 (d_name f) [(param [(spec void)] -)]) - -) [] (compound [])) (func_def 0 [(spec int)] (init_decl (d_function 0 (d_name g) [(param [(spec void)] -)]) - -) [] (compound []))")
}

[test(description = "old-style definitions: the declaration list types each name of the identifier list once, a typedef name in it is a type, `register`, a parenthesised name, a record defined there, the identifier list of a declarator that returns a function pointer, and an enumerator the list declares, which its later declarations see and the body does not; the probe's case f16")]
def test_old_style(t : T?) {
    t |> run("f16 `int f16(a, b) T a; int b; \{ return a + b; \}`") @(t : T?) {
        t |> equal(unit("int f16(a, b) T a; int b; \{ return a + b; \}"),
                   "(func_def 0 [(spec int)] (init_decl (d_function 2 (d_name f16) [(ident_param a) (ident_param b)]) - -) [(decl 0 [(typedef_name T)] [(init_decl (d_name a) - -)]) (decl 0 [(spec int)] [(init_decl (d_name b) - -)])] (compound [(return (binary + (ident a) (ident b)))]))")
    }
    t |> run("`register`, a list declaring two, a parenthesised name, a record, attributes before the list") @(t : T?) {
        t |> equal(unit("int f(a, b, c) register int a, b; int (c); \{\}"),
                   "(func_def 0 [(spec int)] (init_decl (d_function 2 (d_name f) [(ident_param a) (ident_param b) (ident_param c)]) - -) [(decl 0 [(spec register) (spec int)] [(init_decl (d_name a) - -) (init_decl (d_name b) - -)]) (decl 0 [(spec int)] [(init_decl (d_paren (d_name c) []) - -)])] (compound []))")
        t |> equal(unit("int f(a) __attribute__((unused)) struct S \{ int x; \} a; \{\}"),
                   "(func_def 0 [(spec int)] (init_decl (d_function 2 (d_name f) [(ident_param a)]) - - [(attribute __attribute__((unused)))]) [(decl 0 [(record struct S 1 [(member_decl 0 [(spec int)] [(member (d_name x) -)])])] [(init_decl (d_name a) - -)])] (compound []))")
    }
    t |> run("the identifier list of the declarator the name is declared through") @(t : T?) {
        t |> equal(unit("int (*f(a))(int) int a; \{\}"),
                   "(func_def 0 [(spec int)] (init_decl (d_function 0 (d_paren (d_pointer (d_function 2 (d_name f) [(ident_param a)]) []) []) [(param [(spec int)] -)]) - -) [(decl 0 [(spec int)] [(init_decl (d_name a) - -)])] (compound []))")
    }
    t |> run("an enumerator the list declares binds in the list's later declarations, not in the body, where the name is free and a typedef name it shadowed is a type again; clang 22.1.8 accepts each unit (dm06, dm09, dm15, dm18, fx03-fx06) and gives fx01 its implicit-int error at 1:50") @(t : T?) {
        t |> equal(unit("int g(a) enum \{ E \} a; \{ int E = 1; return E; \}"),
                   "(func_def 0 [(spec int)] (init_decl (d_function 2 (d_name g) [(ident_param a)]) - -) [(decl 0 [(enum - 1 [(enumerator E -)])] [(init_decl (d_name a) - -)])] (compound [(decl 0 [(spec int)] [(init_decl (d_name E) (int 1) -)]) (return (ident E))]))")
        t |> equal(unit("typedef int T; int g(a) enum \{ T \} a; \{ T x = 0; return x; \}"),
                   "(decl 0 [(spec typedef) (spec int)] [(init_decl (d_name T) - -)]) (func_def 0 [(spec int)] (init_decl (d_function 2 (d_name g) [(ident_param a)]) - -) [(decl 0 [(enum - 1 [(enumerator T -)])] [(init_decl (d_name a) - -)])] (compound [(decl 0 [(typedef_name T)] [(init_decl (d_name x) (int 0) -)]) (return (ident x))]))")
        t |> equal(unit("int g(a) enum \{ E \} a; \{ typedef int E; E x = 0; return x; \}"),
                   "(func_def 0 [(spec int)] (init_decl (d_function 2 (d_name g) [(ident_param a)]) - -) [(decl 0 [(enum - 1 [(enumerator E -)])] [(init_decl (d_name a) - -)])] (compound [(decl 0 [(spec typedef) (spec int)] [(init_decl (d_name E) - -)]) (decl 0 [(typedef_name E)] [(init_decl (d_name x) (int 0) -)]) (return (ident x))]))")
        t |> equal(unit("int g(a) enum \{ E \} a; \{ enum \{ E \}; return E; \}"),
                   "(func_def 0 [(spec int)] (init_decl (d_function 2 (d_name g) [(ident_param a)]) - -) [(decl 0 [(enum - 1 [(enumerator E -)])] [(init_decl (d_name a) - -)])] (compound [(decl 0 [(enum - 1 [(enumerator E -)])] []) (return (ident E))]))")
        t |> equal(unit("int g(a) enum \{ T \} a; \{ return sizeof(T); \}"),
                   "(func_def 0 [(spec int)] (init_decl (d_function 2 (d_name g) [(ident_param a)]) - -) [(decl 0 [(enum - 1 [(enumerator T -)])] [(init_decl (d_name a) - -)])] (compound [(return (sizeof_type (type_name [(typedef_name T)] -)))]))")
        t |> equal(unit("int g(a) struct S \{ enum \{ E \} m; \} a; \{ int E = 1; return E; \}"),
                   "(func_def 0 [(spec int)] (init_decl (d_function 2 (d_name g) [(ident_param a)]) - -) [(decl 0 [(record struct S 1 [(member_decl 0 [(enum - 1 [(enumerator E -)])] [(member (d_name m) -)])])] [(init_decl (d_name a) - -)])] (compound [(decl 0 [(spec int)] [(init_decl (d_name E) (int 1) -)]) (return (ident E))]))")
        t |> equal(unit("int g(a) enum \{ E \} a; \{ return (int)sizeof(enum \{ E \}); \}"),
                   "(func_def 0 [(spec int)] (init_decl (d_function 2 (d_name g) [(ident_param a)]) - -) [(decl 0 [(enum - 1 [(enumerator E -)])] [(init_decl (d_name a) - -)])] (compound [(return (cast (type_name [(spec int)] -) (sizeof_type (type_name [(enum - 1 [(enumerator E -)])] -))))]))")
        t |> equal(unit("int g(a, b) enum \{ T \} a; int b[T + 1]; \{ T x = b[0]; return x; \}"),
                   "(func_def 0 [(spec int)] (init_decl (d_function 2 (d_name g) [(ident_param a) (ident_param b)]) - -) [(decl 0 [(enum - 1 [(enumerator T -)])] [(init_decl (d_name a) - -)]) (decl 0 [(spec int)] [(init_decl (d_array 0 (d_name b) (binary + (ident T) (int 1)) []) - -)])] (compound [(decl 0 [(typedef_name T)] [(init_decl (d_name x) (index (ident b) (int 0)) -)]) (return (ident x))]))")
        t |> equal(unit("int g(a) enum \{ E \} a; \{ __attribute__((unused)) E = 1; return 0; \}"), "error: t.c:1:50: {IMPLICIT_INT}")
    }
}

[test(description = "the body is read in the scope of its definition's parameters: the probe's f6 and f9 bodies see the parameter that shadows the typedef, so does an enumerator a parameter's type declares, no earlier prototype's names are, and after the definition the typedef is a type again")]
def test_body_scope(t : T?) {
    t |> equal(unit("void f6(T T) \{ T = 2; \} T after;"),
               "(func_def 0 [(spec void)] (init_decl (d_function 0 (d_name f6) [(param [(typedef_name T)] (d_name T))]) - -) [] (compound [(expr_stmt (assign = (ident T) (int 2)))])) (decl 0 [(typedef_name T)] [(init_decl (d_name after) - -)])")
    t |> equal(unit("void f9(int T) \{ T = 4; \}"),
               "(func_def 0 [(spec void)] (init_decl (d_function 0 (d_name f9) [(param [(spec int)] (d_name T))]) - -) [] (compound [(expr_stmt (assign = (ident T) (int 4)))]))")
    t |> equal(unit("int g(enum \{ T = 1 \} x, int y) \{ return sizeof(T) + y; \} T later;"),
               "(func_def 0 [(spec int)] (init_decl (d_function 0 (d_name g) [(param [(enum - 1 [(enumerator T (int 1))])] (d_name x)) (param [(spec int)] (d_name y))]) - -) [] (compound [(return (binary + (sizeof_expr (paren (ident T))) (ident y)))])) (decl 0 [(typedef_name T)] [(init_decl (d_name later) - -)])")
    t |> equal(unit("void f(int T) \{\} void g(int x) \{ sizeof(T); \}"),
               "(func_def 0 [(spec void)] (init_decl (d_function 0 (d_name f) [(param [(spec int)] (d_name T))]) - -) [] (compound [])) (func_def 0 [(spec void)] (init_decl (d_function 0 (d_name g) [(param [(spec int)] (d_name x))]) - -) [] (compound [(expr_stmt (sizeof_type (type_name [(typedef_name T)] -)))]))")
    t |> equal(unit("int T(void) \{ return 0; \} int y = T;"), "error: t.c:1:5: redefinition of 'T' as different kind of symbol")
}

[test(description = "a block's second declaration of a name its scope binds as a parameter or a block object is clang's error by the pair of storage classes at the second name; a block `extern` or function declaration repeated - a function's type also through a typedef name or `__typeof__` - and a file-scope repeat stay accepted (clang 22.1.8 -std=gnu17); for the msvc target a block `static` after a block `extern` is `non-extern` text (`--target=x86_64-pc-windows-msvc`)")]
def test_block_redefinition(t : T?) {
    let cases = fixed_array(
        ("void f(int x) \{ int x; \}", "error: t.c:1:21: redefinition of 'x'"),
        ("void f(int x) \{ extern int x; \}", "error: t.c:1:28: extern declaration of 'x' follows non-extern declaration"),
        ("int f(void) \{ extern int a; int a; return a; \}", "error: t.c:1:33: non-extern declaration of 'a' follows extern declaration"),
        ("int f(void) \{ static int a; int a; return a; \}", "error: t.c:1:33: non-static declaration of 'a' follows static declaration"),
        ("int f(void) \{ extern int a; static int a; return a; \}", "error: t.c:1:40: static declaration of 'a' follows non-static declaration"),
        ("int f(void) \{ int a; int a(void); return 0; \}", "error: t.c:1:26: redefinition of 'a' as different kind of symbol"),
        ("void f(int x) \{ int x @ \}", "error: t.c:1:21: redefinition of 'x'"),
        ("typedef int F(void); void g(void) \{ F f; int f; \}", "error: t.c:1:46: redefinition of 'f' as different kind of symbol"),
        ("typedef int F(void); void g(void) \{ int f; F f; \}", "error: t.c:1:46: redefinition of 'f' as different kind of symbol"),
        ("typedef int F(void); void g(int f) \{ F f; \}", "error: t.c:1:40: redefinition of 'f' as different kind of symbol"),
        ("int h(void); void g(void) \{ __typeof__(h) k; int k; \}", "error: t.c:1:50: redefinition of 'k' as different kind of symbol"),
        ("typedef int F(void); void g(void) \{ F f; F f @ \}", "error: t.c:1:45: expected ';' at end of declaration"),
        ("int (*fp)(void); void g(void) \{ typedef int k; __typeof__(*fp) k; \}", "error: t.c:1:64: redefinition of 'k' as different kind of symbol"))
    for (c in cases) {
        t |> equal(unit(c._0), c._1, c._0)
    }
    let msvc_cases = fixed_array(
        ("int f(void) \{ extern int a; static int a = 1; return 0; \}", "error: t.c:1:40: non-extern declaration of 'a' follows extern declaration"),
        ("int f(void) \{ extern int a; static int a; return 0; \}", "error: t.c:1:40: non-extern declaration of 'a' follows extern declaration"))
    for (c in msvc_cases) {
        t |> equal(unit(c._0, true), c._1, c._0)
    }
    let accepted = fixed_array("int f(void) \{ extern int a; extern int a; int g(void); int g(void); return a; \}", "static int a; static int a;",
        "typedef int F(void); void g(void) \{ F f; F f; \}", "typedef int F(void); void g(void) \{ F f; int f(void); \}",
        "typedef int F(void); void g(void) \{ extern F f; F f; \}", "typedef int F(void); void g(void) \{ F f; extern F f; \}",
        "int h(void); void g(void) \{ __typeof__(h) k; __typeof__(h) k; \}", "typedef int F(void); void g(void) \{ F (f); F f; \}",
        "int (*fp)(void); void g(void) \{ __typeof__(*fp) k; __typeof__(*fp) k; \}")
    for (text in accepted) {
        t |> success(!starts_with(unit(text), "error:"), text)
    }
}

[test(description = "a parameter named twice in one prototype scope, named as an earlier parameter's enumerator, or named twice in an identifier list is clang's redefinition error at the second name; a parameter with no type specifier reports the missing type first")]
def test_parameter_redefinition(t : T?) {
    let cases = fixed_array(
        ("void f(int a, int a);", "t.c:1:19: redefinition of parameter 'a'"),
        ("void f(enum \{ A \} x, int A);", "t.c:1:26: redefinition of parameter 'A'"),
        ("void f(enum \{ A \} A);", "t.c:1:19: redefinition of parameter 'A'"),
        ("void f(int (*p)(int a, int a __attribute__((unused))));", "t.c:1:28: redefinition of parameter 'a'"),
        ("void f(int a, int a) \{\}", "t.c:1:19: redefinition of parameter 'a'"),
        ("void f(enum \{ A \} x, const A);", "t.c:1:28: {IMPLICIT_INT}"),
        ("int f(a, b, a) int a, b; \{ return a; \}", "t.c:1:13: redefinition of parameter 'a'"),
        ("int f(a, a);", "t.c:1:10: redefinition of parameter 'a'"),
        ("void f(int a, int a @);", "t.c:1:19: redefinition of parameter 'a'"),
        ("void f(int a, int (a) @);", "t.c:1:20: redefinition of parameter 'a'"),
        ("void f(int a, const a @);", "t.c:1:21: unknown type name 'a'"),
        ("void f(int a, const a[2] @);", "t.c:1:21: {IMPLICIT_INT}"),
        ("void f(int a, const *a @);", "t.c:1:22: {IMPLICIT_INT}"))
    for (c in cases) {
        t |> equal(unit(c._0), "error: {c._1}", c._0)
    }
    t |> equal(unit("void f(int a); void g(int a, int (*h)(int a));"),
               "(decl 0 [(spec void)] [(init_decl (d_function 0 (d_name f) [(param [(spec int)] (d_name a))]) - -)]) (decl 0 [(spec void)] [(init_decl (d_function 0 (d_name g) [(param [(spec int)] (d_name a)) (param [(spec int)] (d_function 0 (d_paren (d_pointer (d_name h) []) []) [(param [(spec int)] (d_name a))]))]) - -)])")
}

[test(description = "a malformed definition ends with a located error: a declarator a body cannot follow, an unbalanced body, and every rule of an old-style declaration list")]
def test_malformed_definitions(t : T?) {
    let cases = fixed_array(
        ("int f(void) __asm__(\"g\") \{\}", "t.c:1:25: expected ';' after top level declarator"),
        ("typedef int F(void) \{\}", "t.c:1:1: function definition declared 'typedef'"),
        ("int a, f(void) \{\}", "t.c:1:15: expected ';' after top level declarator"),
        ("int (*fp)(void) \{\}", "t.c:1:16: expected ';' after top level declarator"),
        ("int f(void) int x; \{\}", "t.c:1:12: expected ';' after top level declarator"),
        ("int f(void) \{ \{ return 0; \}", "t.c:1:28: expected '\}'"),
        ("int f(a) int a = 1; \{\}", "t.c:1:15: expected ';' at end of declaration"),
        ("int f(a) static int a; \{\}", "t.c:1:10: expected 'register' as a parameter's storage class, got 'static'"),
        ("int f3(a) register a; \{ return a; \}", "t.c:1:20: {IMPLICIT_INT}"),
        ("int f(a) const *a; \{ return 0; \}", "t.c:1:17: {IMPLICIT_INT}"),
        ("int f(a) typedef int a; \{\}", "t.c:1:10: expected 'register' as a parameter's storage class, got 'typedef'"),
        ("int f(a, b) int a; \{\}", "t.c:1:10: parameter 'b' was not declared, defaults to 'int'; ISO C99 and later do not support implicit int"),
        ("int f(a) \{\}", "t.c:1:7: parameter 'a' was not declared, defaults to 'int'; ISO C99 and later do not support implicit int"),
        ("int f(a) int c; \{\}", "t.c:1:14: expected a name of the identifier list, got 'c'"),
        ("int f(a) int a, a; \{\}", "t.c:1:17: expected a parameter declared once, got 'a'"),
        ("int f(a, b) enum \{ a \} b; int a; \{ return 0; \}", "t.c:1:31: expected a parameter declared once, got 'a'"),
        ("int f(a, b) enum \{ b \} a; int b; \{ return 0; \}", "t.c:1:31: expected a parameter declared once, got 'b'"),
        ("int f(a, b) enum E \{ a \} b; double a; \{ return 0; \}", "t.c:1:36: expected a parameter declared once, got 'a'"),
        ("int f(a, b) struct S \{ enum \{ a \} m; \} b; int a; \{ return 0; \}", "t.c:1:47: expected a parameter declared once, got 'a'"),
        ("int f(a, b) enum \{ a \} b, a; \{ return 0; \}", "t.c:1:27: expected a parameter declared once, got 'a'"),
        ("int f(a) enum \{ b \} a; int b; \{ return 0; \}", "t.c:1:28: expected a parameter declared once, got 'b'"),
        ("int f(a, b) enum \{ a \} b; int a[2]; \{ return 0; \}", "t.c:1:31: expected a parameter declared once, got 'a'"),
        ("int f(a) _Static_assert(1, \"\"); int a; \{\}", "t.c:1:10: expected a declaration, got '_Static_assert'"),
        ("int f(a) int a;", "t.c:1:16: expected a declaration, got end of input"),
        ("int f(a) x; \{\}", "t.c:1:10: expected a declaration, got 'x'"),
        ("int f(a) int a __asm__(\"x\"); \{\}", "t.c:1:15: expected ';' at end of declaration"),
        ("int f(a) int; int a; \{\}", "t.c:1:10: declaration does not declare a parameter"),
        ("int f(a) struct S \{ int z; \}; int a; \{\}", "t.c:1:10: declaration does not declare a parameter"),
        ("int f(a) enum \{ Q \}; int a; \{\}", "t.c:1:10: declaration does not declare a parameter"))
    for (c in cases) {
        t |> equal(unit(c._0), "error: {c._1}", c._0)
    }
    t |> equal(unit("int f(a) int a; __attribute__((x)) \{\}"), "error: t.c:1:36: expected a declarator, got '\{'")
    t |> equal(unit("int (*f(int a))(b) \{\}"), "error: t.c:1:17: a parameter list without types is only allowed in a function definition")
    t |> equal(unit("int f(a) int g(b); \{\}"), "error: t.c:1:16: a parameter list without types is only allowed in a function definition")
}

[test(description = "file-scope forms: `;` alone, `__extension__` before a declaration and alone, `_Static_assert`, a declaration of attributes alone, an empty unit; a file-scope asm is refused after its string literal is read, a wide or Unicode one clang's error, a concatenation of two prefixes clang's error; a declaration with no type specifier still is (clang 22 -fsyntax-only)")]
def test_file_scope(t : T?) {
    t |> equal(unit(";; int x;; __extension__ ;"), "(decl 0 [(spec int)] [(init_decl (d_name x) - -)])")
    t |> equal(unit("__extension__ typedef long long ll; ll v;"),
               "(decl 1 [(spec typedef) (spec long) (spec long)] [(init_decl (d_name ll) - -)]) (decl 0 [(typedef_name ll)] [(init_decl (d_name v) - -)])")
    t |> equal(unit("_Static_assert(1, \"m\");"), "(static_assert (int 1) (string \"m\"))")
    t |> equal(unit("__attribute__((unused)); __attribute__((a)) __attribute__((b));"),
               "(decl 0 [(attribute __attribute__((unused)))] []) (decl 0 [(attribute __attribute__((a))) (attribute __attribute__((b)))] [])")
    t |> equal(unit(""), "")
    t |> equal(unit("int x; asm(\"nop\");"), "error: t.c:1:8: a file-scope asm is not parsed")
    t |> equal(unit("__extension__ __asm__ volatile(\"\");"), "error: t.c:1:23: meaningless 'volatile' on asm outside function")
    t |> equal(unit("asm(R\"(nop)\");"), "error: t.c:1:1: a file-scope asm is not parsed")
    t |> equal(unit("asm(u8\"nop\");"), "error: t.c:1:12: cannot use unicode string literal in 'asm'")
    t |> equal(unit("asm(L\"nop\");"), "error: t.c:1:11: cannot use wide string literal in 'asm'")
    t |> equal(unit("asm(\"a\" u8\"b\");"), "error: t.c:1:14: cannot use unicode string literal in 'asm'")
    t |> equal(unit("const void *a = u8\"a\" L\"b\";"), "error: t.c:1:23: unsupported non-standard concatenation of string literals")
    t |> equal(unit("const void *b = \"a\" u\"b\" U\"c\";"), "error: t.c:1:26: unsupported non-standard concatenation of string literals")
    t |> equal(unit("const void *e = u\"a\" u8\"b\";"), "error: t.c:1:22: unsupported non-standard concatenation of string literals")
    t |> success(!starts_with(unit("const void *c = L\"a\" \"b\" L\"c\";"), "error"), unit("const void *c = L\"a\" \"b\" L\"c\";"))
    t |> success(!starts_with(unit("const void *d = u8\"a\" \"b\" u8\"c\";"), "error"), unit("const void *d = u8\"a\" \"b\" u8\"c\";"))
    t |> equal(unit("const;"), "(decl 0 [(spec const)] [])")
    // clang 22.1.8: a file-scope function declarator with no type specifier keeps a typed one's order - a token no
    // declaration specifier starts after it wants the function's body
    t |> equal(unit("static x(void) ++;"), "error: t.c:1:16: expected function body after function declarator")
    t |> equal(unit("__attribute__((x)) x;"), "error: t.c:1:20: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int")
    t |> equal(unit("__attribute__((unused)) const;"), "(decl 0 [(attribute __attribute__((unused))) (spec const)] [])")
    for (text in fixed_array("int f(a);", "int f(a), g;", "int f(a) = 0;")) {
        t |> equal(unit(text), "error: t.c:1:7: a parameter list without types is only allowed in a function definition", text)
    }
    t |> equal(unit("int x; \}"), "error: t.c:1:8: expected a declaration, got '\}'")
    var p : CParser
    opened(p, "__attribute__((unused));")
    c_scope_open(p)
    t |> equal(next_decl(p), "(decl 0 [(attribute __attribute__((unused)))] [])")
}

[test(description = "record nesting is bounded: 256 nested bodies parse in the test's 256 KiB stack and the 257th is refused at its brace; a body in a member function's parameter list holds two levels a cycle; long chains end in the refusal")]
def test_nesting_bound(t : T?) {
    t |> success(unit("{repeat("struct\{", 256)}int x;{repeat("\}a;", 256)}") |> starts_with("(decl 0 [(record struct - 1"))
    t |> equal(unit("{repeat("struct\{", 257)}int x;{repeat("\}a;", 257)}"), "error: t.c:1:{256 * 7 + 7}: nesting deeper than 256 levels is not parsed")
    t |> success(unit("{repeat("struct\{int(*f)(", 127)}int{repeat(");\}", 127)}s;") |> starts_with("(decl 0 [(record struct - 1"))
    t |> equal(unit("{repeat("struct\{int(*f)(", 128)}int{repeat(");\}", 128)}s;"), "error: t.c:1:{127 * 15 + 12}: nesting deeper than 256 levels is not parsed")
    t |> success(unit("{repeat("struct\{int f(", 128)}int{repeat(");\}", 128)}s;") |> starts_with("(decl 0 [(record struct - 1"))
    for (text in fixed_array("{repeat("struct\{", 3000)}", "{repeat("union\{struct\{int(*f)(", 3000)}", "{repeat("enum\{A=sizeof(struct\{", 3000)}")) {
        t |> success(unit(text) |> ends_with("nesting deeper than 256 levels is not parsed"), slice(text, 0, 12))
    }
}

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

[test(description = "a whole unit, the preprocessed own headers and a program of records, enums, typedefs and definitions, parses to one external declaration per declaration, allocating no string and a fixed number of heap blocks however many tokens it holds")]
def test_whole_unit(t : T?) {
    let text = "{join(PREPROCESSED_HEADERS, "\n")}\n{join(PROGRAM, "\n")}"
    var p : CParser
    c_parser_open_text(p, text, "x.c")
    let heap = int(heap_allocation_count())
    let strings = int(string_heap_allocation_count())
    let u = c_unit(p)
    let heap_used = int(heap_allocation_count()) - heap
    let strings_used = int(string_heap_allocation_count()) - strings
    t |> success(!p.failed, p.err)
    var count = 0
    var definitions = 0
    var at = p.ast.nodes[u].a
    while (at >= 0) {
        count++
        definitions += p.ast.nodes[at].kind == CNode.FUNC_DEF ? 1 : 0
        at = p.ast.nodes[at].next
    }
    t |> equal(count, 169 + 13, "external declarations: the headers', the program's")
    t |> equal(definitions, 4, "function definitions")
    t |> equal(strings_used, 0, "string allocations")
    t |> success(heap_used <= 16, "heap allocations {heap_used} over {length(p.unit.toks)} tokens and {count} declarations")
}

[test(description = "array declarators where C.1c adds a place: a member's array takes no qualifier, `static` or `[*]`, an old-style parameter's takes a qualifier or `static` but no `[*]`, nor does a definition's own parameter at any level, while a prototype inside one may")]
def test_array_contexts(t : T?) {
    t |> equal(unit("int f(a) int a[static 3]; \{\}"),
               "(func_def 0 [(spec int)] (init_decl (d_function 2 (d_name f) [(ident_param a)]) - -) [(decl 0 [(spec int)] [(init_decl (d_array 1 (d_name a) (int 3) []) - -)])] (compound []))")
    t |> equal(unit("void f(int (*p)(int q[*])) \{\}"),
               "(func_def 0 [(spec void)] (init_decl (d_function 0 (d_name f) [(param [(spec int)] (d_function 0 (d_paren (d_pointer (d_name p) []) []) [(param [(spec int)] (d_array 2 (d_name q) - []))]))]) - -) [] (compound []))")
    let cases = fixed_array(
        ("struct S \{ int a[const 3]; \};", "t.c:1:17: a qualifier or 'static' in an array declarator outside a parameter's outermost array is not parsed"),
        // clang refuses, probe: r126 d5, c1, c2 (clang 22.1.8 -fsyntax-only)
        ("struct S \{ int a[*]; \};", "t.c:1:17: star modifier used outside of function prototype"),
        ("int f(a) int a[*]; \{\}", "t.c:1:15: star modifier used outside of function prototype"),
        ("void f(int a[3][*]) \{\}", "t.c:1:12: variable length array must be bound in function definition"),
        ("void f(int a[*]) \{\}", "t.c:1:12: variable length array must be bound in function definition"),
        ("void f(int (*a)[*]) \{\}", "t.c:1:14: variable length array must be bound in function definition"),
        ("void f(int [3][*]) \{\}", "t.c:1:12: variable length array must be bound in function definition"))
    for (c in cases) {
        t |> equal(unit(c._0), "error: {c._1}", c._0)
    }
}

[test(description = "C source with no clang behind it: the preprocessor reads the unit and its header and expands the macros, and the parser builds the tree of what they expand to, a refusal placed at the macro name")]
def test_source_unit(t : T?) {
    var mem = new PpMemoryProvider()
    mem->add("list.h", "#define FIELD(type, name) type name;\n#define ALIGNED(n) __attribute__((aligned(n)))\ntypedef struct node \{ FIELD(int, key) FIELD(struct node *, next) \} node;\n")
    mem->add("main.c", "#include \"list.h\"\n#define SQ(x) ((x) * (x))\n#define CAT(a, b) a ## b\nint CAT(sq, r)(node *n) ALIGNED(8);\nint sqr(node *n) \{ return SQ(n->key + 1); \}\n")
    var p : CParser
    let clean = c_parser_open_source(p, mem, "main.c", array<string>(), array<string>())
    t |> success(clean, p.err)
    let u = c_unit(p)
    t |> success(!p.failed, p.err)
    var parts : array<string>
    var at = p.ast.nodes[u].a
    while (at >= 0) {
        parts |> push(c_dump(p.ast, p.unit, at))
        at = p.ast.nodes[at].next
    }
    t |> equal(join(parts, " "),
               "(decl 0 [(spec typedef) (record struct node 1 [(member_decl 0 [(spec int)] [(member (d_name key) -)]) (member_decl 0 [(record struct node 0 [])] [(member (d_pointer (d_name next) []) -)])])] [(init_decl (d_name node) - -)]) (decl 0 [(spec int)] [(init_decl (d_function 0 (d_name sqr) [(param [(typedef_name node)] (d_pointer (d_name n) []))]) - - [(attribute __attribute__ ( ( aligned ( 8 ) ) ))])]) (func_def 0 [(spec int)] (init_decl (d_function 0 (d_name sqr) [(param [(typedef_name node)] (d_pointer (d_name n) []))]) - -) [] (compound [(return (paren (binary * (paren (binary + (member -> (ident n) key) (int 1))) (paren (binary + (member -> (ident n) key) (int 1))))))]))")
    let sq = p.unit.toks[length(p.unit.toks) - 8]
    t |> equal("{c_file_name(p.unit, sq.file)}:{sq.line}:{sq.col}", "main.c:5:27")
    var bad : CParser
    var mem2 = new PpMemoryProvider()
    mem2->add("main.c", "#define GEN(x) _Generic(x, int: 1)\nint v = GEN(2);\n")
    c_parser_open_source(bad, mem2, "main.c", array<string>(), array<string>())
    c_unit(bad)
    t |> equal(bad.err, "main.c:2:9: a generic selection (_Generic) is not parsed")
}

// the parser's error over C source `text` named `main.c`, read with macro expansion
def private source_error(text : string) : string {
    var mem = new PpMemoryProvider()
    mem->add("main.c", text)
    var p : CParser
    c_parser_open_source(p, mem, "main.c", array<string>(), array<string>())
    c_unit(p)
    return p.err
}

[test(description = "loop hints: `clang loop`, `unroll`, `GCC unroll`, `nounroll`, `unroll_and_jam`, `nounroll_and_jam` before a loop each give clang's first error or none - an option or argument clang does not take, a count out of range, a duplicate or incompatible option of one category, a malformed form clang's warning and the pragma ignored, `_Pragma` at the operator (clang 22.1.8 -fsyntax-only: probes d1/lh/c00-c39.c)")]
def test_loop_hint_operands(t : T?) {
    let cases = fixed_array(
        ("int f(void) \{\n    int s = 0;\n#pragma clang loop unroll(enable) unroll(full)\n    for (;;) break;\n    return s;\n\}\n", "main.c:3:15: duplicate directives 'unroll(enable)' and 'unroll(full)'"), // clang refuses
        ("int f(void) \{\n    int s = 0;\n#pragma unroll 4\n#pragma unroll 8\n    for (;;) break;\n    return s;\n\}\n", "main.c:4:9: duplicate directives '#pragma unroll(4)' and '#pragma unroll(8)'"), // clang refuses
        ("int f(void) \{\n    int s = 0;\n#pragma clang loop unroll_count(0)\n    for (;;) break;\n    return s;\n\}\n", "main.c:3:33: invalid value '0'; must be positive"), // clang refuses
        ("int f(void) \{\n    int s = 0;\n#pragma unroll -1\n    for (;;) break;\n    return s;\n\}\n", "main.c:3:16: invalid value '-1'; must be positive"), // clang refuses
        ("int f(void) \{\n    int s = 0;\n#pragma unroll 0\n    for (;;) break;\n    return s;\n\}\n", ""),
        ("int f(void) \{\n    int s = 0;\n#pragma unroll 1\n#pragma unroll 4\n    for (;;) break;\n    return s;\n\}\n", "main.c:4:9: incompatible directives '#pragma unroll' and '#pragma unroll(4)'"), // clang refuses
        ("int f(void) \{\n    int s = 0;\n#pragma GCC unroll 4\n    for (;;) break;\n    return s;\n\}\n", ""),
        ("int f(void) \{\n    int s = 0;\n#pragma GCC unroll\n    for (;;) break;\n    return s;\n\}\n", ""),
        ("int f(void) \{\n    int s = 0;\n#pragma unroll(4)\n    for (;;) break;\n    return s;\n\}\n", ""),
        ("int f(void) \{\n    int s = 0;\n#pragma unroll(4\n    for (;;) break;\n    return s;\n\}\n", "main.c:3:17: expected ')'"), // clang refuses
        ("int f(void) \{\n    int s = 0;\n#pragma unroll 4 x\n    for (;;) break;\n    return s;\n\}\n", ""),
        ("int f(void) \{\n    int s = 0;\n#pragma nounroll 4\n    for (;;) break;\n    return s;\n\}\n", ""),
        ("int f(void) \{\n    int s = 0;\n#pragma nounroll_and_jam x\n    for (;;) break;\n    return s;\n\}\n", ""),
        ("int f(void) \{\n    int s = 0;\n#pragma unroll_and_jam 4\n#pragma nounroll_and_jam\n    for (;;) break;\n    return s;\n\}\n", "main.c:4:9: incompatible directives '#pragma nounroll_and_jam' and '#pragma unroll_and_jam(4)'"), // clang refuses
        ("int f(void) \{\n    int s = 0;\n#pragma clang loop vectorize(bogus)\n    for (;;) break;\n    return s;\n\}\n", "main.c:3:30: invalid argument; expected 'enable', 'assume_safety' or 'disable'"), // clang refuses
        ("int f(void) \{\n    int s = 0;\n#pragma clang loop interleave(full)\n    for (;;) break;\n    return s;\n\}\n", "main.c:3:31: invalid argument; expected 'enable', 'assume_safety' or 'disable'"), // clang refuses
        ("int f(void) \{\n    int s = 0;\n#pragma clang loop distribute(full)\n    for (;;) break;\n    return s;\n\}\n", "main.c:3:31: invalid argument; expected 'enable' or 'disable'"), // clang refuses
        ("int f(void) \{\n    int s = 0;\n#pragma clang loop pipeline(enable)\n    for (;;) break;\n    return s;\n\}\n", "main.c:3:29: invalid argument; expected 'disable'"), // clang refuses
        ("int f(void) \{\n    int s = 0;\n#pragma clang loop vectorize_predicate(assume_safety)\n    for (;;) break;\n    return s;\n\}\n", ""),
        ("int f(void) \{\n    int s = 0;\n#pragma clang loop unroll\n    for (;;) break;\n    return s;\n\}\n", "main.c:3:26: expected '('"), // clang refuses
        ("int f(void) \{\n    int s = 0;\n#pragma clang loop unroll(enable\n    for (;;) break;\n    return s;\n\}\n", "main.c:3:33: expected ')'"), // clang refuses
        ("int f(void) \{\n    int s = 0;\n#pragma clang loop\n    for (;;) break;\n    return s;\n\}\n", "main.c:3:19: missing option; expected vectorize, vectorize_width, interleave, interleave_count, unroll, unroll_count, pipeline, pipeline_initiation_interval, vectorize_predicate, or distribute"), // clang refuses
        ("int f(void) \{\n    int s = 0;\n#pragma clang loop 1\n    for (;;) break;\n    return s;\n\}\n", "main.c:3:20: missing option; expected vectorize, vectorize_width, interleave, interleave_count, unroll, unroll_count, pipeline, pipeline_initiation_interval, vectorize_predicate, or distribute"), // clang refuses
        ("int f(void) \{\n    int s = 0;\n#pragma clang loop bogus(enable)\n    for (;;) break;\n    return s;\n\}\n", "main.c:3:20: invalid option 'bogus'; expected vectorize, vectorize_width, interleave, interleave_count, unroll, unroll_count, pipeline, pipeline_initiation_interval, vectorize_predicate, or distribute"), // clang refuses
        ("int f(void) \{\n    int s = 0;\n#pragma clang loop vectorize_width(scalable) vectorize_width(4)\n    for (;;) break;\n    return s;\n\}\n", "main.c:3:15: duplicate directives 'vectorize_width(scalable)' and 'vectorize_width(4)'"), // clang refuses
        ("int f(void) \{\n    int s = 0;\n#pragma clang loop unroll(disable) unroll_count(4)\n    for (;;) break;\n    return s;\n\}\n", "main.c:3:15: incompatible directives 'unroll(disable)' and 'unroll_count(4)'"), // clang refuses
        ("int f(void) \{\n    int s = 0;\n#pragma clang loop unroll(full) unroll_count(4)\n    for (;;) break;\n    return s;\n\}\n", "main.c:3:15: incompatible directives 'unroll(full)' and 'unroll_count(4)'"), // clang refuses
        ("int f(void) \{\n    int s = 0;\n#pragma clang loop vectorize(disable) vectorize_width(4)\n    for (;;) break;\n    return s;\n\}\n", "main.c:3:15: incompatible directives 'vectorize(disable)' and 'vectorize_width(4)'"), // clang refuses
        ("int f(void) \{\n    int s = 0;\n#pragma clang loop vectorize(enable) vectorize_width(4) interleave(enable) interleave_count(2)\n    for (;;) break;\n    return s;\n\}\n", ""),
        ("int f(void) \{\n    int s = 0;\n#pragma unroll 4\n#pragma clang loop unroll_count(4)\n    for (;;) break;\n    return s;\n\}\n", "main.c:4:15: duplicate directives '#pragma unroll(4)' and 'unroll_count(4)'"), // clang refuses
        ("int f(void) \{\n    int s = 0;\n#pragma nounroll\n#pragma unroll 4\n    for (;;) break;\n    return s;\n\}\n", "main.c:4:9: incompatible directives '#pragma nounroll' and '#pragma unroll(4)'"), // clang refuses
        ("int f(void) \{\n    int s = 0;\n#pragma clang loop unroll_count(4) unroll(enable)\n    for (;;) break;\n    return s;\n\}\n", "main.c:3:15: incompatible directives 'unroll(enable)' and 'unroll_count(4)'"), // clang refuses
        ("int f(void) \{\n    int s = 0;\n#pragma clang loop unroll_count(2147483648)\n    for (;;) break;\n    return s;\n\}\n", "main.c:3:33: value '2147483648' is too large"), // clang refuses
        ("int f(void) \{\n    int s = 0;\n#pragma unroll 2147483648\n    for (;;) break;\n    return s;\n\}\n", "main.c:3:16: value '2147483648' is too large"), // clang refuses
        ("int f(void) \{\n    int s = 0;\n#pragma clang loop vectorize(enable) unroll(enable),\n    for (;;) break;\n    return s;\n\}\n", ""),
        ("int f(void) \{\n    int s = 0;\n#pragma clang loop pipeline(disable) pipeline_initiation_interval(2)\n    for (;;) break;\n    return s;\n\}\n", "main.c:3:15: incompatible directives 'pipeline(disable)' and 'pipeline_initiation_interval(2)'"), // clang refuses
        ("int f(void) \{\n    int s = 0;\n#pragma clang loop distribute(enable) distribute(disable)\n    for (;;) break;\n    return s;\n\}\n", "main.c:3:15: duplicate directives 'distribute(enable)' and 'distribute(disable)'"), // clang refuses
        ("int f(void) \{\n    int s = 0;\n#pragma clang loop vectorize(assume_safety) interleave(assume_safety) vectorize_predicate(enable) distribute(enable) pipeline_initiation_interval(4)\n    for (;;) break;\n    return s;\n\}\n", ""),
        ("int f(void) \{\n    int s = 0;\n    _Pragma(\"unroll 4\") _Pragma(\"unroll 8\")\n    for (;;) break;\n    return s;\n\}\n", "main.c:3:25: duplicate directives '#pragma unroll(4)' and '#pragma unroll(8)'"), // clang refuses
        ("int f(void) \{\n    int s = 0;\n    _Pragma(\"clang loop unroll_count(0)\")\n    for (;;) break;\n    return s;\n\}\n", "main.c:3:5: invalid value '0'; must be positive")) // clang refuses
    for (c in cases) {
        t |> equal(source_error(c._0), c._1, c._0)
    }
}

[test(description = "a loop hint's annotation stands where clang's parser takes it: before a loop, after a label or an `if`, never before another statement, a `}`, at file scope, among a record's members or in an expression (clang 22.1.8 -fsyntax-only: probes d1/lh1-lh17)")]
def test_loop_hint_positions(t : T?) {
    t |> equal(source_error("int f(void) \{ int s = 0;\nl:\n#pragma unroll\n for (;;) break;\n if (s)\n#pragma unroll\n for (;;) break;\n#pragma nounroll\n#pragma clang loop vectorize(enable)\n while (s) s--;\n#pragma unroll 2\n do s++; while (s < 3);\n return s; \}\n"), "")
    t |> equal(source_error("#pragma clang loop unroll(enable)\nint x;\n"), "main.c:1:1: expected identifier or '('") // clang refuses
    t |> equal(source_error("int f(void) \{ int s = 0;\n#pragma clang loop unroll(enable)\n s++; return s; \}\n"), "main.c:3:2: expected a for, while, or do-while loop to follow '#pragma clang loop'") // clang refuses
    t |> equal(source_error("int f(void) \{ int s = 0;\n#pragma nounroll\n#pragma clang loop unroll(enable)\n s++; return s; \}\n"), "main.c:4:2: expected a for, while, or do-while loop to follow '#pragma nounroll'") // clang refuses
    t |> equal(source_error("int f(void) \{ int s = 0;\n _Pragma(\"unroll\") s++; return s; \}\n"), "main.c:2:20: expected a for, while, or do-while loop to follow '#pragma unroll'") // clang refuses
    t |> equal(source_error("int f(void) \{\n#pragma unroll\n\}\n"), "main.c:3:1: expected statement") // clang refuses
    t |> equal(source_error("struct S \{ int a;\n#pragma unroll\n\};\n"), "main.c:2:1: this pragma cannot appear in struct declaration") // clang refuses
    t |> equal(source_error("int f(int s) \{ return s +\n   #pragma unroll\n 1; \}\n"), "main.c:2:4: expected expression") // clang refuses
}

[test(description = "a pragma's operands read as clang's compile reads them: one expanded token at a time, a well-formed pack or STDC _Pragma among them one annotation the read consumes unapplied; when the last token read came from a macro the rest of a #pragma line and its end reach the parser, which refuses them by context at clang's place, else the rest is dropped; a STDC switch with a token past its value hands the line's end on; push_macro, pop_macro, message and GCC warning or error meeting an annotation are clang's error there (clang 22 -fsyntax-only: probes compare/pp/fixtures/pp6/pragma_operands)")]
def test_pragma_operand_reads(t : T?) {
    let dir = "compare/pp/fixtures/pp6/pragma_operands"
    let cases = fixed_array(
        ("a5_pack_after_rparen.c", "main.c:2:19: expected identifier or '('"), // clang refuses
        ("e1_leftover_declares.c", "main.c:2:28: expected identifier or '('"), // clang refuses
        ("x1_pack_then_pragma_operand.c", "main.c:2:20: expected identifier or '('"), // clang refuses
        ("k04_pushmacro_paren_from_macro.c", "main.c:3:21: expected identifier or '('"), // clang refuses
        ("l1_fpcontract_on_junk.c", "main.c:1:33: expected identifier or '('"), // clang refuses
        ("l2_fpcontract_on_junk_macro.c", "main.c:2:30: expected identifier or '('"), // clang refuses
        ("k16_fenvround_mode_junk_macro.c", "main.c:2:26: expected identifier or '('"), // clang refuses
        ("d1_fenv_pragma.c", "main.c:2:28: expected identifier or '('"), // clang refuses
        ("d2_fenv_mode_pragma.c", "main.c:2:28: expected identifier or '('"), // clang refuses
        ("b2_pushmacro_pragma_str.c", "main.c:3:9: pragma push_macro requires a parenthesized string"), // clang refuses
        ("f1_popmacro_pragma_str.c", "main.c:3:9: pragma pop_macro requires a parenthesized string"), // clang refuses
        ("c2_gccwarn_str_pragma.c", "main.c:2:21: pragma warning requires parenthesized string"), // clang refuses
        ("f2_gccerror_str_pragma.c", "main.c:2:19: pragma error requires parenthesized string"), // clang refuses
        ("k06_message_str_pack.c", "main.c:2:17: pragma message requires parenthesized string"), // clang refuses
        ("m1_message_bare.c", "main.c:1:9: pragma message requires parenthesized string"), // clang refuses
        ("a6_pack_once.c", ""), ("a8_pack_message.c", ""), ("a10_pack_gccwarn.c", ""), ("a12_pack_pushmacro.c", ""),
        ("a15_pack_macro_ends_pragma_line.c", ""), ("k05_pushmacro_ppinner.c", ""), ("k08_message_ppinner.c", ""),
        ("k19_pack_macro_well_formed.c", ""), ("m2_nested_pack_stops_in_macro.c", ""), ("m3_Pragma_pack_stops_in_macro.c", ""),
        ("m4_nested_written_stops_in_macro.c", ""))
    for (c in cases) {
        t |> equal(source_error(fread(path_join(dir, c._0))), c._1, c._0)
    }
    let places = fixed_array( // clang refuses each at this place; the token there is one the parser names in its own words
        ("a1_pack_push.c", "main.c:2:17: "), ("a2_pack_4_then_pragma.c", "main.c:2:17: "), ("a3_pack_pragma_then_4.c", "main.c:2:14: "),
        ("a4_pack_push_comma.c", "main.c:2:23: "), ("a11_pack_stdc.c", "main.c:2:17: "), ("a13_pack_in_func.c", "main.c:3:17: "),
        ("a14_pack_macro_junk_no_pragma.c", "main.c:2:15: "), ("a16_pack_push_eof.c", "main.c:3:17: "), ("e2_leftover_in_func_nopragma.c", "main.c:3:15: "),
        ("k17_Pragma_outer_pack_inner.c", "main.c:2:1: "), ("n16_annotation_leftover_in_struct.c", "main.c:3:15: "))
    for (c in places) {
        let err = source_error(fread(path_join(dir, c._0)))
        t |> success(starts_with(err, c._1), "{c._0}: {err}")
    }
}

[test(description = "a macro expanding to one token clang expands in place - object-like, or function-like with that token no parameter, the token no enabled macro's name - is no macro the rest of a #pragma line goes on after: an ignored pack's rest is dropped; a longer, nested or parameter expansion hands the rest on (clang 22.1.8 -fsyntax-only: probes c4fix, pragma6/n6_mixed_one_line.c, b5/w5.c)")]
def test_pragma_operand_trivial_expansion(t : T?) {
    let cases = fixed_array(
        ("#define foo bar\n#pragma pack(foo)\nint x;\n", ""), ("#define foo\n#pragma pack(foo)\nint x;\n", ""),
        ("#define push bar\n_Pragma(\"pack(push)\") _Pragma(\"pack(4)\") _Pragma(\"pack(pop)\") int e;\n", ""),
        ("#define foo bar\n_Pragma(\"pack(foo)\") int x;\n", ""), ("#define foo bar\n#pragma pack(foo) junk\nint x;\n", ""),
        ("#define foo bar\n#pragma pack(foo, 4)\nint x;\n", ""), ("#define foo bar\n#pragma pack(push, 4 foo)\nint x;\n", ""),
        ("#define foo +\n#pragma pack(foo)\nint x;\n", ""), ("#define G() bar\n#pragma pack(G())\nint x;\n", ""),
        ("#define G(a) bar\n#pragma pack(G(1))\nint x;\n", ""), ("#define bar bar\n#pragma pack(bar)\nint x;\n", ""),
        ("#define foo \"s\"\n#pragma pack(foo)\nint x;\n", ""),
        ("#define P(x) _Pragma(#x)\n#define foo bar\nP(pack(foo)) int x;\n", ""),
        ("#define foo bar\nstruct S \{ int a;\n#pragma pack(foo)\n int b; \};\n", ""), ("#define foo bar\nvoid f(void) \{\n#pragma pack(foo)\n\}\n", ""))
    for (c in cases) {
        t |> equal(source_error(c._0), c._1, c._0)
    }
    let places = fixed_array( // clang refuses each at this place; the token there is one the parser names in its own words
        ("#define foo bar\n#define baz foo\n#pragma pack(baz)\nint x;\n", "main.c:3:17: "), ("#define F(a) a\n#pragma pack(F(bar))\nint x;\n", "main.c:2:20: "),
        ("#define foo 4 bar\n#pragma pack(foo)\nint x;\n", "main.c:2:17: "), ("#define foo push bar\n#pragma pack(foo)\nint x;\n", "main.c:2:17: "),
        ("#define foo bar )\n#pragma pack(foo\nint x;\n", "main.c:2:14: "), ("#define bar(x) x\n#define foo bar\n#pragma pack(foo)\nint x;\n", "main.c:3:17: "),
        ("#define foo __FILE__\n#pragma pack(foo)\nint x;\n", "main.c:2:17: "))
    for (c in places) {
        let err = source_error(c._0)
        t |> success(starts_with(err, c._1), "{c._0}: {err}")
    }
}

[test(description = "a pack or STDC pragma's annotation is passed by where clang's parser takes it - file scope, a statement's place, a record's members, any declaration specifiers, a compound statement's start for STDC - and refused elsewhere with clang's text at clang's place (clang 22.1.8 -fsyntax-only, probes in compare/pp/fixtures/pp6/pragma_operands)")]
def test_pragma_annotation_positions(t : T?) {
    let dir = "compare/pp/fixtures/pp6/pragma_operands"
    let cases = fixed_array(
        ("n03_pack_between_specifiers.c", ""), ("n04_pack_in_struct_body.c", ""), ("n05_pack_in_param_list.c", ""),
        ("n06_pack_after_lbrace.c", ""), ("n07_pack_before_rbrace.c", ""), ("n08_pack_after_label.c", ""),
        ("n09_two_annotations_macro.c", ""), ("n13_pack_in_struct_via_Pragma.c", ""), ("n15_pack_in_func_stmt_position.c", ""),
        ("p01_pack_Pragma_between_specifiers.c", ""), ("p02_pack_Pragma_in_param_list.c", ""), ("p03_pack_specs_applies.c", ""),
        ("p06_pack_member_specifiers.c", ""), ("p08_pack_after_type_in_param.c", ""), ("p09_pack_in_cast.c", ""),
        ("l3_pack_in_expr.c", "main.c:2:9: expected expression"), // clang refuses
        ("l4_pack_in_init.c", "main.c:2:9: expected expression"), // clang refuses
        ("n01_pack_Pragma_in_expr.c", "main.c:1:13: expected expression"), // clang refuses
        ("n02_pack_Pragma_in_init.c", "main.c:1:16: expected expression"), // clang refuses
        ("n08b_pack_after_label_rbrace.c", "main.c:3:1: expected statement"), // clang refuses
        ("n09b_two_annotations_in_expr.c", "main.c:2:13: expected expression"), // clang refuses
        ("n10_annotation_in_macro_arg.c", "main.c:2:14: expected ';' after top level declarator"), // clang refuses
        ("n11_stdc_Pragma_in_expr.c", "main.c:1:13: expected expression"), // clang refuses
        ("n12_stdc_in_param_list.c", "main.c:2:14: expected parameter declarator"), // clang refuses
        ("n14_pack_stmt_middle.c", "main.c:2:9: expected expression"), // clang refuses
        ("p04_pack_in_declarator.c", "main.c:2:9: expected identifier or '('"), // clang refuses
        ("p05_pack_before_eq.c", "main.c:1:6: expected ';' after top level declarator"), // clang refuses
        ("p07_stdc_between_specifiers.c", "main.c:2:14: expected identifier or '('"), // clang refuses
        ("p10_fenvround_in_expr.c", "main.c:2:34: expected expression"), // clang refuses
        ("p11_pack_after_struct_kw.c", "main.c:1:1: declaration of anonymous struct must be a definition")) // clang refuses
    for (c in cases) {
        t |> equal(source_error(fread(path_join(dir, c._0))), c._1, c._0)
    }
    // clang takes a pack as an `if`'s statement and before a record's `}`; a label then `}` alone is no error
    t |> equal(source_error("void f(void) \{ if (1)\n#pragma pack(2)\n;\}\nstruct S \{ char c;\n#pragma pack(2)\n\};\nvoid g(void) \{ l: \}\n"), "")
    // an `align=` annotation is taken where a pack's is but in declaration specifiers (clang 22.1.8 -fsyntax-only: probes d2/q1-q4)
    t |> equal(source_error("#pragma align=natural\nstruct T \{ char a;\n#pragma align=natural\nint b; \};\nvoid f(int y) \{\n#pragma align=natural\nint z = 1;\n#pragma align=natural\n z++;\n if (y)\n#pragma align=natural\n ;\n\}\n"), "")
    t |> equal(source_error("static\n#pragma align=natural\nint x;\n"), "main.c:2:9: expected identifier or '('") // clang refuses
    t |> equal(source_error("int g(int a,\n#pragma align=natural\n int b);\n"), "main.c:2:9: expected parameter declarator") // clang refuses
    t |> equal(source_error("int h(void) \{ return 1 +\n#pragma align=natural\n 2; \}\n"), "main.c:2:9: expected expression") // clang refuses
    // STDC between members, at a compound statement's start, at another statement's place; an ignored pack makes no
    // annotation; two annotations of one place keep their lines' order; an annotation stands before a split `::` and at
    // the unit's end (clang 22.1.8 -fsyntax-only: probes d1/ctl2, ctl2b, ctl6, ctl8, ctl12, ctl17, ctl19a, ctl19b, ctl20, ctl21)
    t |> equal(source_error("struct S \{ int a;\n#pragma STDC FENV_ROUND FE_UPWARD\n int b; \};\n"), "main.c:2:34: this pragma cannot appear in struct declaration") // clang refuses
    t |> equal(source_error("struct S \{ int a;\n#pragma STDC FP_CONTRACT ON\n int b; \};\n"), "main.c:2:14: this pragma cannot appear in struct declaration") // clang refuses
    t |> equal(source_error("void f(void) \{\n#pragma STDC FP_CONTRACT ON\n#pragma STDC FENV_ROUND FE_UPWARD\n\}\n"), "")
    t |> equal(source_error("void f(void) \{ int x = 0;\n#pragma STDC FENV_ACCESS ON\n\}\n"), "main.c:2:14: '#pragma STDC FENV_ACCESS' can only appear at file scope or at the start of a compound statement") // clang refuses
    t |> equal(source_error("void f(void) \{ int x = 0;\n#pragma STDC FP_CONTRACT ON\n\}\n"), "main.c:2:14: '#pragma fp_contract' can only appear at file scope or at the start of a compound statement") // clang refuses
    t |> equal(source_error("int x = 1 +\n#pragma pack(foo)\n2;\n"), "")
    t |> equal(source_error("int x = 1 +\n#pragma STDC FP_CONTRACT ON\n#pragma pack(1)\n2;\n"), "main.c:2:14: expected expression") // clang refuses
    t |> equal(source_error("int x = 1 +\n#pragma pack(1)\n#pragma STDC FP_CONTRACT ON\n2;\n"), "main.c:2:9: expected expression") // clang refuses
    t |> equal(source_error("int a = 1 ? 2\n#pragma pack(1)\n:: 3;\n"), "main.c:2:9: expected ':'") // clang refuses
    t |> equal(source_error("int a = 1 +\n#pragma pack(1)\n"), "main.c:2:9: expected expression") // clang refuses
    // a `ms_struct` annotation is taken at file scope, a compound statement's start and a statement's place, never among a
    // record's members (clang 22.1.8 -fsyntax-only: probes d1/ms_pos.c, ms2, ms9, ms13, ms14, ms_label_rbrace, op_pos)
    t |> equal(source_error("#pragma ms_struct on\nvoid f(int y) \{\n#pragma ms_struct off\nint z = 1;\n#pragma ms_struct on\n z++;\n if (y)\n#pragma ms_struct off\n ;\nl:\n#pragma ms_struct on\n z++;\n\}\n"), "")
    t |> equal(source_error("struct S \{ char a : 4;\n#pragma ms_struct on\n int b : 4; \};\n"), "main.c:2:9: this pragma cannot appear in struct declaration") // clang refuses
    t |> equal(source_error("int f(int a) \{ return a +\n#pragma ms_struct on\n 1; \}\n"), "main.c:2:9: expected expression") // clang refuses
    t |> equal(source_error("int f(\n#pragma ms_struct on\n int a);\n"), "main.c:2:9: expected parameter declarator") // clang refuses
    t |> equal(source_error("static\n#pragma ms_struct on\n int x;\n"), "main.c:2:9: expected identifier or '('") // clang refuses
    t |> equal(source_error("void f(void) \{\nl:\n#pragma ms_struct on\n\}\n"), "main.c:4:1: expected statement") // clang refuses
    t |> equal(source_error("struct S \{ int a;\n#pragma options align=natural\n int b; \};\nvoid g(void) \{\n#pragma options align=reset\n\}\n"), "")
}

[test(description = "a bad byte - `@`, a backquote, a stray backslash -, written or from a macro's body or argument, is no reader error: the parser refuses it by context with clang's text, at clang's place (clang 22 -fsyntax-only)")]
def test_bad_byte_by_context(t : T?) {
    let cases = fixed_array(
        ("int a = 1 @ 2;\n", "main.c:1:10: expected ';' after top level declarator"),
        ("#define AT @\nint b = AT;\n", "main.c:2:9: expected expression"),
        ("#define ID(x) x\nint c = ID(@);\n", "main.c:2:12: expected expression"),
        ("#define AT @\n#define ID(x) x\nint d = ID(AT);\n", "main.c:3:12: expected expression"),
        ("int e = 1 ` 2;\n", "main.c:1:10: expected ';' after top level declarator"),
        ("int f = 1 \\ 2;\n", "main.c:1:10: expected ';' after top level declarator"),
        ("void s1(void) \{ @; \}\n", "main.c:1:17: expected expression"),
        ("void s2(void) \{ int x; x = 1 @ 2; \}\n", "main.c:1:29: expected ';' after expression"),
        ("int f(int);\nvoid s3(void) \{ f(@); \}\n", "main.c:2:19: expected expression"),
        ("int f(int);\nvoid s4(void) \{ f(1 @); \}\n", "main.c:2:21: expected ')'"),
        ("int @ d1;\n", "main.c:1:5: expected identifier or '('"),
        ("#define AT @\nint *AT d2;\n", "main.c:2:6: expected identifier or '('"),
        ("int i1 = \{ @ \};\n", "main.c:1:12: expected expression"),
        ("int i2 = \{ 1 @ \};\n", "main.c:1:14: expected '\}'"),
        ("int s5(void) \{ return @; \}\n", "main.c:1:23: expected expression"),
        ("void s7(void) \{ if (@) ; \}\n", "main.c:1:21: expected expression"),
        ("void s10(void) \{ int z @; \}\n", "main.c:1:23: expected ';' at end of declaration"),
        ("int a2[@];\n", "main.c:1:8: expected expression"),
        ("@\n", "main.c:1:1: expected identifier or '('"),
        ("int s1(int x) \{ return x @; \}\n", "main.c:1:25: expected ';' after return statement"),
        ("void s2(void) \{ for (;;) \{ break @; \} \}\n", "main.c:1:33: expected ';' after break statement"),
        ("void s3(void) \{ for (;;) \{ continue @; \} \}\n", "main.c:1:36: expected ';' after continue statement"),
        ("void s4(void) \{ l: goto l @; \}\n", "main.c:1:26: expected ';' after goto statement"),
        ("void s5(void) \{ do ; while (0) @ \}\n", "main.c:1:31: expected ';' after do/while statement"),
        ("int g(int @);\n", "main.c:1:11: expected ')'"),
        ("int f(int, int);\nvoid s8(void) \{ f(1, `); \}\n", "main.c:2:22: expected expression"))
    for (c in cases) {
        t |> equal(source_error(c._0), c._1, c._0)
    }
}

[test(description = "a pp-token no C token is - a control byte or DEL, `#` and `##` (their digraphs too), an unterminated quote, an empty character constant, a backslash no UCN follows or one before a UCN no name starts with - written or from a macro's body or argument, is no reader error: the parser refuses it by context with clang's text, at clang's place (clang 22 -fsyntax-only)")]
def test_no_c_token_by_context(t : T?) {
    let cases = fixed_array(
        ("int a = 1 \x01 2;\n", "main.c:1:10: expected ';' after top level declarator"),
        ("int a = 1 \x7F 2;\n", "main.c:1:10: expected ';' after top level declarator"),
        ("#define C \x01\nint a = C;\n", "main.c:2:9: expected expression"),
        ("#define ID(x) x\nint a = ID(\x01);\n", "main.c:2:12: expected expression"),
        ("int a = \x01;\n", "main.c:1:9: expected expression"),
        ("\x01\n", "main.c:1:1: expected identifier or '('"),
        ("int a \x1B = 1;\n", "main.c:1:6: expected ';' after top level declarator"),
        ("int a = 1 # 2;\n", "main.c:1:10: expected ';' after top level declarator"),
        ("int a = # ;\n", "main.c:1:9: expected expression"),
        ("#define H #\nint a = H;\n", "main.c:2:9: expected expression"),
        ("#define ID(x) x\nint a = ID(#);\n", "main.c:2:12: expected expression"),
        ("int a = 1 ## 2;\n", "main.c:1:10: expected ';' after top level declarator"),
        ("#define ID(x) x\nint a = ID(##);\n", "main.c:2:12: expected expression"),
        ("#define HH # ## #\nint a = HH;\n", "main.c:2:9: expected expression"),
        ("int x; # \n", "main.c:1:8: expected identifier or '('"),
        ("void f(void) \{ # ; \}\n", "main.c:1:16: expected expression"),
        ("int x %: 1;\n", "main.c:1:6: expected ';' after top level declarator"),
        ("int x %:%: 1;\n", "main.c:1:6: expected ';' after top level declarator"),
        ("int a = 'x;\n", "main.c:1:9: expected expression"),
        ("int a = \"x;\n", "main.c:1:9: expected expression"),
        ("#define Q 'x\nint a = Q;\n", "main.c:2:9: expected expression"),
        ("#define Q \"x\nint a = Q;\n", "main.c:2:9: expected expression"),
        ("int a = 1 'x;\n", "main.c:1:10: expected ';' after top level declarator"),
        ("char *s = \"abc\n;\n", "main.c:1:11: expected expression"),
        ("void f(void) \{ 'a ; \}\n", "main.c:1:16: expected expression"),
        ("int a = '';\n", "main.c:1:9: expected expression"),
        ("int \\U00110000 = 1;\n", "main.c:1:5: expected identifier or '('"),
        ("int a = \\U00110000;\n", "main.c:1:9: expected expression"),
        ("int \\U0010FFFF = 1;\n", "main.c:1:5: expected identifier or '('"),
        ("int a = \\U0010FFFF;\n", "main.c:1:9: expected expression"),
        ("int a = \\\\U00110000;\n", "main.c:1:9: expected expression"))
    for (c in cases) {
        t |> equal(source_error(c._0), c._1, c._0)
    }
}

[test(description = "a missing `;` after a token a macro expansion made stands at the end of the outermost expansion it ends - after the object-like macro's name, after the call's `)`, through an argument's call - and, when the expansion goes on past it, at the bad token's own place (clang 22 -fsyntax-only)")]
def test_missing_semi_after_expansion(t : T?) {
    let cases = fixed_array(
        ("#define X 1\nint a = X @;\n", "main.c:2:10: expected ';' after top level declarator"),
        ("#define XX 12345\nint a = XX @;\n", "main.c:2:11: expected ';' after top level declarator"),
        ("#define TWO 1 + 2\nint a = TWO @;\n", "main.c:2:12: expected ';' after top level declarator"),
        ("#define F(x) x\nint a = F(1) @;\n", "main.c:2:13: expected ';' after top level declarator"),
        ("#define FOO(x) x\nint a = FOO(1) @;\n", "main.c:2:15: expected ';' after top level declarator"),
        ("#define F(x) x\nint a = F( 12345 ) @;\n", "main.c:2:19: expected ';' after top level declarator"),
        ("#define G(x) (x)\nint a = G(1) @;\n", "main.c:2:13: expected ';' after top level declarator"),
        ("#define F(x) x\nint a = F(\n  1\n  ) @;\n", "main.c:4:4: expected ';' after top level declarator"),
        ("#define X 1\nint f(void) \{ return X @; \}\n", "main.c:2:23: expected ';' after return statement"),
        ("#define X 1\nvoid f(void) \{ int x; x = X @ 2; \}\n", "main.c:2:28: expected ';' after expression"),
        ("#define X 1\nint a = X\n@;\n", "main.c:2:10: expected ';' after top level declarator"),
        ("#define AT @\nint a = 1 AT;\n", "main.c:2:10: expected ';' after top level declarator"),
        ("#define X 1\n#define AT @\nint a = X AT;\n", "main.c:3:10: expected ';' after top level declarator"),
        ("#define END 1 @\nint a = END;\n", "main.c:2:9: expected ';' after top level declarator"),
        ("#define F(x) x\nint a = F(1 @);\n", "main.c:2:13: expected ';' after top level declarator"),
        ("#define F(x) x\n#define X 1\nint a = F(X) @;\n", "main.c:3:13: expected ';' after top level declarator"),
        ("#define V int z\nvoid f(void) \{ V @; \}\n", "main.c:2:17: expected ';' at end of declaration"),
        ("#define F(x, y) x y\nint a = F(1, @);\n", "main.c:2:14: expected ';' after top level declarator"))
    for (c in cases) {
        t |> equal(source_error(c._0), c._1, c._0)
    }
}

[test(description = "a bad byte where a member, an enumerator, a parameter, a `case` or `default` label's `:` or a `for` clause's `;` stands is refused with clang's text for that site, at clang's place (clang 22 -fsyntax-only)")]
def test_bad_byte_by_site(t : T?) {
    let cases = fixed_array(
        ("struct S \{ int a; @ \};\n", "main.c:1:19: type name requires a specifier or qualifier"),
        ("struct S \{ int a @; \};\n", "main.c:1:17: expected ';' at end of declaration list"),
        ("enum E \{ A, @ \};\n", "main.c:1:13: expected identifier"),
        ("enum E \{ A @ \};\n", "main.c:1:12: expected '= constant-expression' or end of enumerator definition"),
        ("int a[1 @];\n", "main.c:1:9: expected ']'"),
        ("int b = (int @)1;\n", "main.c:1:14: expected ')'"),
        ("void f(int x) \{ if (x @) ; \}\n", "main.c:1:23: expected ')'"),
        ("void f(int x) \{ switch (x) \{ case 1 @: ; \} \}\n", "main.c:1:36: expected ':' after 'case'"),
        ("int c = sizeof(@);\n", "main.c:1:16: expected expression"),
        ("void f(void) \{ while (@) ; \}\n", "main.c:1:23: expected expression"),
        ("int d = 1 ? @ : 2;\n", "main.c:1:13: expected expression"),
        ("typedef int T @;\n", "main.c:1:14: expected ';' after top level declarator"),
        ("void f(void) \{ int x = 1 @ \}\n", "main.c:1:25: expected ';' at end of declaration"),
        ("int f(int a, @);\n", "main.c:1:14: expected parameter declarator"),
        ("void f(void) \{ for (int i = 0 @; ;) ; \}\n", "main.c:1:31: expected ';' in 'for' statement specifier"),
        ("struct S \{ int a : 1 @; \};\n", "main.c:1:21: expected ';' at end of declaration list"),
        ("int e = (1 @);\n", "main.c:1:12: expected ')'"),
        ("void f(void) \{ @ \}\n", "main.c:1:16: expected expression"),
        ("void f(void) \{ x: @ \}\n", "main.c:1:19: expected expression"),
        ("enum E \{ A = 1 @ \};\n", "main.c:1:16: expected '\}' or ','"),
        ("void f(int x) \{ switch (x) \{ default @: ; \} \}\n", "main.c:1:37: expected ':' after 'default'"),
        ("void f(int i) \{ for (i = 0 @; ;) ; \}\n", "main.c:1:28: expected ';' in 'for' statement specifier"),
        ("void f(void) \{ for (;1 @;) ; \}\n", "main.c:1:24: expected ';' in 'for' statement specifier"),
        ("void f(void) \{ for (;;1 @) ; \}\n", "main.c:1:25: expected ')'"),
        ("void f(int x) \{ switch (x) \{ case 1 ... 2 @: ; \} \}\n", "main.c:1:42: expected ':' after 'case'"),
        ("struct S \{ int a, @; \};\n", "main.c:1:19: expected member name or ';' after declaration specifiers"),
        ("void f(void) \{ for (int i = 0, j @; ;) ; \}\n", "main.c:1:34: expected ';' in 'for' statement specifier"),
        ("enum E \{ A, B @ \};\n", "main.c:1:15: expected '= constant-expression' or end of enumerator definition"),
        ("#define X 1\nvoid f(int x) \{ switch (x) \{ case X @: ; \} \}\n", "main.c:2:36: expected ':' after 'case'"),
        ("struct S \{ int @; \};\n", "main.c:1:16: expected member name or ';' after declaration specifiers"),
        ("struct S \{ int *@; \} s;\n", "main.c:1:17: expected member name or ';' after declaration specifiers"),
        ("struct S \{ int (@); \} s;\n", "main.c:1:17: expected member name or ';' after declaration specifiers"),
        ("struct S \{ int (*@)(void); \} s;\n", "main.c:1:18: expected member name or ';' after declaration specifiers"),
        ("void f(void) \{ struct S \{ int *@; \} s; \}\n", "main.c:1:32: expected member name or ';' after declaration specifiers"),
        ("struct S \{ int a : @; \} s;\n", "main.c:1:20: expected expression"),
        ("int *@;\n", "main.c:1:6: expected identifier or '('"),
        ("void g(void) \{ struct S \{ int a : sizeof((\{ int *@; 1; \})); \} s; \}\n", "main.c:1:50: expected identifier or '('"),
        ("struct S \{ void (*f)(int *@); \} s;\n", "main.c:1:27: expected ')'"),
        ("struct S \{ void (*f)(int (@)); \} s;\n", "main.c:1:27: expected ')'"))
    for (c in cases) {
        t |> equal(source_error(c._0), c._1, c._0)
    }
}

[test(description = "a bad byte inside an __attribute__'s parentheses is refused where clang's attribute parser meets it: a name's `)`, an argument's expression, a string-literal argument, a type argument, availability's clauses (clang 22 -fsyntax-only)")]
def test_bad_byte_in_attribute(t : T?) {
    let cases = fixed_array(
        ("__attribute__((@)) int x;\n", "main.c:1:16: expected ')'"),
        ("__attribute__((aligned(@))) int x;\n", "main.c:1:24: expected expression"),
        ("int x __attribute__((unused, @));\n", "main.c:1:29: expected ')'"),
        ("__attribute__((deprecated(\"a\" @))) int x;\n", "main.c:1:30: expected ')'"),
        ("struct __attribute__((@)) S \{ int a; \};\n", "main.c:1:23: expected ')'"),
        ("__attribute__((\x01)) int x;\n", "main.c:1:16: expected ')'"),
        ("__attribute__((#)) int x;\n", "main.c:1:16: expected ')'"),
        ("#define Q \"\n__attribute__((Q)) int x;\n", "main.c:2:16: expected ')'"),
        ("__attribute__((aligned((1 @)))) int x;\n", "main.c:1:27: expected ')'"),
        ("__attribute__((aligned(1 + @))) int x;\n", "main.c:1:28: expected expression"),
        ("__attribute__((unused @)) int x;\n", "main.c:1:22: expected ')'"),
        ("__attribute__((aligned(1),@)) int x;\n", "main.c:1:27: expected ')'"),
        ("__attribute__(( (@) )) int x;\n", "main.c:1:16: expected ')'"),
        ("__attribute__((deprecated(@))) int x;\n", "main.c:1:27: expected string literal as argument of 'deprecated' attribute"),
        ("__attribute__((__section__(@))) void f(void);\n", "main.c:1:28: expected string literal as argument of '__section__' attribute"),
        ("__attribute__((deprecated(\"a\", @))) int x;\n", "main.c:1:32: expected string literal as argument of 'deprecated' attribute"),
        ("__attribute__((enable_if(1, @))) void f(void);\n", "main.c:1:29: expected string literal as argument of 'enable_if' attribute"),
        ("__attribute__((section(\"a\", @))) int x;\n", "main.c:1:29: expected expression"),
        ("__attribute__((format(printf @))) void f(const char*, ...);\n", "main.c:1:29: expected ')'"),
        ("__attribute__((vec_type_hint(@))) void f(void);\n", "main.c:1:30: expected a type"),
        ("__attribute__((availability(@))) void f(void);\n", "main.c:1:29: expected a platform name, e.g., 'macos'"),
        ("__attribute__((availability(macos, @))) void f(void);\n", "main.c:1:36: expected 'introduced', 'deprecated', or 'obsoleted'"),
        ("__attribute__((availability(macos, introduced=@))) void f(void);\n", "main.c:1:47: expected a version of the form 'major[.minor[.subminor]]'"),
        ("__attribute__((availability(macos, message=@))) void f(void);\n", "main.c:1:44: expected string literal for optional message in 'availability' attribute"),
        ("__attribute__((availability(macos, replacement=@))) void f(void);\n", "main.c:1:48: expected string literal for optional message in 'availability' attribute"),
        ("__attribute__((availability(macos, introduced=10.4 @))) void f(void);\n", "main.c:1:52: expected ')'"),
        ("__attribute__((availability(macos, strict @))) void f(void);\n", "main.c:1:43: expected ')'"),
        ("__attribute__((availability(macos @))) void f(void);\n", "main.c:1:34: expected ','"),
        ("__attribute__((aligned)) int x @;\n", "main.c:1:31: expected ';' after top level declarator"))
    for (c in cases) {
        t |> equal(source_error(c._0), c._1, c._0)
    }
}

[test(description = "a bad byte where a specifier list with no type specifier wants its type or declarator is clang's error for that site, before the implicit-int refusal (clang 22 -fsyntax-only)")]
def test_bad_byte_after_untyped_specifiers(t : T?) {
    let cases = fixed_array(
        ("const @ int x;\n", "main.c:1:7: expected identifier or '('"),
        ("void f(void) \{ const @ \}\n", "main.c:1:22: expected identifier or '('"),
        ("__attribute__((aligned)) @ int x;\n", "main.c:1:26: expected identifier or '('"),
        ("struct S \{ const @; \};\n", "main.c:1:18: expected member name or ';' after declaration specifiers"),
        ("int a = sizeof(const @);\n", "main.c:1:22: expected ')'"),
        ("int b = (const @)1;\n", "main.c:1:16: expected ')'"),
        ("typeof(const @) x;\n", "main.c:1:14: expected ')'"),
        ("void f(const @);\n", "main.c:1:14: type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int"),
        ("struct T \{ int a; \}; int a = __builtin_offsetof(const @, a);\n", "main.c:1:55: expected a type"),
        ("int a = __builtin_types_compatible_p(int, const @);\n", "main.c:1:49: expected a type"),
        ("int f(a) const @ int a; \{ return a; \}\n", "main.c:1:16: expected identifier or '('"))
    for (c in cases) {
        t |> equal(source_error(c._0), c._1, c._0)
    }
}

[test(description = "a missing ';' after a token that ends a call started inside an object-like macro's body and closed in the file stands past that call's ')', not at the macro's name (clang 22 -fsyntax-only)")]
def test_missing_semi_after_inner_call(t : T?) {
    let cases = fixed_array(
        ("#define F(a) a\n#define O F(\nint x = O 1) @\n", "main.c:3:13: expected ';' after top level declarator"),
        ("#define F(a) a\n#define O F(\n#define P O\nint x = P 1) @\n", "main.c:4:13: expected ';' after top level declarator"),
        ("#define F(a) a\n#define O(b) F(b\nint x = O(1)) @\n", "main.c:3:14: expected ';' after top level declarator"),
        ("#define F(a) a\n#define O F(\nvoid f(void) \{ int x = O 1) @ \}\n", "main.c:3:28: expected ';' at end of declaration"),
        ("#define F(a) a\n#define OBJ F(1)\nint x = OBJ @\n", "main.c:3:12: expected ';' after top level declarator"),
        ("#define F(a) a\n#define G(a) F(a)\nint x = G(1) @\n", "main.c:3:13: expected ';' after top level declarator"))
    for (c in cases) {
        t |> equal(source_error(c._0), c._1, c._0)
    }
}

[test(description = "a bad byte after a tag body, a _Static_assert, an asm statement or a function declarator is clang's error for that construct, at the end of the token before or at the bad byte as clang places it (clang 22 -fsyntax-only)")]
def test_bad_byte_after_construct(t : T?) {
    let cases = fixed_array(
        ("struct S \{ int a; \} @\n", "main.c:1:20: expected ';' after struct"),
        ("union U \{ int a; \} @\n", "main.c:1:19: expected ';' after union"),
        ("enum E \{ A \} @\n", "main.c:1:13: expected ';' after enum"),
        ("void f(void) \{ struct S \{ int a; \} @ \}\n", "main.c:1:35: expected ';' after struct"),
        ("struct T \{ struct S \{ int a; \} @ \};\n", "main.c:1:31: expected ';' after struct"),
        ("struct S \{ int a; \} __attribute__((packed)) @\n", "main.c:1:44: expected ';' after struct"),
        ("typedef struct \{ int a; \} @\n", "main.c:1:26: expected ';' after struct"),
        ("int a = sizeof(struct \{ int a; \} @);\n", "main.c:1:33: expected ';' after struct"),
        ("void f(struct S \{ int a; \} @);\n", "main.c:1:27: expected ';' after struct"),
        ("int b = (enum \{ A \} @)1;\n", "main.c:1:20: expected ';' after enum"),
        ("_Static_assert(1, \"x\") @\n", "main.c:1:23: expected ';' after '_Static_assert'"),
        ("void f(void) \{ _Static_assert(1, \"x\") @ \}\n", "main.c:1:38: expected ';' after '_Static_assert'"),
        ("struct T \{ _Static_assert(1, \"x\") @ \};\n", "main.c:1:34: expected ';' after '_Static_assert'"),
        ("_Static_assert(1 @, \"x\");\n", "main.c:1:17: expected ','"),
        ("void f(void) \{ __asm__(\"nop\") @ \}\n", "main.c:1:30: expected ';' after asm statement"),
        ("void f(void) \{ __asm__ volatile (\"nop\" : : ) @ \}\n", "main.c:1:45: expected ';' after asm statement"),
        ("int f(void) @\n", "main.c:1:13: expected function body after function declarator"),
        ("void g(void) \{ \} int f(int a) @\n", "main.c:1:31: expected function body after function declarator"),
        ("typedef int f(void) @\n", "main.c:1:21: expected function body after function declarator"),
        ("extern int f(int) @\n", "main.c:1:19: expected function body after function declarator"),
        ("int f(void) __attribute__((noinline)) @\n", "main.c:1:39: expected function body after function declarator"),
        ("int (*f(void))(void) @\n", "main.c:1:22: expected function body after function declarator"),
        ("int f(a) @ int a; \{ return a; \}\n", "main.c:1:10: expected function body after function declarator"),
        ("int f(a) int a; @ \{ return a; \}\n", "main.c:1:17: expected function body after function declarator"),
        ("int f(a, b) int a; @ int b; \{ return a; \}\n", "main.c:1:10: parameter 'b' was not declared, defaults to 'int'; ISO C99 and later do not support implicit int"),
        ("int f(void) asm(\"g\") @\n", "main.c:1:21: expected ';' after top level declarator"),
        ("int x, f(void) @\n", "main.c:1:15: expected ';' after top level declarator"),
        ("void g(void) \{ int f(void) @ \}\n", "main.c:1:27: expected ';' at end of declaration"),
        ("struct S \{ int a; \} const @\n", "main.c:1:27: expected identifier or '('"))
    for (c in cases) {
        t |> equal(source_error(c._0), c._1, c._0)
    }
}

[test(description = "an asm goto is read whole, its labels after a fourth ':' too, and refused at its goto once the unit is read, as Dumper A refuses it: a bad byte in it or past it is clang's error first, an earlier refusal stands before a later one (clang 22 -fsyntax-only: probes fixup_b/E1)")]
def test_asm_goto_read_before_refusal(t : T?) {
    let cases = fixed_array(
        ("void f(void) \{ asm goto (\"nop\" : : : : l); l: ; @ \}\n", "main.c:1:49: expected expression"),
        ("void f(void) \{ asm goto (\"nop\" : : : : l @); l: ; \}\n", "main.c:1:42: expected ')'"),
        ("void f(void) \{ asm goto (\"nop\" : : : : @); l: ; \}\n", "main.c:1:40: expected identifier"),
        ("void f(void) \{ asm goto (\"nop\" : : : : l) @ l: ; \}\n", "main.c:1:42: expected ';' after asm statement"),
        ("void f(void) \{ asm goto (\"nop\" : : : : l, m); l: m: ; \}\n", "main.c:1:20: asm goto is not parsed"),
        ("void f(void) \{ asm volatile goto inline (\"nop\" : : : : l); l: ; \}\n", "main.c:1:29: asm goto is not parsed"),
        ("void f(void) \{ asm goto (\"nop\"); \}\n", "main.c:1:20: asm goto is not parsed"),
        ("void f(void) \{ asm goto (\"nop\" : : : : l); l: ; \}\nvoid g(void) \{ _Atomic(int) x; \}\n", "main.c:1:20: asm goto is not parsed"))
    for (c in cases) {
        t |> equal(source_error(c._0), c._1, c._0)
    }
}

// units where an expression 513 nodes deep (`C_MAX_EXPR_DEPTH` + 1) stands before or after a held
// asm goto refusal or a read error in a loop hint's count expression, with the error each gives first
def private depth_priority_rows() : array<tuple<string; string>> {
    let deep = "a{repeat(" + a", 512)}"
    let refusal = "an expression deeper than 512 levels is not converted (a converter limit: clang accepts it)"
    return <- [
        ("int f(int a) \{ asm goto (\"nop\" : : : : l); l: return {deep}; \}\n", "main.c:1:20: asm goto is not parsed"),
        ("int f(int a) \{ int s = {deep}; asm goto (\"nop\" : : : : l); l: return s; \}\n", "main.c:1:2070: {refusal}"),
        ("int f(int a) \{\n#pragma clang loop unroll_count(1e + 1)\n    for (;;) a = {deep};\n    return a;\n\}\n", "main.c:2:34: exponent has no digits"),
        ("int f(int a) \{\n    a = {deep};\n#pragma clang loop unroll_count(1e + 1)\n    for (;;) a++;\n    return a;\n\}\n", "main.c:2:2055: {refusal}")]
}

[test(description = "the expression depth refusal and an error held from earlier: an asm goto's refusal held before the deep expression is the error, and the depth refusal before an asm goto is; a loop hint count expression's read error ends the tokens, so the deep expression after it is never read and the hint's error stands, while a deep expression before the hint is refused first")]
def test_expression_depth_after_held_error(t : T?) {
    var inscope rows <- depth_priority_rows()
    for (row in rows) {
        t |> equal(source_error(row._0), row._1, slice(row._0, 0, 60))
    }
}

[test(description = "a bad byte where a member, label, parameter or asm operand name, a field designator, an asm or static_assert string literal, a type, or an attribute's or a declarator's parenthesis stands gets clang's text for that site (clang 22 -fsyntax-only)")]
def test_bad_byte_site_texts(t : T?) {
    let cases = fixed_array(
        ("struct S \{ int a; \} s; int b = s.@;\n", "main.c:1:34: expected identifier"),
        ("struct S \{ int a; \} *p; int b = p->@;\n", "main.c:1:36: expected identifier"),
        ("struct S \{ int a; \}; int c = __builtin_offsetof(struct S, @);\n", "main.c:1:59: expected identifier"),
        ("struct S \{ int a; \}; int c = __builtin_offsetof(struct S, a.@);\n", "main.c:1:61: expected identifier"),
        ("struct S \{ int a; \}; int c = __builtin_offsetof(struct S @, a);\n", "main.c:1:57: expected ','"),
        ("void f(void) \{ goto @; \}\n", "main.c:1:21: expected identifier"),
        ("void f(void *q) \{ goto *@; \}\n", "main.c:1:25: expected expression"),
        ("void f(void *q) \{ goto *q @ \}\n", "main.c:1:26: expected ';' after goto statement"),
        ("struct S \{ int a; \} s = \{ .@ = 1 \};\n", "main.c:1:28: expected a field designator, such as '.field = 4'"),
        ("struct S \{ int a; \} s = \{ .a @ 1 \};\n", "main.c:1:30: expected '=' or another designator"),
        ("int f(a, @) int a; \{ return a; \}\n", "main.c:1:10: expected identifier"),
        ("void g(void) \{ int x; __asm__(\"nop\" : [@] \"=r\" (x)); \}\n", "main.c:1:40: expected identifier"),
        ("void g(void) \{ int x; __asm__(\"nop\" : \"=r\" @ (x)); \}\n", "main.c:1:44: expected '(' after 'asm operand'"),
        ("void g(void) \{ int x; __asm__(\"nop\" : [o] @ \"=r\" (x)); \}\n", "main.c:1:43: expected string literal in 'asm'"),
        ("void g(void) \{ __asm__(\"nop\" : : : @); \}\n", "main.c:1:36: expected ')'"),
        ("void g(void) \{ __asm__(\"nop\" ::: \"memory\", @); \}\n", "main.c:1:44: expected string literal in 'asm'"),
        ("void g(void) \{ __asm__ @ (\"nop\"); \}\n", "main.c:1:24: expected 'volatile', 'inline', 'goto', or '('"),
        ("void g(void) \{ __asm__ volatile (@); \}\n", "main.c:1:34: expected string literal in 'asm'"),
        ("_Static_assert(1, @);\n", "main.c:1:19: expected string literal for diagnostic message in static_assert"),
        ("int x asm(@);\n", "main.c:1:11: expected string literal in 'asm'"),
        ("struct S \{ int a; \}; int c = __builtin_offsetof(@, a);\n", "main.c:1:49: expected a type"),
        ("int x = __builtin_types_compatible_p(int, @);\n", "main.c:1:43: expected a type"),
        ("int x = __builtin_types_compatible_p(int @, int);\n", "main.c:1:42: expected ')'"),
        ("__attribute__ @ int x;\n", "main.c:1:14: expected '(' after 'attribute'"),
        ("__attribute__(@) int x;\n", "main.c:1:15: expected '(' after '('"),
        ("__attribute__((vec_type_hint(int @))) void f(void);\n", "main.c:1:34: expected ')'"),
        ("struct @ x;\n", "main.c:1:1: declaration of anonymous struct must be a definition"),
        ("union @ \{ int a; \} u;\n", "main.c:1:1: declaration of anonymous union must be a definition"),
        ("enum @ \{ A \} e;\n", "main.c:1:6: expected identifier or '\{'"),
        ("void f(int (@));\n", "main.c:1:13: expected ')'"),
        ("void f(int (__attribute__((unused)) @));\n", "main.c:1:37: expected ')'"),
        ("int n = sizeof(int (__attribute__((unused)) @));\n", "main.c:1:45: expected ')'"),
        ("int a = sizeof(int (@));\n", "main.c:1:21: expected ')'"),
        ("void f(int (*)(@));\n", "main.c:1:16: expected parameter declarator"),
        ("void f(int x, __attribute__((unused)) @);\n", "main.c:1:15: expected parameter declarator"),
        ("void f(__attribute__((unused)) @);\n", "main.c:1:8: expected parameter declarator"))
    for (c in cases) {
        t |> equal(source_error(c._0), c._1, c._0)
    }
}

[test(description = "a file-scope asm is read to its ';' before its refusal, so a bad byte in it is clang's error first (clang 22 -fsyntax-only)")]
def test_file_scope_asm_bad_byte(t : T?) {
    let cases = fixed_array(
        ("__asm__(@);\n", "main.c:1:9: expected string literal in 'asm'"),
        ("__asm__ @ (\"nop\");\n", "main.c:1:9: expected '(' after 'asm'"),
        ("__asm__(\"nop\" @);\n", "main.c:1:15: expected ')'"),
        ("__asm__(\"nop\") @\n", "main.c:1:15: expected ';' after top-level asm block"),
        ("__asm__(L\"nop\" @);\n", "main.c:1:16: cannot use wide string literal in 'asm'"),
        ("__asm__ inline(\"\");\n", "main.c:1:9: meaningless 'inline' on asm outside function"),
        ("__asm__ goto(\"\");\n", "main.c:1:9: meaningless 'goto' on asm outside function"),
        ("__asm__(\"nop\");\n", "main.c:1:1: a file-scope asm is not parsed"))
    for (c in cases) {
        t |> equal(source_error(c._0), c._1, c._0)
    }
}

// the -ast-dump spelling of what `b` changes from `a`, field by field, in clang's order
def private fp_changes(a, b : CFpOptions) : string {
    let rounds = fixed_array("", "towardzero", "tonearest", "upward", "downward", "tonearestaway", "")
    let ra = a.round == PpFpRound.dynamic ? PpFpRound.unset : a.round
    let rb = b.round == PpFpRound.dynamic ? PpFpRound.unset : b.round
    let ca = a.contract == PpFpContract.unset ? PpFpContract.on : a.contract
    let cb = b.contract == PpFpContract.unset ? PpFpContract.on : b.contract
    let ea = a.eval_method == PpFpEval.unset ? PpFpEval.source : a.eval_method
    let eb = b.eval_method == PpFpEval.unset ? PpFpEval.source : b.eval_method
    var parts : array<string>
    if (ca != cb) {
        parts |> push("FPContractMode={int(cb) - 1}")
    }
    if (a.fenv_access != b.fenv_access) {
        parts |> push("RoundingMath={b.fenv_access ? 1 : 0}")
    }
    if (ra != rb) {
        parts |> push("ConstRoundingMode={rounds[int(rb)]}")
    }
    if (a.exceptions != b.exceptions) {
        parts |> push("SpecifiedExceptionMode={int(b.exceptions) - 1}")
    }
    if (a.fenv_access != b.fenv_access) {
        parts |> push("AllowFEnvAccess={b.fenv_access ? 1 : 0}")
    }
    let flags = [("AllowFPReassociate", a.reassociate, b.reassociate), ("NoHonorNaNs", a.no_nans, b.no_nans), ("NoHonorInfs", a.no_infs, b.no_infs),
                 ("NoSignedZero", a.no_signed_zeros, b.no_signed_zeros), ("AllowReciprocal", a.reciprocal, b.reciprocal), ("AllowApproxFunc", a.approx_func, b.approx_func)]
    for (f in flags) {
        if (f._1 != f._2) {
            parts |> push("{f._0}={f._2 ? 1 : 0}")
        }
    }
    if (ea != eb) {
        parts |> push("FPEvalMethod={int(eb) - 1}")
    }
    if (a.cx_limited_range != b.cx_limited_range) {
        parts |> push("ComplexRange={b.cx_limited_range ? 3 : 0}")
    }
    return join(parts, " ")
}

// per compound statement of C source `text`, in source order, its floating-point options spelled as clang's
// -ast-dump spells the changes its compound statement holds: a function body's from the default, a nested one's
// from those of the compound statement it stands in; the parse's error when it fails
def private fp_compounds(text : string) : string {
    var mem = new PpMemoryProvider()
    mem->add("main.c", text)
    var p : CParser
    c_parser_open_source(p, mem, "main.c", array<string>(), array<string>())
    c_unit(p)
    return "error: {p.err}" if (p.failed)
    var outer : array<CFpOptions>
    var parts : array<string>
    for (t in range(length(p.unit.toks))) {
        if (p.unit.toks[t].kind == int(CTok.LBRACE)) {
            let o = c_fp_at(p, t)
            parts |> push(fp_changes(empty(outer) ? CFpOptions() : outer[length(outer) - 1], o))
            outer |> push(o)
        } elif (p.unit.toks[t].kind == int(CTok.RBRACE)) {
            outer |> pop()
        }
    }
    return join(parts, "; ")
}

[test(description = "the floating-point options in force in each compound statement - the STDC pragmas, `clang fp`, `float_control` with its stack across functions, a nested block's own options ending at its `}` - are clang's: each compound statement's changes spelled as clang's -ast-dump spells them, MathErrno, which `float_control(precise, on)` sets to the default, left out (clang 22.1.8 -ast-dump: probe fp1/state.c)")]
def test_fp_options_state(t : T?) {
    t |> equal(fp_compounds("void a(void) \{\n#pragma STDC FP_CONTRACT OFF\n#pragma STDC CX_LIMITED_RANGE ON\n\}\nvoid b(void) \{\n#pragma STDC FENV_ROUND FE_UPWARD\n#pragma clang fp reassociate(on) reciprocal(on) exceptions(maytrap)\n    \{\n#pragma STDC FENV_ROUND FE_TOWARDZERO\n    \}\n    \{ \}\n\}\nvoid c(void) \{\n#pragma STDC FENV_ACCESS ON\n#pragma clang fp eval_method(double) contract(fast)\n\}\nvoid d(void) \{\n#pragma float_control(precise, off)\n    \{\n#pragma float_control(precise, on)\n    \}\n\}\nvoid e(void) \{\n#pragma float_control(except, on)\n#pragma STDC FENV_ROUND FE_DOWNWARD\n\}\n#pragma float_control(push)\n#pragma clang fp eval_method(extended) exceptions(maytrap)\n#pragma STDC FENV_ROUND FE_TONEARESTFROMZERO\nvoid f(void) \{ \}\n#pragma float_control(precise, off, push)\nvoid g(void) \{ \}\n#pragma float_control(pop)\nvoid h(void) \{ \}\n#pragma float_control(pop)\nvoid i(void) \{\n#pragma STDC FENV_ACCESS ON\n#pragma clang fp exceptions(ignore)\n#pragma STDC FENV_ROUND FE_TONEAREST\n\}\n"),
               "FPContractMode=0 ComplexRange=3; ConstRoundingMode=upward SpecifiedExceptionMode=1 AllowFPReassociate=1 AllowReciprocal=1; ConstRoundingMode=towardzero; ; FPContractMode=2 RoundingMath=1 AllowFEnvAccess=1 FPEvalMethod=1; FPContractMode=2 AllowFPReassociate=1 NoHonorNaNs=1 NoHonorInfs=1 NoSignedZero=1 AllowReciprocal=1 AllowApproxFunc=1; FPContractMode=1 AllowFPReassociate=0 NoHonorNaNs=0 NoHonorInfs=0 NoSignedZero=0 AllowReciprocal=0 AllowApproxFunc=0; ConstRoundingMode=downward SpecifiedExceptionMode=2; ConstRoundingMode=tonearestaway SpecifiedExceptionMode=1 FPEvalMethod=2; FPContractMode=2 ConstRoundingMode=tonearestaway SpecifiedExceptionMode=1 AllowFPReassociate=1 NoHonorNaNs=1 NoHonorInfs=1 NoSignedZero=1 AllowReciprocal=1 AllowApproxFunc=1 FPEvalMethod=2; ConstRoundingMode=tonearestaway SpecifiedExceptionMode=1 FPEvalMethod=2; RoundingMath=1 ConstRoundingMode=tonearest SpecifiedExceptionMode=0 AllowFEnvAccess=1")
}
