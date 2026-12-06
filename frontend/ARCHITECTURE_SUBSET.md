# frontend Architecture - the rest of Dumper A's subset

Companion to `ARCHITECTURE.md` in this folder: the forms of Dumper A's subset beside expressions,
records, initializers and constants, section 121. Each is written as Dumper A writes it
(`converter/ARCHITECTURE_DUMPER.md`); what Dumper A refuses, or where the builder cannot give
clang's answer, is refused at its place.

## 121. Builtin functions {#c-subset-builtins}

A `__builtin_*` name is typed from `BUILTIN_FUNCTIONS` (`c_exprs.das`): a reference is clang's
`<builtin fn type>`, read only as a callee, and its decay is a pointer to the prototype the pinned
clang declares (`c_builtin_spelled` reads the spellings: `size_t` and `uint64` follow the dialect,
a pointee keeps its `const`; a pointer's own `restrict` is dropped, as no slot reads it), so each
argument converts to its parameter's type and a variadic one's extra arguments take the default
argument promotions. The builtins clang checks itself (`__builtin_signbit`, the `add`, `sub` and
`mul` overflow builtins) have the prototype `()`: their arguments are made values and take no
other conversion, as clang leaves them, and clang's own checks stand (`builtin_operands`):
`__builtin_signbit` takes one floating value, an overflow builtin two integers and a pointer to a
non-const integer, else the call is invalid C. `__builtin_choose_expr(c, a, b)` is the operand the
folded `c` chooses; the other one is typed and dropped; a `c` the builder cannot fold is refused,
and other than three operands is invalid C. A builtin the table lacks stays an unknown identifier.
