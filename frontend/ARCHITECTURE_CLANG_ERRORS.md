# frontend Architecture - clang's semantic errors the builder raises

Companion to `ARCHITECTURE.md` in this folder; section numbers are unique across the family. It
describes errors clang's Sema raises on C the parser reads whole, which the C-IR builder raises in
clang's words at clang's place (`c_clang_error`), so Dumper C has no C-IR for a unit Dumper A's
clang has none for.

## 145. A chained comparison {#c-exprs-chained}

A relational operator (`<`, `>`, `<=`, `>=`) whose left operand is a relational comparison not in
parentheses is an error of clang under the project's flags (`-Wparentheses`, an error by default
that `-w` does not silence): "chained comparison 'X <op1> Y <op2> Z' does not behave the same as a
mathematical expression", the letters as clang writes them and the two operators as written
(`chained_comparison`, `c_exprs.das`). It stands at the outer operator; an operator a macro's body
wrote stands at that macro's use, the place the token reader gives the token
(`ARCHITECTURE_EXPAND.md#pp-places`). The check reads the parse tree after both operands are
built, so a parenthesized left operand (a PAREN node, the macro's parentheses too) passes, and a
longer chain fails at its innermost pair first, as clang's first error does. An equality operator
on either side, and a relational one over an equality, is no error and is typed as clang groups it.
