options gen2
options stack = 262144
require dastest/testing_boost public
require strings
require daslib/fio
require daslib/strings_boost
require daslib/enum_trait
require bison/grammar_text
require bison/lalr
require bison/prec
require ../c_thin_grammar.das
require ../c_dump.das

//! The thin LR mode (`ARCHITECTURE_THIN.md`) against the RD parser: whether an input is in the mode's class is told by
//! the RD parser's tree and tokens; in it the two readings are equal, outside it the mode refuses by name.

// the constructs outside the class in what the RD parser `p` read
def private outside(p : CParser) : table<string> {
    var found : table<string>
    found |> insert("#embed") if (!empty(p.unit.pp.embed_runs))
    found |> insert("a pragma") if (!empty(p.unit.pp.pragmas))
    for (tok in p.unit.toks) {
        found |> insert("a pragma") if (tok.annot != CAnnot.none)
        found |> insert("an attribute") if (tok.kind == int(CTok.ATTRIBUTE))
        found |> insert("asm") if (tok.kind == int(CTok.ASM))
        found |> insert("an _Alignas specifier") if (tok.kind == int(CTok.ALIGNAS))
    }
    for (n in p.ast.nodes) {
        found |> insert("a function body or a statement expression") if (n.kind == CNode.FUNC_DEF || n.kind == CNode.STMT_EXPR)
        found |> insert("an initializer list") if (n.kind == CNode.INIT_LIST)
        found |> insert("a struct or union body") if (n.kind == CNode.SPEC_RECORD && n.b == 1)
        found |> insert("an enum body") if (n.kind == CNode.SPEC_ENUM && n.b == 1)
        found |> insert("an old-style parameter list") if (n.kind == CNode.IDENT_PARAM)
    }
    return <- found
}

enum Entry {
    UNIT
    EXPRESSION
    CONSTANT
    ASSIGNMENT
    TYPE_NAME
}

// what `entry` of the thin mode, or of the RD parser, reads in `text`; expressions with `T`, `U` and `size_t` typedef names
def private reading(var p : CThinParser; text : string; entry : Entry; thin : bool) : string {
    var mem = new PpMemoryProvider()
    mem->add("t.c", text)
    mem->add("one.bin", "h")
    c_parser_open_source(p.lexer.cp, mem, "t.c", array<string>(), array<string>())
    for (name in fixed_array("T", "U", "size_t")) {
        c_declare(p.lexer.cp, c_symbol(p.lexer.cp.unit, name), CBinding.TYPEDEF) if (entry != Entry.UNIT)
    }
    var n = -1
    if (entry == Entry.UNIT) {
        n = thin ? c_thin_unit(p) : c_unit(p.lexer.cp)
    } elif (entry == Entry.EXPRESSION) {
        n = thin ? c_thin_expression(p) : c_expression(p.lexer.cp)
    } elif (entry == Entry.CONSTANT) {
        n = thin ? c_thin_constant_expression(p) : c_constant_expression(p.lexer.cp)
    } elif (entry == Entry.ASSIGNMENT) {
        n = thin ? c_thin_assignment(p) : c_assignment(p.lexer.cp)
    } else {
        n = thin ? c_thin_type_name(p) : c_type_name(p.lexer.cp)
    }
    return p.lexer.cp.failed ? "error: {p.lexer.cp.err}" : "pos={p.lexer.cp.pos} depth={p.lexer.cp.depth}\n{c_tree_dump(p.lexer.cp.ast, n)}{c_typedef_table(p.lexer.cp)}\n{c_side_dump(p.lexer.cp)}{p.lexer.cp.scopes.word}"
}

// `text` read by both, compared as its class asks: x in class and equal, y refused by both, z refused by name
def private compare(t : T?; text : string; entry : Entry; var counts : int3&) {
    var rd, lr : CThinParser
    let want = reading(rd, text, entry, false)
    let got = reading(lr, text, entry, true)
    let shown = slice(text, 0, 90)
    if (rd.lexer.cp.failed) {
        t |> success(lr.lexer.cp.failed, "the RD parser refuses it ({want}), the thin mode reads it: {shown}")
        counts.y++
        return
    }
    let what <- outside(rd.lexer.cp)
    if (empty(what)) {
        t |> equal(got, want, shown)
        counts.x++
    } else {
        let named = slice(got, rfind(got, ": ") + 2)
        t |> success(key_exists(what, replace(named, " is not parsed", "")), "{what} outside the class, the thin mode's answer is {slice(got, 0, 90)}: {shown}")
        counts.z++
    }
}

// the literal strings of table `name` of test file `file`, which exports no row table: of a tuple row its first
def private rows_of(file, name : string) : array<string> {
    var rows : array<string>
    let whole <- split(fread("frontend/tests/{file}"), "let private {name} = fixed_array(")
    return <- rows if (length(whole) != 2)
    for (raw in split(split(whole[1], "\n\n")[0], "\n")) {
        let line = strip(raw)
        let tuple_row = starts_with(line, "(")
        continue if (!tuple_row && !starts_with(line, "\""))
        for (part, i in split(slice(line, tuple_row ? 2 : 1), tuple_row ? "\", " : "\", \""), count()) {
            break if (tuple_row && i > 0)
            var text = replace(ends_with(part, "\",") || ends_with(part, "\")") ? slice(part, 0, length(part) - 2) : part, "\\\\", "\x01")
            for (from, to in ["\\n", "\\\"", "\\\{", "\\\}", "\x01"], ["\n", "\"", "\{", "\}", "\\"]) {
                text = replace(text, from, to)
            }
            rows |> push(text)
        }
    }
    return <- rows
}

[test(description = "every expression, type-name and declaration row of the old LR grammar's tests: the thin mode's reading equals the RD parser's in its class, and outside it is a refusal naming the construct")]
def test_thin_rows(t : T?) {
    for (table_of, least in [("test_c_lr_expr.das", "ROWS", Entry.EXPRESSION), ("test_c_lr_expr.das", "TYPE_FORM_ROWS", Entry.EXPRESSION),
            ("test_c_lr_decl.das", "ROWS", Entry.UNIT), ("test_c_lr_unit.das", "SHADOW_ROWS", Entry.UNIT)], [145, 25, 90, 10]) {
        var counts = int3(0)
        for (text in rows_of(table_of._0, table_of._1)) {
            compare(t, text, table_of._2, counts)
        }
        to_log(LOG_INFO, "THIN {table_of._0} {table_of._1}: in class {counts.x}, refused by both {counts.y}, refused by name {counts.z}\n")
        t |> success(counts.x >= least, "{table_of}: {counts.x} rows in class")
    }
}

let private UNIT_ROWS = fixed_array(
    "typedef int T; T * x;", "typedef int T; T(x);", "typedef int T; T T;", "int T, x; int y = sizeof (T)(x);", "typedef int T; int x; int y = sizeof (T)(x);",
    "typedef int T, U[sizeof(T)]; U x;", "int T = sizeof(T);", "typedef int T; void f(int T, int a[sizeof(T)]); T z;", "typedef int T; void f(int T[sizeof(T)]); T z;",
    "typedef int T; void f(int T), g(T x);", "typedef int T; int (*f(int T))(T); T z;", "typedef int T; void f(int (*g)(int T), T x);", "typedef int T; void f(int T, T x);",
    "typedef int T; void f(int (T), int (*T), int b[sizeof(T)]);", "typedef int T; void f(const T, unsigned T); T z;", "typedef int T; T const typedef U; U z;",
    "typedef int F(int); F f; F *g; typeof(f) h;", "struct S *p; enum E *e; union U; struct S s(struct S);", "_Atomic(int) a; _Atomic int b; typeof(a) c; __typeof__(1 + 2) d;",
    "__extension__ __extension__ typedef int T; T x; __extension__;;", "__extension__ _Static_assert(1, \"a\" \"b\"); _Static_assert(sizeof(int));", "__int128_t x;",
    "inline static int f(void); _Noreturn void g(); _Thread_local extern int t;", "static extern int x;", "int int x;", "struct S int x;", "typeof(int) long x;", "void f(static int x);", "void f(inline int x);",
    "void f(int a, int a);", "typedef int T = 1;", "int x[const 3];", "int x[*];", "void f(int a[*], int b[static 3], int c[const]);", "const x;", "int a", "int f(int a;", "",
    "int x = \{1\};", "int f(void) \{\}", "int x = (\{ 1; \});", "struct S \{ int a; \} s;", "enum \{ A \} a;", "int f(a, b);", "int x asm(\"y\");", "asm(\"\");",
    "__attribute__((unused)) int x;", "int x [[deprecated]];", "_Alignas(8) int x;", "#pragma pack(1)\nint x;", "#pragma whatever\nint x;", "unsigned char c =\n#embed \"one.bin\"\n;",
    "int x = (int)\{1\};", "typedef int T; int x = sizeof(T)\{1\};", "__auto_type x = 1;", "int x = &&l;", "int x = \x01;",
    "int x = sizeof a[1] + sizeof f() + sizeof f(1, a)(2) + sizeof a.b + sizeof a->b + sizeof a++ + sizeof a-- + sizeof (a) + sizeof -a + sizeof sizeof a;",
    "int x = _Alignof a[1] + __alignof__ a.b + _Alignof(int) * __alignof__(int [2]);", "int x = sizeof &&l;", "int x = _Alignof(int)\{1\};", "int x = ++(int)\{1\};", "int x = sizeof (int)1;")

[test(description = "the scope and binding rows, the constructs at the class's border and each check of the mode's own helpers: equal to the RD parser's reading in the class, refused outside it")]
def test_thin_units(t : T?) {
    var counts = int3(0)
    for (text in UNIT_ROWS) {
        compare(t, text, Entry.UNIT, counts)
    }
    to_log(LOG_INFO, "THIN units: in class {counts.x}, refused by both {counts.y}, refused by name {counts.z}\n")
    for (text in ["a ? b : c = d", "a = 1, 2", "int (*)(T)", "T T"]) {
        for (entry in each(Entry.EXPRESSION)) {
            compare(t, text, entry, counts)
        }
    }
}

[test(description = "at the 256th level and the 512th node of depth the mode reads what the RD parser reads, and one further refuses with its text at its token, whichever construct opens the level")]
def test_thin_depth(t : T?) {
    for (row in [("int x = ", "(", "1", ")", "", 255), ("int x = ", "- ", "1", "", "", 255), ("int x = ", "(T)", "1", "", "", 255), ("int x = ", "a = ", "1", "", "", 255),
            ("int x = ", "a ? b : ", "1", "", "", 255), ("int x = ", "(", "(T)1", ")", "", 255), ("int x = ", "a[f(", "1", ")]", "", 127), ("int x = 1", " + 1", "", "", "", 511),
            ("int x = ", "__builtin_va_arg(", "a", ", int)", "", 255), ("int x = ", "__builtin_offsetof(struct S, a[", "0", "])", "", 255), ("int x = ", "sizeof(int [", "1", "])", "", 85),
            ("int x = ", "__builtin_types_compatible_p(typeof(", "1", "), int)", "", 127), ("", "typeof(", "int", ")", " x", 256), ("", "_Atomic(", "int", ")", " x", 256),
            ("int ", "*", "x", "", "", 256), ("int ", "(", "x", ")", "", 256), ("void x(int ", "(", "*", ")", ")", 254), ("int x[", "(", "1", ")", "]", 255), ("int x", "[]", "[1]", "", "", 300),
            ("void x", "(int (*)", "(int)", ")", "", 255), ("void x", "(int y", "(int [1])", ")", "", 254),
            ("int x = ", "a[", "1", "]", "", 255), ("int x = ", "f(a, ", "1", ")", "", 255), ("int x = ", "(a, ", "1", ")", "", 255), ("int x = ", "a[b, ", "1", "]", "", 255),
            ("int x = ", "a ?: ", "1", "", "", 255), ("int x = ", "sizeof ", "a", "", "", 255), ("int x = ", "(", "_Alignof(int)", ")", "", 254), ("int x = ", "(", "__alignof__(int)", ")", "", 254),
            ("int x = ", "(", "__builtin_offsetof(int, a)", ")", "", 254), ("int x = ", "(", "__builtin_types_compatible_p(int, int)", ")", "", 254),
            ("int x = ", "__builtin_types_compatible_p(int, typeof(", "1", "))", "", 127), ("int x = ", "__builtin_va_arg(a, typeof(", "1", "))", "", 127),
            ("", "typeof(", "1", ")", " x", 256), ("int x = ", "sizeof(typeof(", "1", "))", "", 85), ("_Static_assert(", "(", "1", ")", ")", 255)]) {
        for (count in range(row._5 - 2, row._5 + 3)) {
            var rd, lr : CThinParser
            let text = "typedef int T; {row._0}{repeat(row._1, count)}{row._2}{repeat(row._3, count)}{row._4};"
            t |> equal(reading(lr, text, Entry.UNIT, true), reading(rd, text, Entry.UNIT, false), "{count} of {row._1}")
        }
    }
    for (count in range(253, 258)) {
        var rd, lr : CThinParser
        let text = "{repeat("(T)", count)}1"
        t |> equal(reading(lr, text, Entry.EXPRESSION, true), reading(rd, text, Entry.EXPRESSION, false), "{count} casts from the first token on")
    }
}

let private TEXT_ROWS = fixed_array(
    ("[[deprecated]] int x;", "1:1: an attribute is not parsed"), ("int x [[deprecated]];", "1:7: an attribute is not parsed"), ("__auto_type x = 1;", "1:1: __auto_type is not parsed"), ("int x = &&l;", "1:9: a label address (&&label) is not parsed"),
    ("static extern int x;", "1:8: expected a storage class that combines with those before it, got 'extern'"), ("int int x;", "1:5: expected a type specifier that combines with those before it, got 'int'"),
    ("int struct S x[*];", "1:5: expected a type specifier that combines with those before it, got 'struct'"), ("int a; typedef int a;", "1:20: redefinition of 'a' as different kind of symbol"),
    ("typedef int T = 1;", "1:15: illegal initializer (only variables can be initialized)"), ("void f(static int x);", "1:8: expected 'register' as a parameter's storage class, got 'static'"),
    ("void f(int a, int a);", "1:19: redefinition of parameter 'a'"), ("int x[*];", "1:6: star modifier used outside of function prototype"), ("int f(int a b);", "1:13: unexpected IDENTIFIER, expected one of: "))

[test(description = "the text and place of each error the mode raises itself, of the first of two, and of the driver's; the cursor at the end, every scope closed and every level left after it")]
def test_thin_errors(t : T?) {
    for (row in TEXT_ROWS) {
        var lr : CThinParser
        let got = reading(lr, row._0, Entry.UNIT, true)
        t |> success(starts_with(got, "error: t.c:{row._1}"), "{row._0}: {got}")
        t |> equal(int3(lr.lexer.cp.pos, length(lr.lexer.cp.scopes.marks), lr.lexer.cp.depth), int3(lr.lexer.cp.last, 0, 0), row._0)
    }
}

// a parser over `text` with `T` a typedef name
def private opened(var cp : CParser; text : string) {
    var mem = new PpMemoryProvider()
    mem->add("t.c", text)
    c_parser_open_source(cp, mem, "t.c", array<string>(), array<string>())
    c_declare(cp, c_symbol(cp.unit, "T"), CBinding.TYPEDEF)
}

[test(description = "from every set of specifiers a list can reach, each specifier word is taken into the same set, or refused with the same text, by the mode's helpers and by the ones of `c_lr.das` they repeat")]
def test_thin_specifiers(t : T?) {
    let text = "void char short int long float double signed unsigned _Bool _Complex typedef extern static auto register _Thread_local inline _Noreturn const T"
    var old : CLrLexer
    var thin : CThinLexer
    opened(old.cp, text)
    opened(thin.cp, text)
    old.nest |> push(CLrBracket(kind = CLrNest.DECL))
    let name_at = length(split(text, " ")) - 1
    t |> equal(old.cp.unit.toks[name_at].kind, int(CTok.IDENTIFIER))
    let old_first = c_lr_node(old.cp, CNode.SPEC_KEYWORD, 0)
    let thin_first = c_lr_node(thin.cp, CNode.SPEC_KEYWORD, 0)
    let old_name = c_lr_node(old.cp, CNode.SPEC_TYPEDEF_NAME, name_at, 0, old.cp.unit.toks[name_at].sym)
    let thin_name = c_lr_node(thin.cp, CNode.SPEC_TYPEDEF_NAME, name_at, 0, thin.cp.unit.toks[name_at].sym)
    var reached <- [0]
    var seen <- {0}
    var taken, refused = 0
    var next = 0
    while (next < length(reached)) {
        let sets = reached[next++]
        for (at in range(name_at)) {
            let a = c_lr_specs_word(old, int4(old_first, old_first, sets, 0), at)
            let b = c_lr_specs_word(thin, int4(thin_first, thin_first, sets, 0), at)
            t |> equal(b.z, a.z, "set {sets}, word {at}")
            t |> equal(thin.cp.err, old.cp.err, "set {sets}, word {at}")
            if (b.z >= 0 && !key_exists(seen, b.z)) {
                seen |> insert(b.z)
                reached |> push(b.z)
            }
            taken += b.z >= 0 ? 1 : 0
            refused += b.z < 0 ? 1 : 0
            old.cp.failed = false
            old.cp.err = ""
            thin.cp.failed = false
            thin.cp.err = ""
        }
        let a = c_lr_specs_node(old, int4(old_first, old_first, sets, 0), old_name)
        let b = c_lr_specs_node(thin, int4(thin_first, thin_first, sets, 0), thin_name)
        t |> equal(b.z, (a.z & 0xffff) == 0 ? -1 : a.z, "set {sets}, a typedef name")
        if (b.z >= 0 && !key_exists(seen, b.z)) {
            seen |> insert(b.z)
            reached |> push(b.z)
        }
        thin.cp.failed = false
        thin.cp.err = ""
    }
    t |> success(taken > 0 && refused > 0)
    to_log(LOG_INFO, "THIN specifiers: {length(reached)} sets, {taken} words taken, {refused} refused\n")
}

[test(description = "each word the RD parser refuses wherever it stands is refused with its text at its token")]
def test_thin_refused_words(t : T?) {
    for (text in ["int x = _Generic(1, int: 2);", "_Imaginary x;", "__int128 x;", "__auto_type x = 1;", "__label__ x;", "int x = __real__ y;", "int x = __imag__ y;"]) {
        var rd, lr : CThinParser
        let want = reading(rd, text, Entry.UNIT, false)
        t |> success(find(want, " is not parsed") >= 0, want)
        t |> equal(reading(lr, text, Entry.UNIT, true), want, text)
    }
}

let private LABEL_ROWS = fixed_array(
    ("I : ;", true), ("T : ;", true), ("I : T : CASE N : DEFAULT : I ;", true), ("T : INT I ; T I ;", true), ("I ; I : CASE N :", true), ("T :", true),
    ("IF ( I ) T : I ; ELSE I : ;", true), ("I = I ? I : N ; CASE I ? N : N : ;", true), ("FOR ( T I = N ; ; ) I : ;", true), ("EXTENSION I ; I , I ;", true),
    ("IF ( I ) INT I ;", false), ("IF ( I ) I : INT I ;", false), ("IF ( I ) I :", false), ("I + I : ;", false))

// the tables the mode's parser runs, from the rules in its grammar's file, and the builder that names their symbols
def private thin_tables() : tuple<gb : LalrBuilder; t : LalrTables> {
    var rules : array<TextRule>
    var precs : array<TextPrec>
    for (line in split(fread("frontend/c_thin_grammar.das"), "\n")) {
        var inscope parts <- split(line, "\"")
        if (parts[0] == "    rule(") {
            rules |> push(TextRule(lhs = parts[1], rhs = parts[3]))
        } elif (parts[0] == "    prec_nonassoc(") {
            precs |> emplace(TextPrec(assoc = PrecAssoc.nonassoc, names <- [parts[1]]))
        }
    }
    let tokens <- {for (k in each(CLrTok.IDENTIFIER)); "{k}" => int(k)}
    var g <- grammar_from_text(rules, precs, "start", tokens)
    var res <- resolve_precedence(build_lalr(g.builder, g.root, DefaultReduction.consistent), g.builder)
    return <- (gb <- g.builder, t <- res.tables)
}

[test(description = "the statement rules behind the refused `\{`, run as tables: a word before a `:` where a statement starts is a label by the rules alone, before a declaration and a `}` in a block and before neither in a substatement")]
def test_thin_labels(t : T?) {
    let g <- thin_tables()
    let words <- {"(" => "LPAREN", ")" => "RPAREN", ";" => "SEMI", ":" => "COLON", "?" => "QUESTION", "=" => "ASSIGN", "+" => "PLUS", "," => "COMMA",
        "I" => "IDENTIFIER", "T" => "TYPEDEF_NAME", "N" => "INT_CONSTANT"}
    for (row in LABEL_ROWS) {
        var inscope terms <- [for (word in split("DECL_START INT I ( INT ) LBRACE {row._0} RBRACE", " ")); g.gb.term_index?[words?[word] ?? word] ?? -1]
        t |> equal(lr_parse(g.t, terms).ok, row._1, row._0)
    }
}

[test(description = "each empty rule of a level stands where the token it reports is the one it names: `level` with the operand's first token read, or right after a prefix operator or an entry's lead, `cast_level` with the type name's first token read, `level_next` where no token is read")]
def test_thin_level_rules(t : T?) {
    let g <- thin_tables()
    var held : table<string>
    var next, read = 0
    for (state in range(g.t.nstates)) {
        let k = g.t.kernels[state][0]
        let before = k.y > 0 ? g.t.prods[k.x].rhs[k.y - 1] : -1
        let after = before >= 0 ? g.t.term_names[before] : "a rule"
        if (g.t.defaulted[state]) {
            let rule = g.t.rule_names[g.t.prods[g.t.defred[state]].lhs]
            t |> success(rule != "cast_level", "state {state} after {after} opens a cast with no token read")
            if (rule == "level") {
                let of = g.t.rule_names[g.t.prods[k.x].lhs]
                t |> success(of == "prefixed" || of == "start", "state {state} after {after} in {of} opens the held token's level with no token read")
                held |> insert(after)
            }
            next += rule == "level_next" ? 1 : 0
        } else {
            for (term in range(g.t.nterms)) {
                let a = g.t.action[state * g.t.nterms + term]
                continue if (a >= 0)
                let rule = g.t.rule_names[g.t.prods[reduce_prod(a)].lhs]
                t |> success(rule != "level_next", "state {state} after {after} opens the next token's level with {g.t.term_names[term]} read")
                read += rule == "level" || rule == "cast_level" ? 1 : 0
            }
        }
    }
    var inscope names <- [for (name in keys(held)); name]
    sort(names)
    t |> equal(join(names, " "), "ALIGNOF AMP ASSIGN_START CONST_START DEC EXCLAIM EXTENSION GNU_ALIGNOF INC MINUS PLUS SIZEOF STAR TILDE TYPE_START")
    t |> success(next > 0 && read > 0)
}

[test(description = "the mode's two modules name no bracket stack, no token re-decided after an action and no old grammar; the adapter reads the kind of no token beside the one it is given")]
def test_thin_apart(t : T?) {
    let adapter = fread("frontend/c_thin.das")
    for (word in ["tok.index].kind", "toks[t - ", "toks[t + ", "SCAN_SIZE_WORD", "SCAN_ASSIGN_OP"]) {
        t |> equal(find(adapter, word), -1, "the adapter names {word}")
    }
    for (path in ["frontend/c_thin.das", "frontend/c_thin_grammar.das"]) {
        let text = fread(path)
        for (word in ["CLrNest", ".nest", "CLrSlot", "reclassify =", "TEMPORARY", "require c_grammar", "LABEL_NAME", "END_CUT"]) {
            t |> equal(find(text, word), -1, "{path} names {word}")
        }
    }
}
