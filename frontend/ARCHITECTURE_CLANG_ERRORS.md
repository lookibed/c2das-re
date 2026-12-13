# frontend Architecture - clang's semantic errors the builder raises

Companion to `ARCHITECTURE.md` in this folder; section numbers are unique across the family. It
describes errors clang's Sema raises on C the parser reads whole, which the C-IR builder raises in
clang's words at clang's place (`c_clang_error`), so Dumper C has no C-IR for a unit Dumper A's
clang has none for.

## 145. A chained comparison {#c-exprs-chained}

A relational operator (`<`, `>`, `<=`, `>=`) whose left operand is a relational comparison not in
parentheses is clang's diagnostic "chained comparison 'X <op1> Y <op2> Z' does not behave the same
as a mathematical expression", the letters as clang writes them and the two operators as written
(`chained_comparison`, `c_exprs.das`). It is a warning of group `-Wparentheses` that clang maps to
an error by default, so `-w` leaves it an error; the builder raises it only where the group's state
at the outer operator is error (section 146) and converts the comparison as clang groups it,
`(X <op1> Y) <op2> Z`, elsewhere. The forms held to clang are the probed ones: the plain form, in a
return, an `if`, a static, a file-scope initializer, an enumerator and `sizeof`, mixed operand
types, a longer chain, a sum between the operators, a macro's operator; and the states of section
146. It stands at the outer operator; an operator a macro's body wrote stands at that macro's use,
the place the token reader gives the token (`ARCHITECTURE_EXPAND.md#pp-places`). The check reads
the parse tree after both operands are built, so a parenthesized left operand (a PAREN node, the
macro's parentheses too) passes, and a longer chain fails at its innermost pair first, as clang's
first error does. An equality operator on either side, and a relational one over an equality, is no
error and is typed as clang groups it.

## 146. A warning group's state at a token {#c-diag-state}

`c_warning_state` (`c_diag_state.das`) answers clang's state of a warning group at a token - error,
warning (which the project's `-w` hides) or ignored - from the two states the preprocessor keeps,
and `c_clang_warning_error` raises a warning clang maps to an error by default only where that
state is error. At a token whose expansion place is a system header's line
(`CToken.system_header`, `pp_system_line` as the token's inclusion read it; `ARCHITECTURE_PP_SYSTEM.md`)
every group is ignored, a group mapped to an error included: clang hides `-Wparentheses` and
`-Wint-conversion` there, under a pragma `error` too. Elsewhere the group starts at its default and
the diagnostic pragmas of the ledger (`ARCHITECTURE_PP_PRAGMAS.md#pp-pragma-diagnostic`, only those
that act) before the token in the unit's token order set it: `ignored`, `warning`, and `error` or
`fatal` (an error). A pragma naming a group acts on every warning in that group's subtree of clang's
group tree, so it sets the group when it names the group itself, `everything`, or any group above it
in the tree; the last acting pragma before the place wins, whichever of them it names. The groups
above a group are data generated from `diagtool tree` of the pinned clang 22.1.8 (`UMBRELLAS`: every
group on the paths from the tree's roots down to it), rows for each group the frontend asks about:
`parentheses` (under `all`, under `CL4`; not under `most` or `extra`), `implicit-function-declaration`
(`implicit`, `most`, `all`, `CL4`) and `int-conversion` (`int-conversions`, `conversion`, `non-gcc`).
A `push` saves the state and a `pop` restores it. The order is the translation unit's, so a
pragma in an included file acts after the include returns and a `_Pragma` between two operators
acts on the later one; a `-Wno-` or `-Werror=` spelling, an unknown group and a pragma with a token
after its option make no entry, as in clang. A macro's tokens take the state at the macro's use,
a system header's macro used in a user file included.

## 147. A call of an undeclared function {#c-exprs-implicit-call}

A call whose callee is an identifier no declaration in scope binds, and that the unit declares
nowhere or, for a C library function clang declares itself, declares only after the call, is clang's
diagnostic of group `-Wimplicit-function-declaration` (under `-Wimplicit`, `-Wmost`, `-Wall`,
`-WCL4`), an error by default (`implicit_declaration`, `c_exprs.das`). It stands at the callee's
name, a macro's callee at the macro's use, and the builder raises it only where the group's state
there is error (section 146). Its text is "call to undeclared function '<name>'; ISO C99 and later
do not support implicit function declarations", and for a C library function clang declares itself
(`LIBRARY_BUILTINS`, `ARCHITECTURE_SUBSET.md` section 131) "call to undeclared library function
'<name>' with type '<T>'; ..." with the library type as clang prints it (`c_library_type_text`,
`c_types.das`): a pointer's `*` and `restrict` after its pointee, `size_t` as `__size_t` followed by
` (aka '<T>')` with the dialect's `unsigned long` or `unsigned long long`, with or without a
`size_t` typedef in the unit, and ` __attribute__((noreturn))` after the parameters of `exit`,
`_Exit`, `_exit` and `abort`. Where the state is not error clang declares the function implicitly
and accepts the call: the builder binds a library function's type, as Dumper A reads clang's
implicit declaration, for the rest of the unit past every block and every `pop`, as clang's implicit
declaration of a builtin holds, and writes no declaration; any other name is refused. A later
declaration or definition of the library function merges with the implicit one as a declaration
after a declaration does: one `c_library_redeclared` keeps or records is converted, and one it
refuses is refused as Dumper A refuses it; the implicit declaration has external linkage, so a later
`static` one is refused as one after an explicit declaration is. After an own header the call is the
own header's refusal where the state is error (`ARCHITECTURE_EXPRS.md`), and follows the same rule
elsewhere.
