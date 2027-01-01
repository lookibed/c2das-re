options gen2
options stack = 262144
require dastest/testing_boost public
require strings
require daslib/strings_boost
require ../c_thin_grammar.das

//! The thin LR mode's error hook (`ARCHITECTURE_THIN.md#c-thin-errors`): in each cause class the text and place are the RD
//! parser's; where the states on the stack and the held token do not tell them the driver's words stand; no input that
//! parses calls it.

// what the thin mode, or the RD parser, says of `text`, read as a unit, or as a type name where it starts with `#type `
def private error_of(text : string; thin : bool) : string {
    var p : CThinParser
    let type_name = starts_with(text, "#type ")
    var mem = new PpMemoryProvider()
    mem->add("t.c", type_name ? slice(text, 6) : text)
    c_parser_open_source(p.lexer.cp, mem, "t.c", array<string>(), array<string>())
    if (type_name) {
        thin ? c_thin_type_name(p) : c_type_name(p.lexer.cp)
    } elif (thin) {
        c_thin_unit(p)
    } else {
        c_unit(p.lexer.cp)
    }
    return p.lexer.cp.failed ? replace(p.lexer.cp.err, "t.c:", "") : "read"
}

// a cause class and its inputs, each with its error
let private CLASSES <- [
    (name = "an expression is missing", rows <- [
        ("int b = 1 + ;", "1:13: expected expression"), ("int b = 1 +", "1:12: expected expression"), ("#line 1 \"a: b.c\"\nint b = 1 + ;", "a: b.c:1:13: expected expression"), ("int b = @;", "1:9: expected expression"), ("void f(void) \{ else ; \}", "1:16: expected expression"),
        ("typedef int T; int b = 1 + T;", "1:28: unexpected type name 'T': expected expression"), ("typedef int T; int b = sizeof T;", "1:30: expected parentheses around type name in sizeof expression"),
        ("int b = _Alignof int;", "1:17: expected parentheses around type name in _Alignof expression"), ("int b = __alignof__ int;", "1:20: expected parentheses around type name in __alignof expression"),
        ("int b = sizeof ;", "1:16: expected expression"), ("int b = - int;", "1:11: expected expression"), ("void f(void) \{ for (;) ; \}", "1:22: expected expression")]),
    (name = "no declaration starts", rows <- [
        ("f(x);", "1:1: expected a declaration, got 'f'"), ("\}", "1:1: expected a declaration, got '\}'"), ("@", "1:1: expected identifier or '('"), ("__extension__ 1;", "1:15: expected a declaration, got '1'"), ("__extension__", "1:14: expected a declaration, got end of input")]),
    (name = "a declarator is missing", rows <- [
        ("int = 1;", "1:5: expected a declarator, got '='"), ("int", "1:4: expected a declarator, got end of input"), ("int @;", "1:5: expected identifier or '('"), ("int a, ;", "1:8: expected a declarator, got ';'"),
        ("int * ;", "1:7: expected a declarator, got ';'"), ("int (static a);", "1:6: expected a declarator, got 'static'"), ("const @;", "1:7: expected identifier or '('"),
        ("typedef int T; void f(void) \{ T = 1; \}", "1:33: expected a declarator, got '='")]),
    (name = "a tag, a member name, a string or a `\{` is missing", rows <- [
        ("enum ;", "1:6: expected a tag name or '\{' after 'enum', got ';'"), ("enum @;", "1:6: expected identifier or '\{'"), ("int b = a. 1;", "1:12: expected a member name, got '1'"), ("int b = a->1;", "1:12: expected a member name, got '1'"),
        ("int b = a.@;", "1:11: expected identifier"), ("_Static_assert(1, 2);", "1:19: expected a string literal, got '2'"), ("_Static_assert(1, @);", "1:19: expected string literal for diagnostic message in static_assert"),
        ("int b = ++(int)1;", "1:16: expected '\{' after a parenthesised type name, got '1'"), ("int b = ++(int)@;", "1:16: expected '\{' after a parenthesised type name")]),
    (name = "a parameter is missing", rows <- [
        ("void f(...);", "1:8: ISO C requires a named parameter before '...'"), ("void f(int (*)(...));", "1:16: ISO C requires a named parameter before '...'"), ("void f(1);", "1:8: expected a parameter declaration, got '1'"),
        ("void f(int g(1));", "1:14: expected a parameter declaration, got '1'"), ("void f(int a, );", "1:15: expected a parameter declaration, got ')'"), ("void f(int a, @);", "1:15: expected parameter declarator")]),
    (name = "a type name is missing", rows <- [
        ("int b = __builtin_offsetof(1, a);", "1:28: expected a type name, got '1'"), ("int b = __builtin_types_compatible_p(x, int);", "1:38: expected a type name, got 'x'"), ("int b = __builtin_types_compatible_p(int, @);", "1:43: expected a type"),
        ("int b = __builtin_va_arg(a, 1);", "1:29: expected a type name, got '1'"), ("#type 1", "1:1: expected a type name, got '1'")]),
    (name = "a type name holds a name", rows <- [("int b = sizeof(int (x));", "1:21: type-id cannot have a name")]),
    (name = "a postfix operator after `sizeof` of a type name", rows <- [
        ("int b = sizeof(int)[1];", "1:20: expression cannot be followed by a postfix '[' operator; add parentheses"), ("int b = _Alignof(int).a;", "1:22: expression cannot be followed by a postfix '.' operator; add parentheses")]),
    (name = "a `(` is missing", rows <- [
        ("void f(void) \{ if 1 ; \}", "1:19: expected '(' after 'if'"), ("void f(void) \{ for ; \}", "1:20: expected '(' after 'for'"), ("void f(void) \{ while 1 ; \}", "1:22: expected '(' after 'while'"),
        ("void f(void) \{ do ; while 1; \}", "1:27: expected '(' after 'do/while'"), ("int b = __builtin_va_arg a;", "1:26: expected '(' after '__builtin_va_arg'"), ("int b = __builtin_offsetof int;", "1:28: expected '(' after '__builtin_offsetof'"),
        ("int b = __builtin_types_compatible_p int;", "1:37: expected '('"), ("_Static_assert 1;", "1:16: expected '('")]),
    (name = "a statement's `;` is missing", rows <- [
        ("void f(void) \{ break \}", "1:21: expected ';' after break statement"), ("#define B break\nvoid f(void) \{ B 1; \}", "2:17: expected ';' after break statement"), ("void f(void) \{ break); \}", "1:21: expected ';' after break statement"), ("void f(void) \{ break , \}", "1:22: expected ';' after break statement"), ("void f(void) \{ break\n#line 5 \"u.c\"\n\}", "1:21: expected ';' after break statement"),
        ("void f(void) \{ continue @ \}", "1:24: expected ';' after continue statement"), ("void f(void) \{ do ; while (1) \}", "1:30: expected ';' after do/while statement"), ("void f(void) \{ return 1); \}", "1:24: expected ';' after return statement"),
        ("void f(void) \{ 1 : \}", "1:18: expected ';' after expression"), ("_Static_assert(1) int x;", "1:18: expected ';' after '_Static_assert'"), ("_Static_assert(1, \"a\") int x;", "1:23: expected ';' after '_Static_assert'"),
        ("void f(void) \{ for (1) ; \}", "1:22: expected ';' in 'for' statement specifier")]),
    (name = "a `do`'s `while` is missing", rows <- [("void f(void) \{ do ; \}", "1:21: expected 'while' in do/while loop")]),
    (name = "a `,`, a `:` or a `]` is missing", rows <- [
        ("int b = __builtin_va_arg(a );", "1:27: expected ','"), ("int b = __builtin_offsetof(int);", "1:31: expected ','"), ("_Static_assert(1;", "1:17: expected ','"), ("int b = (1 ? 2);", "1:15: expected ':'"), ("int b[1);", "1:8: expected ']'")]),
    (name = "a `)` is missing", rows <- [
        ("int b = (1", "1:11: expected ')'"), ("int (a, b);", "1:7: expected ')'"), ("void f(int a, ... b);", "1:19: expected ')'"), ("int b = __builtin_types_compatible_p(int);", "1:41: expected ')'"), ("void f(int (+));", "1:13: expected ')'")]),
    (name = "a statement's `;` is missing after an operand", rows <- [
        ("void f(void) \{ 1 2; \}", "1:17: expected ';' after expression"), ("void f(int a) \{ a b; \}", "1:18: expected ';' after expression"), ("void f(int a) \{ ; a \}", "1:20: expected ';' after expression"), ("void f(int a) \{ \{ a.b @ \} \}", "1:22: expected ';' after expression"),
        ("void f(int a) \{ if (a) a else ; \}", "1:25: expected ';' after expression"), ("void f(int a) \{ if (a) ; else a \}", "1:32: expected ';' after expression"), ("void f(void) \{ return \"a\" 1; \}", "1:26: expected ';' after return statement")]),
    (name = "a `for`'s `;` or `)` is missing after an operand", rows <- [
        ("void f(void) \{ for (1 2; ; ) ; \}", "1:23: expected ';' in 'for' statement specifier"), ("void f(void) \{ for (; 1 @; ) ; \}", "1:25: expected ';' in 'for' statement specifier"), ("void f(void) \{ for (int i = 1 2; ; ) ; \}", "1:31: expected ';' in 'for' statement specifier"),
        ("void f(void) \{ for (int i = 1) ; \}", "1:30: expected ';' in 'for' statement specifier"), ("void f(void) \{ for (; ; 1 2) ; \}", "1:27: expected ')'")]),
    (name = "a declaration's `;` is missing after an initializer, or before a body that is not the first declarator's", rows <- [
        ("int b = 1 int c;", "1:10: expected ';' after top level declarator"), ("int b = 1", "1:10: expected ';' after top level declarator"), ("int b = sizeof(int)\n[1];", "1:20: expected ';' after top level declarator"), ("int a, b = 1 \{ \}", "1:13: expected ';' after top level declarator"),
        ("__extension__ int b = 1 2;", "1:24: expected ';' after top level declarator"), ("void f(void) \{ int b = 1 \}", "1:25: expected ';' at end of declaration"), ("void f(void) \{ int b = 1, c = 2 : \}", "1:33: expected ';' at end of declaration"),
        ("int a, f(void) \{ \}", "1:15: expected ';' after top level declarator"), ("void f(void) \{ int a, g(void) \{ \} \}", "1:30: expected ';' at end of declaration"), ("int b = sizeof(int) 1;", "1:20: expected ';' after top level declarator")]),
    (name = "a bracket is open around an operand", rows <- [
        ("int a = (1 2);", "1:12: expected ')'"), ("int a = (1, 2 3);", "1:15: expected ')'"), ("int a = f(1 2);", "1:13: expected ')'"), ("int a = f(1, -2 + 3 @);", "1:21: expected ')'"), ("void f(void) \{ if (1 2) ; \}", "1:22: expected ')'"), ("typeof(1 2) b;", "1:10: expected ')'"),
        ("int a = b[1 2];", "1:13: expected ']'"), ("int b[1 2];", "1:9: expected ']'"), ("int b[1 static];", "1:9: expected ']'"), ("int a = (1 ? 2 3);", "1:16: expected ':'"), ("int a = __builtin_va_arg(b c);", "1:27: expected ','"), ("_Static_assert(1 2);", "1:17: expected ','"),
        ("_Static_assert(1, \"a\" 2);", "1:23: expected ')'"), ("int a = __builtin_offsetof(int 1);", "1:31: expected ','"), ("int a = __builtin_types_compatible_p(int 1, int);", "1:42: expected ')'"), ("int a = (1 + sizeof(int) 2);", "1:26: expected ')'")]),
    (name = "a parenthesis is open around a type name or in a declarator", rows <- [
        ("int a = (int 1);", "1:14: expected ')'"), ("int a = (int *b)1;", "1:15: expected ')'"), ("typeof(int b) c;", "1:12: expected ')'"), ("int a = sizeof(int (* 1));", "1:23: expected ')'"), ("int a = sizeof(int (*b));", "1:22: type-id cannot have a name"),
        ("int a = sizeof(int (*(*b)));", "1:24: type-id cannot have a name"), ("int (a 1);", "1:8: expected ')'"), ("int (*a[2] b);", "1:12: expected ')'"), ("void f(int (a b));", "1:15: expected ')'"), ("void f(int (*, int));", "1:14: expected ')'")]),
    (name = "a type name has qualifiers and no type", rows <- [
        ("int a = sizeof(const);", "1:21: {IMPLICIT_INT}"), ("int a = (const, int)1;", "1:15: {IMPLICIT_INT}"), ("int a = (const b)1;", "1:16: expected ')'"), ("int a = (const @)1;", "1:16: expected ')'"), ("_Atomic(const) a;", "1:14: expected a type"), ("_Atomic(const @) a;", "1:15: expected ')'"),
        ("int a = __builtin_offsetof(const, b);", "1:33: expected a type"), ("int a = __builtin_va_arg(b, const *);", "1:35: expected a type"), ("int a = __builtin_types_compatible_p(const @, int);", "1:44: expected a type")]),
    (name = "the file ends in a block", rows <- [("int f(void) \{ return 0; \n", "1:25: expected '\}'"), ("int f(void) \{ \{", "1:16: expected '\}'"), ("int f(void) \{", "1:14: expected '\}'")])]

[test(description = "in each cause class the thin mode refuses a token with the RD parser's text at its place")]
def test_thin_error_classes(t : T?) {
    for (i in range(length(CLASSES))) {
        t |> run(CLASSES[i].name) @(t : T?) {
            for (row in CLASSES[i].rows) {
                t |> equal(error_of(row._0, false), row._1, "the RD parser: {row._0}")
                t |> equal(error_of(row._0, true), row._1, row._0)
            }
        }
    }
}

// inputs whose error the RD parser tells by a token beside the held one, or by what the parser's states do not hold,
// with the start of the driver's words
let private UNTOLD_ROWS = fixed_array(
    ("int b = (1;);", "1:11: unexpected SEMI"), ("int b[1;];", "1:8: unexpected SEMI"), ("void f(void) \{ 1); \}", "1:17: unexpected RPAREN"), ("void f(void) \{ 1]; \}", "1:17: unexpected RBRACKET"), ("_Static_assert(1));", "1:18: unexpected RPAREN"),
    ("int b = sizeof(int static);", "1:20: unexpected STATIC"), ("typedef int T; int b = __builtin_offsetof(struct S, T static);", "1:55: unexpected STATIC"), ("struct ;", "1:8: unexpected SEMI"), ("__typeof__ a b;", "1:12: unexpected IDENTIFIER"), ("typedef int T; void f(void) \{ if (1) T x; \}", "1:40: unexpected IDENTIFIER"),
    ("typedef int T; void f(void) \{ for (T : ; ; ) ; \}", "1:38: unexpected COLON"), ("const x;", "1:7: unexpected IDENTIFIER"),
    ("_Atomic(1) b;", "1:9: unexpected INT_CONSTANT"),
    ("int enum ;", "1:10: unexpected SEMI"), ("int typeof(;", "1:12: unexpected SEMI"), ("int typeof ;", "1:12: unexpected SEMI"), ("void f(int struct S @);", "1:21: unexpected token kind"), ("void f(void (int enum ;));", "1:23: unexpected SEMI"), ("int a = sizeof(int enum ;);", "1:25: unexpected SEMI"), ("int _Atomic(1) b;", "1:13: unexpected INT_CONSTANT"),
    ("typedef int a; int a @", "1:22: unexpected token kind"), ("int a @", "1:7: unexpected token kind"), ("int b, a @", "1:10: unexpected token kind"), ("int a(void) x", "1:13: unexpected IDENTIFIER"), ("void f(void) \{ int a(void) \{ \} \}", "1:28: unexpected LBRACE"), ("void f(void) \{ int a \{ \} \}", "1:22: unexpected LBRACE"),
    ("void f(int a, int a @", "1:21: unexpected token kind"), ("void f(static int a @", "1:21: unexpected token kind"), ("void f(static int @", "1:19: unexpected token kind"),
    ("int a = sizeof(int [*] @", "1:24: unexpected token kind"), ("int a = sizeof(int *(*)[*] @", "1:28: unexpected token kind"), ("int a = sizeof(int * const static", "1:28: unexpected STATIC"), ("int a = __builtin_types_compatible_p(int static, int);", "1:42: unexpected STATIC"),
    ("int a = (1 + 2;);", "1:15: unexpected SEMI"), ("void f(void) \{ 1 + 2); \}", "1:21: unexpected RPAREN"), ("int a = 1);", "1:10: unexpected RPAREN"), ("int a = sizeof(const *);", "1:22: unexpected STAR"), ("int a = (const (*)(int))1;", "1:16: unexpected LPAREN"), ("int a = (const [2])1;", "1:16: unexpected LBRACKET"), ("#type const b", "1:7: unexpected IDENTIFIER"), ("void f(void) \{ _Atomic @; \}", "1:24: unexpected token kind"), ("int a[_Atomic (const 2)];", "1:22: unexpected INT_CONSTANT"),
    ("void f(void) \{ struct S 1; \}", "1:25: unexpected INT_CONSTANT"), ("void f(void) \{ do if (1) ; @ \}", "1:28: unexpected token kind"))

[test(description = "where the states and the held token do not tell the RD parser's error the driver's words stand, at the token")]
def test_thin_error_untold(t : T?) {
    for (row in UNTOLD_ROWS) {
        let got = error_of(row._0, true)
        t |> success(starts_with(got, row._1), "{row._0}: {got}")
    }
}

var private g_calls = 0

var private g_kernel : function<(state : int) : array<string>>

def private counted_kernel(state : int) : array<string> {
    g_calls++
    return <- invoke(g_kernel, state)
}

[test(description = "the hook reads the rules of a state first of all: over inputs that parse none is read, over one that does not some are")]
def test_thin_hook_calls(t : T?) {
    g_kernel = c_thin_state_kernel
    c_thin_state_kernel = @@counted_kernel
    for (text in ["typedef int T; T f(T a, int (*g)(int, ...)) \{ T *b = (T *)a, c[sizeof(T)]; for (T i = 0; i; i++) if (a) continue; else break; do a--; while (a); return a ? *b : g(1, 2); \}",
            "enum E *e; struct S *s; _Static_assert(sizeof(int), \"a\"); __extension__ typeof(1) d; int x, y = __builtin_offsetof(struct S, a.b[1]);", ";", ""]) {
        t |> equal(error_of(text, true), "read", text)
    }
    t |> equal(g_calls, 0)
    error_of("int b = 1 + ;", true)
    t |> success(g_calls > 0)
    c_thin_state_kernel = g_kernel
}

[test(description = "each part of a rule the hook looks for starts at a symbol and stands in a state of the grammar")]
def test_thin_waits_stand(t : T?) {
    var inscope parts <- [" level LPAREN level type_name RPAREN .", " do_tail WHILE . LPAREN", " SIZEOF level . sized", " ALIGNOF level . sized", " GNU_ALIGNOF level . sized",
        " type_specs ::= type_nots .", " ndirect .", " direct .", " dspecs . init_decls", " decl_body ::= dspecs . init_decls", " for_scope . unextended", " DECL_START . declaration", " EXTENSION . declaration",
        " atomic_open level_next . type_name", " COMMA level_next . type_name", " LPAREN level_next . type_name COMMA", " . type_name RPAREN", " array ::= array_head . assignment"]
    parts |> reserve(length(parts) + length(C_THIN_WAITS) + length(C_THIN_STARTS) + length(C_THIN_PAREN_WORDS) + 16)
    parts |> push_from(C_THIN_TYPED)
    parts |> push_from(C_THIN_OTHER_ENDS)
    parts |> push_from(C_THIN_PARAMETER)
    parts |> push_from(C_THIN_UNCHECKED)
    for (w in C_THIN_STARTS) {
        parts |> push(w.items)
    }
    for (w in C_THIN_WAITS) {
        parts |> push(w.items)
    }
    for (word in C_THIN_PAREN_WORDS) {
        parts |> push(" {word} . LPAREN")
    }
    for (part in parts) {
        var states = 0
        for (s in range(c_thin_state_count())) {
            var inscope kernel <- invoke(c_thin_state_kernel, s)
            for (item in kernel) {
                states += find(" {item}", part) >= 0 ? 1 : 0
            }
        }
        t |> success(states > 0 && starts_with(part, " "), part)
    }
}
