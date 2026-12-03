# converter Architecture - Dumper A's static folds

Companion to `ARCHITECTURE.md` in this folder, continuing section 3 of `ARCHITECTURE_DUMPER.md`.

### A static initializer is clang's fold where the default mode gives another value {#static-folds}

Clang folds the initializer of a static-storage variable at translation time, in the rounding
mode a `#pragma STDC FENV_ROUND` sets there (to the end of the unit at file scope, to the end of
the block in a block); the pinned clang's -O0 build computes every other expression at run time
in the hardware's default mode, its constrained intrinsics' `round.upward` notwithstanding, and
reads a literal in the pragma's mode. The converted program computes in das, in the default mode.

So the libclang pass records clang's own fold (`clang_Cursor_Evaluate`) of each expression under
a static-storage variable with an initializer that computes in floating point: a `float` or
`double` result, or an integer converted or compared from one (`register_static_folds`). A fold's
key is the variable's instance (its location and how many variables there the walk met before, so
a file included twice gives each inclusion its own), the expression's extent (its first token's
key and the expansion offset past its last token: libclang ends a cursor whose last token a macro
expansion gives where the expansion ends, which the dump's node reaches through the expansion's
end, `note_expansion_end`), the expressions enclosing it with that extent (`1.0` and `1.0 / 3.0`
of `#define THIRD (1.0 / 3.0)` share one), and its type's width and signedness. The dump folds
bottom up, so a node an outer one encloses at one extent is written again by the outer node's fold.

The dump of a static initializer evaluates each node's C-IR as the program will, in the default
mode (`default_value`: literals, `sizeof`, negation, the four operations and comparisons of
floating operands, conversions to and from floating types, an integer past 2^53 or a value past
`int64` not read), and writes clang's fold as a literal only where the two differ, or, where the
evaluation reads no value, in a unit that spells `FENV_ROUND` (in a file of a static variable or
any program file included). A unit without the pragma folds in the default mode, so its
initializers keep their expressions.

Under `#pragma STDC FENV_ACCESS ON` libclang's evaluator folds no floating expression, though
clang folds a static initializer alike with or without it; the unit is parsed again with each
`FENV_ACCESS` of the files read blanked to spaces, every location keeping its offset, and that
parse's folds are taken (`refold_static_folds`). `long double` has no fold here.

### An integer static initializer is clang's fold where das computes another value {#integer-folds}

Clang folds an integer expression of a static initializer with its own evaluator, which defines
what C leaves undefined: a shift count past the width shifts by the width less one (`1 << 40` is
`INT_MIN`, `1u << 32` is 2147483648, `1 >> 40` is 0), a negative count shifts the other way by its
magnitude (`1 << -1` is 0), and `INT_MIN / -1` is `INT_MIN`. das shifts as the hardware does, the
count masked to the width (`1 << 40` is 256), and refuses the division; every other integer
operation (wrapping `+ - *`, `/` and `%` toward zero, conversions modulo the width) is computed
alike on both sides (`docs/lowering-examples.md`, "Semantics that match with NO shim").

So the libclang pass records clang's fold of every integer expression of a static-storage
initializer too, keyed as the floating ones are, and the dump evaluates each integer node as das
will compute it (`default_integer_binary` and the integer arms of `default_value`: literals,
`sizeof`, `- + ~ !`, the binary operators, `&& ||`, an integer `?:`, conversions between integer
types). For a node whose operands are integers (`computes_in_integers`) the fold is written as a
literal where the evaluation differs, and where it reads no value for an arithmetic node (`un`,
`bin`, `cast`, `cond`: a shift count out of range, a division by zero or of a signed type's least
value by -1); a node of any other kind (an enumerator, `offsetof`, a reference to a constant)
holds the value clang gives it on both sides, so it keeps its spelling and lends that value to
the nodes enclosing it (`held_value`). A node with a floating or pointer operand keeps the rule
above. An initializer das computes as clang folds it keeps every expression as
spelled (`sizeof(int) * 2`, `E3 | 4`, `1 << 31`, `INT_MAX + 1`). Run-time shifts are not folds:
the -O0 build shifts as the hardware does, as das does; an automatic `int x = 1 << 40` is
`poison` in clang's IR and has no value to match.
