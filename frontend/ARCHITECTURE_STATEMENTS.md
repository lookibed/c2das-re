# frontend Architecture - the C parser's statements

Companion to `ARCHITECTURE.md` and `ARCHITECTURE_PARSER.md` in this folder; section numbers are
unique across the family. It describes how Dumper C's parser reads a statement: the function
bodies of `ARCHITECTURE_PARSER.md` section 22 and the statement expressions of its section 18,
and how the builder opens a definition's body with its parameters' sizes (section 121).

## 23. Statements {#c-statements}

`c_statement` reads one statement (C11 6.8). A compound statement opens a scope and a nesting
level and holds declarations and statements in any order. Where a block item stands, it is a
declaration when its first token past any `__extension__`s is a storage class, a function
specifier, `_Static_assert` or a type name's first token (section 16), but an identifier followed by
`:`, which is a label even when it names a typedef, and attributes followed by `;`, which are a
null statement's (`__attribute__((fallthrough));`), unless an `__extension__` before them makes a
declaration of attributes alone, as clang takes it; attributes before anything else start a
declaration. An `__extension__` before an expression is the expression's (section 18). A function
definition in a block, a GNU nested function, is refused at its `{`.

A run of labels, `name:` with the attributes after it, `case` with a constant expression and a GNU
range's `... last`, and `default`, is read in a loop, each label the statement of the one before,
so a long run costs no recursion. As clang takes it, a label among a block's items may stand at the
block's end, its statement missing, or before a declaration; a label that is the body of `if`,
`while`, `for`, `do`, `switch` or a `case` takes a statement only (`if (1) l: int x;` is `expected
an expression`). Every label of a run ends where clang's range ends it (`c_labels_end`): with the
run's statement - its last token, a declaration's `;` (`c_statement_end`) - or, with none, at the
last label's `:`. An asm statement ends at its `)`.

`if`, `switch`, `while`, `do` and `for` are each a scope, and each body is a scope and a nesting
level of its own (C11 6.8.4p3, 6.8.5p5), so a declaration in a `for`'s first clause or anywhere
in a body ends with the statement. A `for` declaration takes `auto` or `register` alone as its storage class
(C11 6.8.5p3); any other is `expected 'auto' or 'register' as a for declaration's storage class`. An `else` binds to the nearest `if`; a chain of `else if` is
read in a loop, so a long chain costs no recursion. `goto` takes a label name, `return` an
optional expression. A declaration where a body must stand is no statement: `if (x) int y;` is
`expected an expression`.

The GNU forms: a statement expression `({ ... })` is a primary expression holding a compound
statement, whose declarations end with it. An asm statement takes `volatile`, `inline` and `goto`, each
once, a template, and up to three sections: outputs and inputs, each operand an optional `[name]`,
its constraint and its expression in parentheses, read as any expression, so an enumerator or a tag
declared in it binds where clang binds it; then clobbers, string literals. The template, the
constraints and the clobbers are ordinary or raw string literals, as an asm label's are
(`asm_literal`): a wide or Unicode one is clang's error at the token after it, `cannot use wide
string literal in 'asm'` or `cannot use unicode string literal in 'asm'`. The builder writes a compiler barrier - an empty template, no
output and no input, clobbers aside - as the empty statement, as Dumper A does, and refuses every
other asm, which Dumper A fails. `asm goto` takes its labels after a fourth `:`, identifiers
separated by `,` (a section ended before it is clang's `expected ':'`). `::` is two `:` tokens
(section 14), as C17 has no `::`.

## 121. A definition's parameter sizes {#c-parameter-sizes}

clang evaluates the size expression of every array parameter of a function definition at its
entry, once per call, left to right across the parameters; a prototype's sizes, a function pointer
parameter's own parameter list (prototype scope) and the bound of a type a typedef names are never
evaluated there, and `static` or qualifiers in the brackets change nothing. The parameter becomes a
pointer, so only the outermost bound reaches the entry (`c_parameter_size`); an inner bound is a
variably modified type, refused as a variable-length array. The builder writes each size with an
effect as an expression statement of the size itself at the head of the body, placed at its `{`,
in parameter order; a K&R definition's in its identifier list's order, each size typed in the
scope of the declarations before its own, as clang reads the declaration list. A size has an
effect unless it is built only of literals, references to non-volatile objects, parameters and
enumerators, unary operators other than `++` and `--`, binary operators other than assignment,
`?:`, casts and a `sizeof` or `_Alignof` that folds; the rule is syntactic, Dumper A's, so a size
with no effect adds no statement and the C-IR of such a definition is unchanged.

Each parameter is in scope from the end of its declarator (C11 6.2.1p4): a later parameter's size
reads it, an earlier one's reads what the name meant before, a later parameter being clang's
`use of undeclared identifier`. The function's own name and its parameters' are pending
(`c_pend`) while the declarator is typed: an unbound use of one is clang's undeclared identifier
or undeclared function even after an own header, as no libc header's name stands in for it. A
size outside any body is at file scope, where a statement expression is clang's error; a `[*]`
in a definition's parameter is clang's `variable length array must be bound in function
definition` at the parameter's name, and outside a prototype `star modifier used outside of
function prototype`. A parameter whose name a statement before it reads as a
file-scope name takes a free name (`ARCHITECTURE_NAMES.md#c-names-locals`), as the statement
stands in the body the parameter's name would otherwise shadow.
