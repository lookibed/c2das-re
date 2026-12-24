options gen2
options indenting = 4
options stack = 262144
require dastest/testing_boost public
require strings
require daslib/strings_boost
require daslib/enum_trait
require ../c_ir.das
require ../c_dump.das

//! The parser contract's test (`ARCHITECTURE_PARSER_CONTRACT.md`): every value of `CParserKind`
//! reads the same rows, each with one expectation and with what clang 22.1.8 says of the input
//! (`-std=gnu17`, linux): its first error's line, column and text, or `accepted`.

// a unit and the tokens the preprocessor hands the parser: kind, spelling, place, `*` where a macro made it
let private TOKENS_TEXT = "#define SUM(x) (x + 1)\n#pragma pack(4)\nint a = SUM(2);\n"
let private TOKENS = "#pack@2:9 303:int@3:1 256:a@3:5 61:=@3:7 40:(@3:9* 257:2@3:9* 43:+@3:9* 257:1@3:9* 41:)@3:9* 59:;@3:15 0:@3:16"

// units with the whole reading `c_reading_dump` gives: the tree with every field, the end cursor, the
// typedef-name table and the side tables, after an error the prefix read again; `<name>` stands for the
// number of symbol `name`
let private READING_ROWS = fixed_array(
    ("typedef int T;\nint f(T n) \{\n#pragma clang loop unroll_count(1 + 1)\n    while (n) n = n - 1;\n    return (T)n;\n\}\n", "accepted", "root UNIT tok=0 last=-1 op=0 a=* b=-1 c=-1 d=-1
  a[0] DECL tok=0 last=-1 op=0 a=* b=* c=-1 d=-1
    a[0] SPEC_KEYWORD tok=0 last=-1 op=330 a=-1 b=-1 c=-1 d=-1
    a[1] SPEC_KEYWORD tok=1 last=-1 op=303 a=-1 b=-1 c=-1 d=-1
    b[0] INIT_DECL tok=2 last=-1 op=0 a=* b=- c=- d=-
      a D_NAME tok=2 last=-1 op=0 a=<T> b=-1 c=-1 d=-1
  a[1] FUNC_DEF tok=4 last=-1 op=0 a=* b=* c=- d=*
    a[0] SPEC_KEYWORD tok=4 last=-1 op=303 a=-1 b=-1 c=-1 d=-1
    b INIT_DECL tok=5 last=-1 op=0 a=* b=- c=- d=-
      a D_FUNCTION tok=5 last=-1 op=0 a=* b=* c=0 d=1
        a D_NAME tok=5 last=-1 op=0 a=<f> b=-1 c=-1 d=-1
        b[0] PARAM tok=7 last=-1 op=0 a=* b=* c=- d=-1
          a[0] SPEC_TYPEDEF_NAME tok=7 last=-1 op=0 a=<T> b=-1 c=-1 d=-1
          b D_NAME tok=8 last=-1 op=0 a=<n> b=-1 c=-1 d=-1
    d COMPOUND tok=10 last=32 op=0 a=* b=-1 c=-1 d=-1
      a[0] WHILE tok=16 last=24 op=0 a=* b=* c=-1 d=-1
        a IDENT tok=18 last=18 op=0 a=<n> b=-1 c=-1 d=-1
        b EXPR_STMT tok=20 last=24 op=0 a=* b=-1 c=-1 d=-1
          a ASSIGN tok=20 last=24 op=61 a=* b=* c=21 d=-1
            a IDENT tok=20 last=20 op=0 a=<n> b=-1 c=-1 d=-1
            b BINARY tok=22 last=24 op=45 a=* b=* c=23 d=-1
              a IDENT tok=22 last=22 op=0 a=<n> b=-1 c=-1 d=-1
              b INT tok=24 last=24 op=0 a=24 b=-1 c=-1 d=-1
      a[1] RETURN tok=26 last=30 op=0 a=* b=-1 c=-1 d=-1
        a CAST tok=27 last=30 op=0 a=* b=* c=-1 d=-1
          a TYPE_NAME tok=28 last=-1 op=0 a=* b=- c=-1 d=-1
            a[0] SPEC_TYPEDEF_NAME tok=28 last=-1 op=0 a=<T> b=-1 c=-1 d=-1
          b IDENT tok=30 last=30 op=0 a=<n> b=-1 c=-1 d=-1

end=33
table=101000010
hint_value tok=0
root BINARY tok=12 last=14 op=43 a=* b=* c=13 d=-1
  a INT tok=12 last=12 op=0 a=12 b=-1 c=-1 d=-1
  b INT tok=14 last=14 op=0 a=14 b=-1 c=-1 d=-1
hinted_loop tok=16 11,16
prototype_binding <n>,1
fp ( unset, false, false, false, false, false, false, unset, unset, false, false, unset) eval_set=false state=0
refusal= int128=<__int128_t>,<__uint128_t> cut=0,0 failed_at=-1 held_at=-1
decl_start=4 body_at=-1 items=[] prefix=false
binding <T>=TYPEDEF
binding <f>=ORDINARY
binding <__builtin_va_list>=TYPEDEF
binding <__builtin_ms_va_list>=TYPEDEF
binding <__NSConstantString>=TYPEDEF
binding <__int128_t>=TYPEDEF
binding <__uint128_t>=TYPEDEF
scopes=0
"),
    ("#pragma STDC FP_CONTRACT OFF\nint a __attribute__((aligned(8)));\nint g(b) char b; \{ return b; \}\n", "accepted", "root UNIT tok=0 last=-1 op=0 a=* b=-1 c=-1 d=-1
  a[0] DECL tok=1 last=-1 op=0 a=* b=* c=-1 d=-1
    a[0] SPEC_KEYWORD tok=1 last=-1 op=303 a=-1 b=-1 c=-1 d=-1
    b[0] INIT_DECL tok=2 last=-1 op=0 a=* b=- c=- d=*
      a D_NAME tok=2 last=-1 op=0 a=<a> b=-1 c=-1 d=-1
      d[0] ATTRIBUTE tok=3 last=-1 op=0 a=3 b=11 c=-1 d=-1
  a[1] FUNC_DEF tok=13 last=-1 op=0 a=* b=* c=* d=*
    a[0] SPEC_KEYWORD tok=13 last=-1 op=303 a=-1 b=-1 c=-1 d=-1
    b INIT_DECL tok=14 last=-1 op=0 a=* b=- c=- d=-
      a D_FUNCTION tok=14 last=-1 op=2 a=* b=* c=-1 d=-1
        a D_NAME tok=14 last=-1 op=0 a=<g> b=-1 c=-1 d=-1
        b[0] IDENT_PARAM tok=16 last=-1 op=0 a=<b> b=ref(D_NAME@19) c=-1 d=-1
    c[0] DECL tok=18 last=-1 op=0 a=* b=* c=-1 d=-1
      a[0] SPEC_KEYWORD tok=18 last=-1 op=301 a=-1 b=-1 c=-1 d=-1
      b[0] INIT_DECL tok=19 last=-1 op=0 a=* b=- c=- d=-
        a D_NAME tok=19 last=-1 op=0 a=<b> b=-1 c=-1 d=-1
    d COMPOUND tok=21 last=25 op=0 a=* b=-1 c=-1 d=-1
      a[0] RETURN tok=22 last=23 op=0 a=* b=-1 c=-1 d=-1
        a IDENT tok=23 last=23 op=0 a=<b> b=-1 c=-1 d=-1

end=26
table=000000
attribute_value tok=8
root INT tok=8 last=8 op=0 a=8 b=-1 c=-1 d=-1
fp_at tok=1 ( off, false, false, false, false, false, false, unset, unset, false, false, unset)
fp_at tok=13 ( off, false, false, false, false, false, false, unset, unset, false, false, unset)
fp_at tok=21 ( off, false, false, false, false, false, false, unset, unset, false, false, unset)
fp ( off, false, false, false, false, false, false, unset, unset, false, false, unset) eval_set=false state=1
refusal= int128=<__int128_t>,<__uint128_t> cut=0,0 failed_at=-1 held_at=-1
decl_start=13 body_at=-1 items=[] prefix=false
binding <a>=ORDINARY
binding <g>=ORDINARY
binding <__builtin_va_list>=TYPEDEF
binding <__builtin_ms_va_list>=TYPEDEF
binding <__NSConstantString>=TYPEDEF
binding <__int128_t>=TYPEDEF
binding <__uint128_t>=TYPEDEF
scopes=0
"),
    ("int a = 1;\nint b = (a;\n", "2:11: expected ')'", "error: t.c:2:11: expected ')'
end=11
table=000
fp ( unset, false, false, false, false, false, false, unset, unset, false, false, unset) eval_set=false state=0
refusal= int128=<__int128_t>,<__uint128_t> cut=5,10 failed_at=10 held_at=-1
decl_start=5 body_at=-1 items=[] prefix=false
scopes=0
prefix:
root UNIT tok=0 last=-1 op=0 a=* b=-1 c=-1 d=-1
  a[0] DECL tok=0 last=-1 op=0 a=* b=* c=-1 d=-1
    a[0] SPEC_KEYWORD tok=0 last=-1 op=303 a=-1 b=-1 c=-1 d=-1
    b[0] INIT_DECL tok=1 last=-1 op=0 a=* b=* c=- d=-
      a D_NAME tok=1 last=-1 op=0 a=<a> b=-1 c=-1 d=-1
      b INT tok=3 last=3 op=0 a=3 b=-1 c=-1 d=-1
  a[1] DECL tok=5 last=-1 op=0 a=* b=* c=-1 d=-1
    a[0] SPEC_KEYWORD tok=5 last=-1 op=303 a=-1 b=-1 c=-1 d=-1
    b[0] INIT_DECL tok=6 last=-1 op=0 a=* b=* c=- d=-
      a D_NAME tok=6 last=-1 op=0 a=<b> b=-1 c=-1 d=-1
      b PAREN tok=8 last=9 op=0 a=* b=-1 c=-1 d=-1
        a IDENT tok=9 last=9 op=0 a=<a> b=-1 c=-1 d=-1
open PAREN@8
fp ( unset, false, false, false, false, false, false, unset, unset, false, false, unset) eval_set=false state=0
refusal= int128=<__int128_t>,<__uint128_t> cut=0,0 failed_at=-1 held_at=-1
decl_start=5 body_at=-1 items=[] prefix=true
binding <a>=ORDINARY
binding <b>=ORDINARY
binding <__builtin_va_list>=TYPEDEF
binding <__builtin_ms_va_list>=TYPEDEF
binding <__NSConstantString>=TYPEDEF
binding <__int128_t>=TYPEDEF
binding <__uint128_t>=TYPEDEF
scopes=0
"),
    ("struct S \{ int m : 3; \} s[2] = \{ \{ 1 \}, [1].m = 2 \};\nenum E \{ A, B = 2 \};\nint g(int v[static 2]);\n", "accepted", "root UNIT tok=0 last=-1 op=0 a=* b=-1 c=-1 d=-1
  a[0] DECL tok=0 last=-1 op=0 a=* b=* c=-1 d=-1
    a[0] SPEC_RECORD tok=0 last=-1 op=340 a=<S> b=1 c=* d=-
      c[0] MEMBER_DECL tok=3 last=-1 op=0 a=* b=* c=-1 d=-1
        a[0] SPEC_KEYWORD tok=3 last=-1 op=303 a=-1 b=-1 c=-1 d=-1
        b[0] MEMBER_DECLARATOR tok=4 last=-1 op=0 a=* b=* c=- d=-1
          a D_NAME tok=4 last=-1 op=0 a=<m> b=-1 c=-1 d=-1
          b INT tok=6 last=6 op=0 a=6 b=-1 c=-1 d=-1
    b[0] INIT_DECL tok=9 last=-1 op=0 a=* b=* c=- d=-
      a D_ARRAY tok=9 last=-1 op=0 a=* b=* c=- d=10
        a D_NAME tok=9 last=-1 op=0 a=<s> b=-1 c=-1 d=-1
        b INT tok=11 last=11 op=0 a=11 b=-1 c=-1 d=-1
      b INIT_LIST tok=14 last=26 op=0 a=* b=-1 c=-1 d=-1
        a[0] INIT_ITEM tok=15 last=-1 op=0 a=- b=* c=-1 d=-1
          b INIT_LIST tok=15 last=17 op=0 a=* b=-1 c=-1 d=-1
            a[0] INIT_ITEM tok=16 last=-1 op=0 a=- b=* c=-1 d=-1
              b INT tok=16 last=16 op=0 a=16 b=-1 c=-1 d=-1
        a[1] INIT_ITEM tok=19 last=-1 op=0 a=* b=* c=-1 d=-1
          a[0] DESIG_INDEX tok=19 last=-1 op=0 a=* b=- c=-1 d=-1
            a INT tok=20 last=20 op=0 a=20 b=-1 c=-1 d=-1
          a[1] DESIG_FIELD tok=22 last=-1 op=0 a=<m> b=-1 c=-1 d=-1
          b INT tok=25 last=25 op=0 a=25 b=-1 c=-1 d=-1
  a[1] DECL tok=28 last=-1 op=0 a=* b=- c=-1 d=-1
    a[0] SPEC_ENUM tok=28 last=-1 op=0 a=<E> b=1 c=* d=-
      c[0] ENUMERATOR tok=31 last=-1 op=0 a=<A> b=- c=- d=-1
      c[1] ENUMERATOR tok=33 last=-1 op=0 a=<B> b=* c=- d=-1
        b INT tok=35 last=35 op=0 a=35 b=-1 c=-1 d=-1
  a[2] DECL tok=38 last=-1 op=0 a=* b=* c=-1 d=-1
    a[0] SPEC_KEYWORD tok=38 last=-1 op=303 a=-1 b=-1 c=-1 d=-1
    b[0] INIT_DECL tok=39 last=-1 op=0 a=* b=- c=- d=-
      a D_FUNCTION tok=39 last=-1 op=0 a=* b=* c=0 d=1
        a D_NAME tok=39 last=-1 op=0 a=<g> b=-1 c=-1 d=-1
        b[0] PARAM tok=41 last=-1 op=0 a=* b=* c=- d=-1
          a[0] SPEC_KEYWORD tok=41 last=-1 op=303 a=-1 b=-1 c=-1 d=-1
          b D_ARRAY tok=42 last=-1 op=1 a=* b=* c=- d=43
            a D_NAME tok=42 last=-1 op=0 a=<v> b=-1 c=-1 d=-1
            b INT tok=45 last=45 op=0 a=45 b=-1 c=-1 d=-1

end=49
table=000000000
prototype_binding <v>,1
fp ( unset, false, false, false, false, false, false, unset, unset, false, false, unset) eval_set=false state=0
refusal= int128=<__int128_t>,<__uint128_t> cut=0,0 failed_at=-1 held_at=-1
decl_start=38 body_at=-1 items=[] prefix=false
binding <s>=ORDINARY
binding <A>=ORDINARY
binding <B>=ORDINARY
binding <g>=ORDINARY
binding <__builtin_va_list>=TYPEDEF
binding <__builtin_ms_va_list>=TYPEDEF
binding <__NSConstantString>=TYPEDEF
binding <__int128_t>=TYPEDEF
binding <__uint128_t>=TYPEDEF
scopes=0
"),
    ("struct S \{ int m; \} s[2];\nint f(struct S *p, int i) \{\n    for (i = 0; i < 2; i++)\n        switch (p->m) \{\n        case 1: f(p, i--);\n        default: goto L;\n        \}\nL:  return s[i].m;\n\}\n", "accepted", "root UNIT tok=0 last=-1 op=0 a=* b=-1 c=-1 d=-1
  a[0] DECL tok=0 last=-1 op=0 a=* b=* c=-1 d=-1
    a[0] SPEC_RECORD tok=0 last=-1 op=340 a=<S> b=1 c=* d=-
      c[0] MEMBER_DECL tok=3 last=-1 op=0 a=* b=* c=-1 d=-1
        a[0] SPEC_KEYWORD tok=3 last=-1 op=303 a=-1 b=-1 c=-1 d=-1
        b[0] MEMBER_DECLARATOR tok=4 last=-1 op=0 a=* b=- c=- d=-1
          a D_NAME tok=4 last=-1 op=0 a=<m> b=-1 c=-1 d=-1
    b[0] INIT_DECL tok=7 last=-1 op=0 a=* b=- c=- d=-
      a D_ARRAY tok=7 last=-1 op=0 a=* b=* c=- d=8
        a D_NAME tok=7 last=-1 op=0 a=<s> b=-1 c=-1 d=-1
        b INT tok=9 last=9 op=0 a=9 b=-1 c=-1 d=-1
  a[1] FUNC_DEF tok=12 last=-1 op=0 a=* b=* c=- d=*
    a[0] SPEC_KEYWORD tok=12 last=-1 op=303 a=-1 b=-1 c=-1 d=-1
    b INIT_DECL tok=13 last=-1 op=0 a=* b=- c=- d=-
      a D_FUNCTION tok=13 last=-1 op=0 a=* b=* c=0 d=2
        a D_NAME tok=13 last=-1 op=0 a=<f> b=-1 c=-1 d=-1
        b[0] PARAM tok=15 last=-1 op=0 a=* b=* c=- d=-1
          a[0] SPEC_RECORD tok=15 last=-1 op=340 a=<S> b=0 c=- d=-
          b D_POINTER tok=17 last=-1 op=0 a=* b=- c=-1 d=-1
            a D_NAME tok=18 last=-1 op=0 a=<p> b=-1 c=-1 d=-1
        b[1] PARAM tok=20 last=-1 op=0 a=* b=* c=- d=-1
          a[0] SPEC_KEYWORD tok=20 last=-1 op=303 a=-1 b=-1 c=-1 d=-1
          b D_NAME tok=21 last=-1 op=0 a=<i> b=-1 c=-1 d=-1
    d COMPOUND tok=23 last=71 op=0 a=* b=-1 c=-1 d=-1
      a[0] FOR tok=24 last=60 op=0 a=* b=* c=* d=*
        a ASSIGN tok=26 last=28 op=61 a=* b=* c=27 d=-1
          a IDENT tok=26 last=26 op=0 a=<i> b=-1 c=-1 d=-1
          b INT tok=28 last=28 op=0 a=28 b=-1 c=-1 d=-1
        b BINARY tok=30 last=32 op=60 a=* b=* c=31 d=-1
          a IDENT tok=30 last=30 op=0 a=<i> b=-1 c=-1 d=-1
          b INT tok=32 last=32 op=0 a=32 b=-1 c=-1 d=-1
        c POSTFIX tok=34 last=35 op=264 a=* b=-1 c=35 d=-1
          a IDENT tok=34 last=34 op=0 a=<i> b=-1 c=-1 d=-1
        d SWITCH tok=37 last=60 op=0 a=* b=* c=-1 d=-1
          a MEMBER tok=39 last=41 op=263 a=* b=<m> c=41 d=-1
            a IDENT tok=39 last=39 op=0 a=<p> b=-1 c=-1 d=-1
          b COMPOUND tok=43 last=60 op=0 a=* b=-1 c=-1 d=-1
            a[0] CASE tok=44 last=53 op=0 a=* b=- c=* d=-1
              a INT tok=45 last=45 op=0 a=45 b=-1 c=-1 d=-1
              c EXPR_STMT tok=47 last=53 op=0 a=* b=-1 c=-1 d=-1
                a CALL tok=47 last=53 op=0 a=* b=* c=-1 d=-1
                  a IDENT tok=47 last=47 op=0 a=<f> b=-1 c=-1 d=-1
                  b[0] IDENT tok=49 last=49 op=0 a=<p> b=-1 c=-1 d=-1
                  b[1] POSTFIX tok=51 last=52 op=265 a=* b=-1 c=52 d=-1
                    a IDENT tok=51 last=51 op=0 a=<i> b=-1 c=-1 d=-1
            a[1] DEFAULT tok=55 last=58 op=0 a=* b=-1 c=-1 d=-1
              a GOTO tok=57 last=58 op=0 a=<L> b=-1 c=-1 d=-1
      a[1] LABEL tok=61 last=69 op=0 a=<L> b=* c=-1 d=-
        b RETURN tok=63 last=69 op=0 a=* b=-1 c=-1 d=-1
          a MEMBER tok=64 last=69 op=46 a=* b=<m> c=69 d=-1
            a INDEX tok=64 last=67 op=0 a=* b=* c=-1 d=-1
              a IDENT tok=64 last=64 op=0 a=<s> b=-1 c=-1 d=-1
              b IDENT tok=66 last=66 op=0 a=<i> b=-1 c=-1 d=-1

end=72
table=00000000000000000000
prototype_binding <p>,1
prototype_binding <i>,1
fp ( unset, false, false, false, false, false, false, unset, unset, false, false, unset) eval_set=false state=0
refusal= int128=<__int128_t>,<__uint128_t> cut=0,0 failed_at=-1 held_at=-1
decl_start=12 body_at=-1 items=[] prefix=false
binding <s>=ORDINARY
binding <f>=ORDINARY
binding <__builtin_va_list>=TYPEDEF
binding <__builtin_ms_va_list>=TYPEDEF
binding <__NSConstantString>=TYPEDEF
binding <__int128_t>=TYPEDEF
binding <__uint128_t>=TYPEDEF
scopes=0
"),
    ("#pragma float_control(push)\nint x;\n", "accepted", "root UNIT tok=0 last=-1 op=0 a=* b=-1 c=-1 d=-1
  a[0] DECL tok=1 last=-1 op=0 a=* b=* c=-1 d=-1
    a[0] SPEC_KEYWORD tok=1 last=-1 op=303 a=-1 b=-1 c=-1 d=-1
    b[0] INIT_DECL tok=2 last=-1 op=0 a=* b=- c=- d=-
      a D_NAME tok=2 last=-1 op=0 a=<x> b=-1 c=-1 d=-1

end=4
table=0
fp_at tok=1 ( unset, false, false, false, false, false, false, unset, unset, false, false, unset)
fp_pushed ( unset, false, false, false, false, false, false, unset, unset, false, false, unset)
fp ( unset, false, false, false, false, false, false, unset, unset, false, false, unset) eval_set=false state=1
refusal= int128=<__int128_t>,<__uint128_t> cut=0,0 failed_at=-1 held_at=-1
decl_start=1 body_at=-1 items=[] prefix=false
binding <x>=ORDINARY
binding <__builtin_va_list>=TYPEDEF
binding <__builtin_ms_va_list>=TYPEDEF
binding <__NSConstantString>=TYPEDEF
binding <__int128_t>=TYPEDEF
binding <__uint128_t>=TYPEDEF
scopes=0
"))

// units both clang and the parser refuse, with the parser's error: clang's place, and clang's text or
// `expected <what>, got <token>`; the last one's error stands before the `asm goto` refusal it holds
let private ERROR_ROWS = fixed_array(
    ("typedef int T int x;\n", "1:14: expected ';' after top level declarator", "1:14: expected ';' after top level declarator"),
    ("int a;\nint b = 1 + ;\n", "2:13: expected expression", "2:13: expected expression"),
    ("int a = (1 2);\n", "1:12: expected ')'", "1:12: expected ')'"),
    ("int f(void) \{ int a; int a; return 0; \}\n", "1:26: redefinition of 'a'", "1:26: redefinition of 'a'"),
    ("#define DECL int a;\nint f(void) \{ DECL DECL return 0; \}\n", "2:20: redefinition of 'a'", "2:20: redefinition of 'a'"),
    ("void f(int a, int a);\n", "1:19: redefinition of parameter 'a'", "1:19: redefinition of parameter 'a'"),
    ("int f(void) \{ return 0; \n", "1:25: expected '\}'", "1:25: expected '\}'"),
    ("int f(int a) \{\n#pragma clang loop unroll(disable)\n#pragma clang loop unroll_count(2)\n    while (a) a--;\n    return a;\n\}\n", "3:15: incompatible directives 'unroll(disable)' and 'unroll_count(2)'", "3:15: incompatible directives 'unroll(disable)' and 'unroll_count(2)'"),
    ("void w(foo y);\n", "1:8: unknown type name 'foo'", "1:8: expected a parameter declaration, got 'foo'"),
    ("void f(void) \{ asm goto (\"nop\" : : : : L); L:; \}\nint x = ;\n", "2:9: expected expression", "2:9: expected expression"))

// units clang takes with a construct the parser refuses by name, with that refusal
let private REFUSAL_ROWS = fixed_array(
    ("int x;\n__int128 big;\n", "accepted", "2:1: the __int128 type is not parsed"),
    ("int f(void) \{ L: return &&L != 0; \}\n", "accepted", "1:25: a label address (&&label) is not parsed"),
    ("int x = _Generic(1, int: 2);\n", "accepted", "1:9: a generic selection (_Generic) is not parsed"),
    ("void f(void) \{ asm goto (\"nop\" : : : : L); L:; \}\n", "accepted", "1:20: asm goto is not parsed"))

// the C source `text`, named `t.c`, preprocessed and opened for a parser
def private open_text(var p : CParser; text : string) {
    var mem = new PpMemoryProvider()
    mem->add("t.c", text)
    c_parser_open_source(p, mem, "t.c", array<string>(), array<string>())
}

// the tokens a parser is handed, one word each
def private token_words(p : CParser) : string => join([for (t in range(length(p.unit.toks))); token_word(p, t)], " ")

def private token_word(p : CParser; t : int) : string {
    let tok = p.unit.toks[t]
    let what = tok.annot != CAnnot.none ? "#{tok.annot}" : "{tok.kind}:{c_spelling(p.unit, t)}"
    return "{what}@{tok.line}:{tok.col}{tok.expanded ? "*" : ""}"
}

// `reading` with each `<name>` replaced by the number of symbol `name` in `p`'s unit
def private with_symbols(var p : CParser; reading : string) : string {
    var inscope parts <- split(reading, "<")
    return build_string() $(var w) {
        for (part, i in parts, count()) {
            let stop = i == 0 ? -1 : find(part, ">")
            if (stop >= 0) {
                w |> write(c_symbol(p.unit, slice(part, 0, stop)))
            }
            w |> write(slice(part, stop + 1))
        }
    }
}

[test(description = "each parser backend is handed the preprocessor's C tokens - a macro's tokens at its name, a pragma as an annotation token - and leaves every field of each as it was")]
def test_contract_tokens(t : T?) {
    for (parser in each(CParserKind.RD)) {
        var p : CParser
        open_text(p, TOKENS_TEXT)
        t |> equal(token_words(p), TOKENS, "{parser}: before the read")
        let handed = "{p.unit.toks}"
        c_unit_by(p, parser)
        t |> equal(p.err, "", "{parser}")
        t |> equal("{p.unit.toks}", handed, "{parser}: every field of every token after the read")
    }
}

[test(description = "each parser backend gives a unit's pinned reading: every field of every node, the end cursor, the typedef-name table and the side tables, and after an error the prefix Dumper C re-reads")]
def test_contract_reading(t : T?) {
    for (parser in each(CParserKind.RD)) {
        for (row in READING_ROWS) {
            var p : CParser
            open_text(p, row._0)
            let want = with_symbols(p, row._2)
            let u = c_unit_by(p, parser)
            t |> equal(p.read_by_lr, parser == CParserKind.LR, "{parser}: the parser that ran")
            t |> equal(p.failed, row._1 != "accepted", "{parser}: {row._0}")
            let got = c_reading_dump(p, u, false) $(var q) => c_unit_by(q, parser)
            t |> equal(got, want, "{parser}: {row._0}")
        }
    }
}

// each row refused by each backend with its pinned text and place, the cursor at the end of the tokens
def private refused_rows(t : T?; rows) {
    for (parser in each(CParserKind.RD)) {
        for (row in rows) {
            var p : CParser
            open_text(p, row._0)
            c_unit_by(p, parser)
            t |> success(p.failed, "{parser} accepts {row._0}")
            t |> equal(p.err, "t.c:{row._2}", "{parser}: {row._0} (clang: {row._1})")
            t |> equal(p.pos, p.last, "{parser}: the cursor after {row._0}")
        }
    }
}

[test(description = "each parser backend refuses what clang refuses, with the pinned text at clang's line and column")]
def test_contract_errors(t : T?) {
    refused_rows(t, ERROR_ROWS)
}

[test(description = "each parser backend refuses by name, at its place, a construct clang takes and Dumper C does not")]
def test_contract_refusals(t : T?) {
    refused_rows(t, REFUSAL_ROWS)
}

[test(description = "a unit whose complete part is too deep to re-read before its error: each parser backend gives the parse error, not the builder's of the undeclared name before it (clang's first), which only the re-read finds")]
def test_contract_deep_prefix(t : T?) {
    let head = "struct N \{ struct N *n; int v; \};\nint g(int);\nint f(struct N *p) \{ return "
    for (row in fixed_array(
            ("p{repeat("->n", 510)}->v + zz * @", "3:1571"),
            ("{repeat("(", 200)}zz{repeat("->n", 511)} + @", "3:1767"),
            ("{repeat("(1+", 253)}zz{repeat("->n", 400)} + @", "3:1993"),
            ("zz + @", ""))) {
        for (parser in each(CParserKind.RD)) {
            var p : CParser
            open_text(p, "{head}{row._0}; \}\n")
            let u = c_unit_by(p, parser)
            var r = new CIr
            c_ir_open(*r, target_lp64_linux(), "")
            let want = empty(row._1) ? "builder: t.c:3:29: use of undeclared identifier 'zz'" : "parser: t.c:{row._1}: expected expression"
            t |> equal(c_ir_unit_error(*r, p, u, parser), want, "{parser}: {row._1}")
        }
    }
}
