options gen2
options stack = 262144
require dastest/testing_boost public
require strings
require daslib/strings_boost
require ../c_ir.das

//! `frontend/c_records.das`'s `c_tag_names` over untagged records and enums a typedef names: the
//! same typedef name naming another in another function or block takes the first numbered name the
//! unit does not spell, in source order with the tags of its spelling, as Dumper A names them.

// the table's records and enums of unit `text` (named `t.c`) in order, each its kind, name and
// size, `;`-separated; `error: ` and the builder's error, or `parse error: ` and the parser's
def private records_of(text : string) : string {
    var p : CParser
    c_parser_open_text(p, text, "t.c", false)
    let u = c_unit(p)
    return "parse error: {p.err}" if (p.failed)
    var r = new CIr
    c_ir_open(*r, target_lp64_linux(), "")
    let listed = !c_ir_unit(*r, p, u) ? "error: {r.err}" : join([for (t in r.tu.types); t.k == "enum" ? "enum {t.name} '{t.spell}'" : "{t.k} {t.name} {t.size}"; where t.k == "struct" || t.k == "union" || t.k == "enum"], "; ")
    delete_tu(r.tu)
    unsafe {
        delete r
    }
    return listed
}

[test(description = "one typedef name naming untagged structs in two functions, sibling blocks, nested blocks and beside a file-scope one: the first keeps the name, each later one in source order the first numbered name free (clang 22.1.8 and Dumper A: record probes a-d)")]
def test_typedef_named_records_numbered(t : T?) {
    t |> equal(records_of("int f(void) \{ typedef struct \{ short a; char b; \} R; return sizeof(R); \} int g(void) \{ typedef struct \{ long a; char b; \} R; return sizeof(R); \}"), "struct R 4; struct R1 16")
    t |> equal(records_of("int f(void) \{ \{ typedef struct \{ short a; \} R; R r; \} \{ typedef struct \{ long a; \} R; R r; \} return 0; \}"), "struct R 2; struct R1 8")
    t |> equal(records_of("int f(void) \{ typedef struct \{ short a; \} R; \{ typedef struct \{ long a; \} R; R i; \} R o; return sizeof(o); \}"), "struct R 2; struct R1 8")
    t |> equal(records_of("typedef struct \{ int x; \} R; int f(void) \{ typedef struct \{ double d; \} R; R r; return sizeof(r); \} R g;"), "struct R 4; struct R1 8")
}

[test(description = "three and more, beside tags of their spelling, a user `struct R1` stepped over, identical layouts, unions and pointer typedefs (clang 22.1.8 and Dumper A: record probes e, g, i, j, f)")]
def test_typedef_named_records_forms(t : T?) {
    t |> equal(records_of("int f(void) \{ typedef struct \{ char a; \} R; return sizeof(R); \} int g(void) \{ typedef struct \{ short a; \} R; return sizeof(R); \} int h(void) \{ typedef struct \{ long a; \} R; return sizeof(R); \}"), "struct R 1; struct R1 2; struct R2 8")
    t |> equal(records_of("int f(void) \{ typedef struct \{ char a; \} R; return sizeof(R); \} int g(void) \{ struct R \{ short a; \}; return sizeof(struct R); \} int h(void) \{ typedef struct \{ long a; \} R; return sizeof(R); \}"), "struct R 1; struct R1 2; struct R2 8")
    t |> equal(records_of("struct R1 \{ int z; \}; int f(void) \{ typedef struct \{ short a; \} R; return sizeof(R); \} int g(void) \{ typedef struct \{ long a; \} R; return sizeof(R); \}"), "struct R1 4; struct R 2; struct R2 8")
    t |> equal(records_of("int f(void) \{ typedef struct \{ int a; \} S; return sizeof(S); \} int g(void) \{ typedef struct \{ int a; \} S; return sizeof(S); \}"), "struct S 4; struct S1 4")
    t |> equal(records_of("int f(void) \{ typedef union \{ short a; \} U; return sizeof(U); \} int g(void) \{ typedef union \{ long a; \} U; return sizeof(U); \}"), "union U 2; union U1 8")
    t |> equal(records_of("int f(void) \{ typedef struct \{ short a; \} *P; return sizeof(*(P)0); \} int g(void) \{ typedef struct \{ long a; \} *P; return sizeof(*(P)0); \}"), "struct  2; struct  8")
}

[test(description = "one typedef name naming untagged enums in three functions, the enumerators' names the same or not: `enum E`, `enum E1`, `enum E2`, each spelled by its name (clang 22.1.8 and Dumper A: record probes f_enum, f_enum_same_names)")]
def test_typedef_named_enums_numbered(t : T?) {
    t |> equal(records_of("int f(void) \{ typedef enum \{ A, B \} E; return B; \} int g(void) \{ typedef enum \{ C = 5, D \} E; return D; \} int h(void) \{ typedef enum \{ A = 7, B \} E; return B; \}"), "enum E 'enum E'; enum E1 'enum E1'; enum E2 'enum E2'")
}
