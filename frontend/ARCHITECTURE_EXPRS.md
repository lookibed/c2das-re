# frontend Architecture - expressions and conversions

Companion to `ARCHITECTURE.md` in this folder; section numbers are unique across the family. It
describes `c_exprs.das`, which types the parser's expressions as C-IR expression nodes with every
conversion clang makes, `c_floats.das`, which computes floating constants, and the parts of
`c_ir.das` that place expressions in the unit: initializers, statements and the order their types
enter the table. Dumper A writes what clang's tree holds (`converter/dumper_a.das`, `dump_expr`),
so each rule here states what clang's semantic analysis puts in that tree.

## 38. Nodes {#c-exprs-nodes}

`c_expr` turns a parser expression into a C-IR node (`docs/c-ir-spec.md` section 6) whose `t` is
a pool type (`ARCHITECTURE_TYPES.md` section 24), qualified as clang types the node: a reference
has its declaration's type, a subscript and a dereference the pointer's target type. The node
carries no conversion at its top; the context that uses it adds them (sections 39 to 42). The
nodes: literals (section 43), a reference to a variable or function in scope (`CIr.ids`, bound by
the walk: a variable from its declaration on, so its own initializer sees it), `un`, `bin`,
`assign` with its operator, `cond`, `comma`, `call`, `index` (the base the pointer operand, the right one with `i_first` set when the source writes the index first, as Dumper A writes it: `converter/ARCHITECTURE.md` section 2; an index of no integer type is clang's error "array subscript is not an integer" at its `[`),
`cast` for an explicit cast, and `sizeof_v` with Dumper A's size of the type (a scalar its width, a
pointer and a function the pointer width, `long double` its 64 bits, an array its count of
elements). Parentheses set `paren` (a macro expansion's only around a shift or a bitwise operator,
`ARCHITECTURE_NAMES.md` section 88); `__extension__` is its operand. A reference, a subscript and a
dereference of a volatile-qualified type set `vol`.

A reference to a function an old-style definition defined has the type `R ()`, as clang's reference
does, while its calls convert by the definition's promoted parameters (section 42); a declaration
with no prototype keeps the type and prototype of an earlier one of the name (clang's composite
type), and a block declaration of a function declared before binds its prototype for the calls in
its block, though it adds no declaration (`int f(); ... { int f(double); f(1); }` converts the
argument to `double`). The builtin functions typed are those of `BUILTIN_FUNCTIONS`
(`ARCHITECTURE_SUBSET.md` section 123), only as callees: a reference has the type clang gives a
builtin, `<builtin fn type>` (`c_builtin_fn_type`, in the table `void (...)`, keyed apart), and its
decay is to a pointer to its prototype (`__builtin_expect`'s `long (long, long)`).

An identifier no variable, function or enumerator in scope names is clang's error at it, `use of
undeclared identifier`, or as a call's callee `call to undeclared function` (C99 has no implicit
declaration), unless the unit declares the name at file scope (a library declaration the builder
left untyped, or one after the use), the name begins with `__` (a builtin clang may know), or an own
header was read before it (`library_read`: the libc header of that name may declare it, and clang
then accepts the program): those are refused there, the last as `the identifier '<name>', which no
own header declares`. A reference to an object named `__start_<section>` or `__stop_<section>` the
unit does not define, a bound the linker defines, is refused at the reference. Refused, at the construct's place: a builtin other than as a callee, GNU's `?:` with
no middle operand, `__PRETTY_FUNCTION__` where section 128 refuses it, a statement expression other than a statement block
(section 44), a dereference,
subscript or call of a value of the wrong type, a cast or a conditional of types clang refuses.

Invalid C that clang rejects - with Dumper A's flags too, `-w` included, so Dumper A gives such a
unit no C-IR - is never built: the builder stops at its place with `<place>: <what> is invalid C,
which clang rejects` (`c_reject`). That covers a slot given a value it does not take (section 42),
the operands of a binary operator of a kind it does not take (`%`, the shifts and the bitwise
operators integers; `*` and `/` arithmetic; `+` arithmetic, or a pointer and an integer; `-` that,
or two pointers to compatible types; a comparison arithmetic, or a pointer and a pointer or an
integer; `&&` and `||` scalars), the operand of a unary `-` or `+` other than an arithmetic value
and of `~` other than an integer, a call whose argument count a prototype does not allow (fewer
arguments than its parameters, or more when it is not variadic), and a `_Static_assert` whose
condition is 0 (section 41).

## 39. Casts {#c-exprs-casts}

A conversion is a `cast` node over its operand, typed by the result. `c_implicit` adds an implicit
one as clang's `ImpCastExprToType` does: none when the operand has the result type already (the
same pool type, qualifiers included), and when the operand is itself an implicit cast of the same
kind, that cast is retyped instead of wrapped, so a promotion and the integer conversion after it
are one `IntegralCast`, while a promotion before an `IntegralToFloating` stays its own cast. The
conversion of a C library function's result to its redeclaration's (`ARCHITECTURE_SUBSET.md`
section 131) is never retyped: clang's tree holds no such cast, Dumper A adds it, and a conversion
after it is its own cast, as Dumper A writes it.

`c_rvalue` makes a node a value (C11 6.3.2.1), the conversion every context below starts with: a
function decays (`FunctionToPointerDecay`), an array lvalue decays to a pointer to its element,
qualifiers kept (`ArrayToPointerDecay`, a string literal's too), any other lvalue is read
(`LValueToRValue`, its type unqualified). A reference to an object, a string literal, a subscript
and a dereference of an object pointer are the lvalues. No conversion reaches the operand of `&`,
`sizeof`, `++` and `--`, or an assignment's left operand.

## 40. Operand conversions {#c-exprs-operands}

`c_promote` is clang's usual unary conversions: a value, then an integer narrower than `int`
converted to `int` (C11 6.3.1.1p2); a floating value stays as it is unless `#pragma clang fp
eval_method` puts `double` or `extended` in force (`r.fp`, `ARCHITECTURE_PP_PRAGMAS.md#pp-pragma-fp-state`),
which widens a narrower one to `double` or `long double`, as clang's Sema does. `c_arith` is the usual arithmetic
conversions (6.3.1.8): both operands promoted, then the one not of the common type converted to it:
the wider floating type; else the higher rank of one sign; an unsigned operand of rank at least the
signed one's; a signed type wider than the unsigned one; else the unsigned type of the signed one's
rank. Rank follows the spelling (`long` above `int` at one width, `long long` above `long`).

- `*`, `/`, `%`, `+`, `-`, `&`, `|`, `^` and the relational and equality operators on arithmetic
  operands: the usual arithmetic conversions; a comparison is `int`.
- `<<` and `>>`: each operand promoted alone; the result the left one's type.
- `&&` and `||`: each operand promoted; `int`.
- Unary `-`, `+`, `~`: the operand promoted. `!`: the operand a value only (clang does not promote
  it), `int`. `*`: the operand a value. `++`, `--`, `&`: none.
- A comparison with a pointer: both values; an integer operand converted to the other's pointer
  type, `NullToPointer` for a null pointer constant (`IntegralToPointer` else); two pointers of
  different pool types, the right one converted to the left one's type by `BitCast`, the left one
  when only it is a null pointer constant (as clang's `checkCompareOperands` does).
- Pointer arithmetic: the pointer a value, the integer promoted; the result the pointer's type;
  the difference of two pointers the dialect's `ptrdiff_t` (`long`, msvc's `long long`).
- `?:`: the condition promoted; arithmetic arms by the usual arithmetic conversions; else both
  values, two `void` arms `void`, one `void` arm `void` with the other promoted and cast `ToVoid`
  (GNU's extension, as clang takes it in C), a null pointer constant converted to the other arm's
  pointer type (`NullToPointer`, also over an explicit `(void *)0`). Two pointers of different types point at a
  type qualified by both pointees' own qualifiers (`int *` and `const int *` give `const int *`): a
  pointer to `void` when one arm points at `void`, that arm converted by `NoOp` and the other by
  `BitCast`; two pointers to types compatible apart from those qualifiers their composite type
  (`c_composite`, C11 6.2.7p3: an array of unknown size takes the other's size, so `int (*)[3]` and
  `int (*)[]` give `int (*)[3]`), the arm of another type converted to it by `BitCast`; two pointers
  to incompatible types both made `void *` by `BitCast` - an array's element qualifiers are no
  pointee's own here, so `int (*)[3]` and `const int (*)[3]` give `void *`, as clang gives them. Two pointers to functions one of which takes no parameter are refused: the
  pool keeps no mark of a prototype, so `int (*)()`, whose composite with `int (*)(double)` is that
  type, and `int (*)(void)`, which is incompatible with it, are one type there.
- `,`: both operands values; the right one's type. A `switch` controlling expression is promoted.

## 41. Constants {#c-exprs-constants}

`c_fold` evaluates an integer constant expression (C11 6.6) over typed nodes: integer and character
literals (an `int_lit`'s decimal text, `int_lit_text`'s in both dumpers), enumerators, integer casts, `sizeof`, `_Alignof`, `offsetof` (`ARCHITECTURE_CONSTS.md`),
the unary, binary, logical and conditional operators, each step held in its node's type (wrapped
to the width, unsigned arithmetic for unsigned operands), as clang folds them: a signed overflow
wraps, `LLONG_MIN / -1` is `LLONG_MIN` and `% -1` 0 with no trap, a shift count below 0 shifts the
other way by its magnitude and one past the promoted left operand's width less one is that width less
one, `&&` and `||` leave the right operand unevaluated where the left one decides, and
`__builtin_expect(v, e)` is `v`, `e` never evaluated, as clang's evaluator reads it. A division by zero does not fold, nor does a comma operator (no
integer constant expression holds one). It is
the unit's one evaluator: for a `case` label (its `v` and a GNU range's `hi`,
`ARCHITECTURE_CONSTS.md` section 77), an index designator, and through
`CTypes.fold` an array size (`ARCHITECTURE_TYPES.md` section 26); `c_fold_node` types a parser
expression and folds it. A typed size expression adds pool types only, as Dumper
A's table holds the folded array type and no node of its size. A null pointer constant
(`c_is_null`, 6.3.2.3p3) is an integer constant expression of value 0, or an explicit cast of one
to `void *`. A floating constant cast at once to an integer type is an integer constant (6.6p6),
its value truncated toward zero (`c_float_integer`), so `(int)0.0` is a null pointer constant; cast
to `_Bool` it is 1 for any nonzero value (6.3.1.2p1), so `(_Bool)0.5` is 1. A `sizeof` of a
function type is GNU's 1, its node's value as Dumper A writes it and its fold, as clang folds it. A `_Static_assert`'s condition is folded the same way where it stands, at file scope
or in a block, and adds nothing to the C-IR: 0 is invalid C, and a condition the builder cannot
fold yet is refused.

## 42. Conversions to a slot's type {#c-exprs-slots}

`c_assigned` converts as by assignment (6.5.16.1, clang's copy initialization) to the slot's type
unqualified: the operand a value, then arithmetic to arithmetic by the pair's kind (`IntegralCast`,
`IntegralToFloating`, `FloatingToIntegral`, `FloatingCast`, `IntegralToBoolean`,
`FloatingToBoolean`); to a pointer `NullToPointer` from a null pointer constant, `NoOp` from a
pointer whose type differs only in qualifiers at its pointer and array levels (`char *` to `const
char *`, and `char **` to `const char **`, which clang takes with a warning), `BitCast` from a
pointer to a compatible type or from or to a pointer to `void`; a pointer to `_Bool`
`PointerToBoolean`. Every other pair is invalid C clang rejects (section 38): an integer other than
a null pointer constant to a pointer and a pointer to an integer other than `_Bool` (clang's
`int-conversion`, an error by default), a pointer to an incompatible type
(`incompatible-pointer-types`; a pointer to an integer type of one rank but the other sign, an
enum counting as its integer type, is no such type: clang warns, `pointer-sign`, and `BitCast`s it), a floating value to a pointer, a value
of no scalar type to a scalar. Compatibility is the pool's (`c_composite`): the pointees' own
qualifiers aside (an array's element's too), qualifiers match at every level, a function type's
result and parameters included (`int (*)(const int *)` and `int (*)(int *)` are incompatible, an
error in clang, though C11 6.7.6.3p15 drops a parameter's own qualifiers); a function with no
parameter is compatible with any function of its result, `()` and `(void)` being one type there. A literal is converted, never retyped (`char c = 1`
is an `IntegralCast` over `1`). The slots:

- a scalar initializer, braced or not, and a list's items, each to the type of the position it
  fills (`ARCHITECTURE_INITS.md`);
- an assignment's right operand to the left one's type; a compound assignment's right operand
  promoted and converted to the computation type, the usual arithmetic conversions of the promoted
  left type and it (no node on the left operand), a shift's and a pointer's promoted alone;
- a `return` value to the function's result type (a `void` function's value only made a value);
- a call's arguments: within a prototype's parameters each to its parameter's type; past them, or
  when the callee has no prototype, by the default argument promotions (6.5.2.2p6: promoted, `float`
  to `double`); a call by name of a function an old-style definition defined converts its arguments
  to that definition's parameter types promoted, as clang does. A name in parentheses (`(f)(1)`)
  calls by name all the same: its prototype counts the arguments and its definition converts them.

An explicit cast takes its operand as a value (to `void` too) and its kind from the two types:
`NoOp` when they differ in qualifiers at their pointer and array levels at most (a function type's
own are part of it: `(const int (*)(void))` over `int (*)(void)` is a `BitCast`), the arithmetic
kinds as above, `ToVoid`, `NullToPointer` for a null pointer constant integer to a pointer,
`IntegralToPointer`, `PointerToIntegral`, `PointerToBoolean`, `BitCast` between other pointers.

## 43. Literals {#c-exprs-literals}

An integer literal takes the first type of its list that holds its value (6.4.4.1): decimal with no
suffix `int`, `long`, `long long`; octal, hex or GNU binary (`0b`, read in base 2) with no suffix
the signed and unsigned types of each rank in turn; `u`, `l`, `ll` and their combinations their own
lists; the widths the dialect's; a decimal one no type of its list holds `unsigned long long`, clang's
"interpreting as unsigned". Its base, digits and suffix are the preprocessor's number reader's
(`pp_number_read`, `ARCHITECTURE_EVAL.md#pp-eval-literals`), `0o` octal among them; its `v` is the
decimal value. Under msvc an `ll` literal without `u` past `long long` is a `long long`
of the wrapped value, as clang's MSVC compatibility types it (`0xc000000080000000LL` is
-4611686016279904256), and a Microsoft `i8`, `i16`, `i32` or `i64` suffix makes it `char`, `short`,
`int` or `long long` (unsigned after `u`) of its value cut to that width. An imaginary constant, a
`wb` (`_BitInt`) one, an `i128` one, and a floating one with `q` or `f16` are refused. A character constant is an `int` of the one byte it holds, read as plain
`char` (unsigned under both dialects); a multi-character one an `int` of its bytes in turn, the last
four kept (`'abcde'` is `0x62636465`), as clang's literal parser values it; with `L` the dialect's
`wchar_t` (`int`, msvc's `unsigned short`), with `u` `unsigned short`, with `U` `unsigned int`, of
the one character it holds held in that type (`L'\x80000000'` is `INT_MIN`; `wide_units`: an octal or
hex escape its whole value, a code unit and not a byte, `L'\x100'` and `L'\400'` 256, a universal
character name and a UTF-8 sequence of the source their code point).
Every escape - simple, octal, hex, `\u`, `\U`, and the delimited `\x{}`, `\o{}`, `\u{}` and
named `\N{}` forms - is read by the preprocessor's escape reader (`pp_read_escape`,
`ARCHITECTURE_UCN.md#pp-ucn-names`), so a literal's value is clang's; a literal one of its escapes
makes an error is refused by the C token reader first (`ARCHITECTURE_COMPILE_DIAGS.md#pp-compile-diags`),
and so is a prefixed constant of two characters or one past its type; both set `is_char`. A string literal is `char[N]` of its bytes,
escapes decoded, a universal character name as its UTF-8 bytes, adjacent literals joined, the NUL appended; a
`u8` one the same, a raw one (`R`, `u8R`, which clang takes under gnu17) its bytes as written between
`delimiter(` and `)delimiter`; a wide one (`L`, `u`, `U`, raw too), which `docs/c-ir-spec.md` scopes out, is
refused at the place clang's tree gives the literal, its first token's, a concatenation's first literal. A floating constant is `float` with `f`, `long double` with `l`, else `double`, its `v` by
section 45.

## 44. Order and statements {#c-exprs-order}

Dumper A interns a node's type before its operands' (`dump_expr_node` reads the node's type, then
dumps its children), left to right (a subscript's as the source writes them, `i_first`'s index
first), and a `sizeof`'s operand type, or its operand expression's
types, after its own. `c_exprs_use` turns a typed expression's pool types into table indices in that
order, and the walk of `c_ir.das` calls it where Dumper A dumps the expression: a variable's
initializer right after the variable's type; in a body each statement's expressions in source order
- an `if`'s condition before its branches, a `while`'s before its body, a `do`'s after, a `for`'s
initializer, condition and step before its body, a `switch`'s controlling expression, a `return`
value. A `case` label's expression adds no type (Dumper A writes clang's value of it, not its tree).

The statements are Dumper A's shapes: a block's declarations as its statements (a local's `decl`, a
hoisted `static` a `null` with the static in `decls` as a global named `<function>_<name>` before
the function, an `extern` a `null`, a block function declaration nothing), `case`, `default` and a
label as markers followed by the statement under them, a `for`'s declaration as a compound
statement in `init_s`, an expression statement (and a `for`'s initializer and step, an `if`,
`while`, `do` or `for` condition) made a value, a GNU statement expression used as a statement - through
parentheses, `__extension__` and a cast to `void` - as its compound statement. The names are
`ARCHITECTURE_NAMES.md`'s.

## 45. Floating constants {#c-exprs-floats}

Dumper A writes a floating constant as clang's decimal text of its value read back by the C
library's `strtod` and printed by `%a`. `c_floats.das` does it in das alone, since the frontend
loads no native module (`ARCHITECTURE.md` section 2): the literal's exact value - a decimal one as a
big integer times a power of ten, a hex one as a big integer times a power of two - is rounded to
the nearest value of the type with ties to even - or in the direction `#pragma STDC FENV_ROUND`
puts in force where the literal stands, in every context (section 116) - a value below the smallest
normal keeping fewer bits and one past the largest finite infinite, or the largest finite where the
direction rounds toward zero (`c_float_value`). A `float` constant's value then
goes through clang's text of it, nine significant digits cut and rounded up when the first digit
cut is 5 or more, as LLVM's `APFloat::toString` does (`c_float_decimal`), read back as a double. A
double's seventeen digits read back to the same double, so it is printed as it is. A `long double`
constant is a double, as the C-IR's `long double` is (`docs/c-ir-spec.md`, the `float` kind), under
linux as under msvc: its digits are rounded to a double in the direction in force. The print
(`c_hex_float`) is glibc's `%a` of a double: `0x1.<hex digits>p<exponent>` without trailing zero
digits, a subnormal `0x0.<hex digits>p-1022`, zero `0x0p+0`, infinity `inf`.

## 116. Floating folds {#c-exprs-fold-floats}

`c_fold_float` folds a floating expression as clang's evaluator does: each literal, `+ - * /`, unary
minus, conversion from an integer, between floating types and a `const` object's recorded value
(`CTypes.const_folds`, recorded where the object's initializer folds) exact over big integers
(`CFloatValue`), then rounded to the node's type in the direction in force (`c_round_mode`: none and
`FE_DYNAMIC` are nearest, as clang folds them), a quotient carrying three bits past the precision and
its remainder. An exact zero sum is `-0` only rounding downward, `0/0` and `inf - inf` give a positive
NaN, `x/0` an infinity. `c_fold` reads a floating operand through it - a conversion to an integer
truncated toward zero, `!`, `?:`, comparisons and `&&`/`||` - so an enumerator, a case label and an
array size clang's evaluator folds from floating arithmetic fold in the direction too; a block's
automatic object or typedef (`CTypes.vla_sizes`) takes no such fold, its array being a
variable-length array to clang.

Clang's code generation writes the folded value of a static object's initializer and of an
automatic array's or record's whose items all fold, in memory, a compound literal's it is copied from too (`c_aggregate_literal`); the native -O0 build computes every
other automatic expression at run time, to nearest unless the program calls `fesetround`, but the conditions and logical operands its code generation folds (`ARCHITECTURE_CONSTS.md#c-consts-condition-folds`). An automatic
`const`, not `volatile`, scalar whose initializer folds holds its run-time value in its storage, and
each direct read of it (no address, pointer, `memcpy` or `*&`) is the fold (`c_constant_automatic`). In an automatic object's initializer (`CTypes.folds_automatic`) a comma whose left operand folds without a side effect is its right operand's fold, and a read of a compound literal - the literal, its member, its union's initialized member, its element at a constant index - is its item's fold (`c_literal_read`). An
initializer with a side effect does not fold, nor under `FENV_ACCESS ON` one with an inexact floating
operation; a `long double` node folds as the C-IR's `double`, in the direction in force, as the `-mlong-double-64` build does, its truth tested by a comparison, `!`, `&&`, `||` or a condition too. A floating operand of `&&` or `||` is its fold's truth (`c_float_nonzero`), in a static's initializer as in an automatic one's. `c_fold_constants` replaces
each item of a static or constant aggregate that holds a floating operation by its folded literal under a directed rounding and wherever it reads a `const` object's value - an infinite or NaN value too, as section 118 writes it. A `const` scalar whose fold das's arithmetic to nearest
does not compute (`c_reads_fold`: a directed rounding's other value, never a NaN, section 117) keeps its initializer, and `c_rvalue` writes each direct read of it as the fold
(`CTypes.read_folds`). A conversion of a static's floating constant to an integer type that does not hold it is clamped to the type's range, as clang writes it, and so is one inside an automatic `const` scalar's fold (`CTypes.folds_saturated`), as clang's evaluator folds it. Each replacement is a new
node of the item's own, so no folded value reaches another node, and it carries no macro mark: the
expansion prints expanded. A call of `__builtin_copysign`, `f`, `l` or a quiet comparison (`__builtin_isgreater` to `__builtin_isunordered`) whose two operands fold, under `FENV_ACCESS ON` none inexact, is the literal of its fold, as clang's -O0 build stores it (`folded_fp_builtin`); its operands are read past the negations section 117 adds (`clang_fold`).

## 117. NaN signs {#c-exprs-nan-signs}

A NaN's sign is part of what the program prints (`%a`, `%f` show `-nan`). Clang's folds make an
invalid operation's NaN (`0/0`, `inf - inf`, `0 * inf`) positive; the x86-64 run time - the native
build's unfolded arithmetic and das's arithmetic alike - makes it negative; both carry a NaN
operand's sign through an operation and flip it under unary minus. Clang's code generation folds
every operation `c_fold_float` folds unless its floating point is constrained (`c_fp_constrained`: a
directed rounding, `FENV_ACCESS ON`, an exception mode other than ignore - `FE_TONEAREST` and
`FE_DYNAMIC` are not); constrained, it computes them at run time and folds only an initializer its
evaluator folds (section 116's items). A function is constrained whole where its body's or any inner
block's options do (`c_fn_constrained`), code outside that block and an inner `FE_TONEAREST` one too. So the builder hands each such folded invalid operation on
negated (`c_nan_signed`): `binary` as it makes the node where nothing is constrained, `fold_item` over
an item's operations innermost first where it is. The negation is the run-time NaN's, so das prints
clang's sign; an operation with a NaN operand needs none, its operand already signed as clang's. A
`const` NaN scalar holds that form, each read its storage (clang's constrained storage is the run-time
NaN, its direct read the fold): a NaN result's sign waits for the owner's ruling, fix queue row 307.

## 118. Infinite and NaN constants {#c-exprs-special-values}

A floating value the builder writes for clang's fold (section 116) is one `float_lit` (`c_float_node`),
as `docs/c-ir-spec.md` spells it: `-` before a negative value, `inf` for an infinity, never an
expression that recomputes it. A fold whose value is a NaN keeps the form `-(0.0 / 0.0)` of its type:
`used` replaces each `nan(0x0)` literal (`c_nan_values_built`), positive as clang's (section 117), a
negative one negated; it waits for the owner's ruling on a NaN result's sign, fix queue row 307, so
its C-IR differs from Dumper A's one `nan(0x0)` literal. A literal past the largest finite in the direction it was read in is `inf` too; a
unary minus the source writes stays its node. The emitter writes an infinity as `HUGE_VAL`, so the
program prints clang's value; an integer context (a comparison, `?:`, an array size, a case label)
folds the literal itself.
