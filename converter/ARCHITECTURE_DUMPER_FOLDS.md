# converter Architecture - Dumper A's static folds

Companion to `ARCHITECTURE.md` in this folder, continuing section 3 of `ARCHITECTURE_DUMPER.md`.

### A static initializer is clang's fold where the default mode gives another value {#static-folds}

Clang folds the initializer of a static-storage variable at translation time, in the rounding
mode a `#pragma STDC FENV_ROUND` sets there (to the end of the unit at file scope, to the end of
the block in a block); in a function the pinned clang's -O0 build folds what
[the local folds](#local-folds) and [the condition folds](#condition-folds) name and computes
every other expression at run time in the
hardware's default mode, its constrained intrinsics' `round.upward` notwithstanding, and reads a
literal in the pragma's mode. The converted program computes in das, in the default mode.

So the libclang pass records clang's own fold (`clang_Cursor_Evaluate`) of each expression under
a static-storage variable with an initializer, in the initializer's cursor tree
(`register_static_folds`), by the variable's instance (its location and how many variables there
the walk met before, so a file included twice gives each inclusion its own), and the dump joins
that tree to its own by position ([the join](#fold-join)). `long double` is `double`
(`docs/c-ir-spec.md:65`), and every clang run of the unit lays it out so
([the frontend flags](ARCHITECTURE_DUMPER_MACROS.md#predefined)), so its folds are `double`'s, never
the 80-bit evaluation's: `1.0L / 3.0L` upward is 0.33333333333333337 and `sizeof(long double) << 40
>> 40` is 8, as the native build with `-mlong-double-64` gives.

The dump of a static initializer evaluates each node's C-IR as the program will, in the default
mode (`default_value`: literals, `sizeof`, negation, the four operations and comparisons of
floating operands, conversions to and from floating types, an integer past 2^53 or a value past
`int64` not read), and writes clang's fold as a literal only where the
two differ, or, where the evaluation reads no value, in a unit that spells `FENV_ROUND` (in a file
of a static variable or any program file included). A unit without the pragma folds in the default
mode, so its initializers keep their expressions, with three exceptions in any unit: a NaN; a
floating builtin call clang folds (`-__builtin_nan("5") * 1.0`), which has no run-time counterpart;
and a conversion of a floating operand to an integer or enum type whose operand is not finite or,
truncated toward zero, lies outside the type, where clang's fold saturates (`(int)1e19` is
2147483647, `(unsigned)-1.0` 0, `(int)(0.0 / 0.0)` 0) and das converts as the hardware does (an
enum through `int`). A conversion to `_Bool` compares with zero in both.

Under `#pragma STDC FENV_ACCESS ON` libclang's evaluator folds no floating expression, though
clang folds a static initializer alike with or without it; the unit's preprocessed text (`clang
-E -dD` under the unit's flags), where clang's preprocessor writes every pragma as a line
`#pragma STDC FENV_ACCESS ...` of its own, whatever spelled it (a directive across line
continuations or tabs, a `_Pragma`, a macro stringizing one) and no other line so, is parsed again
with each such line's `FENV_ACCESS` blanked (`refold_static_folds`); the `-E` run names the files as every clang pass of the unit does
(`ARCHITECTURE_DUMPER_MACROS.md#file-macro`), and a line marker's name is read back as the
converter reads clang's names (`clang_name`). Its fold trees are taken into the unit's by the order the two walks meet
the program files' static-storage variables, where both meet as many and every node pair agrees in
kind, operator and operand count: one token stream gives one tree (`join_refolds`); a disagreement
leaves the unit's folds as they were.

A NaN or infinite fold is written as das compiles it, with clang's bits: an infinity is the crt
module's `HUGE_VAL`, a NaN `reinterpret` of its bits (the emitter's `non_finite`); `0.0 / 0.0`
folds to the positive quiet NaN where the hardware's division gives the negative one. A node whose
value is a NaN is written as clang's fold even where das's own evaluation gives the same bits: das
compiles `NaN * -1.0` as a negation, which flips the sign clang's fold keeps. The C-IR literal of a
NaN is `nan(0xp)` of its payload, read back by strtod, and of a signaling one, its quiet bit clear,
`nans(0xp)` (`signaling_nan_bits`: strtod reads every NaN quiet); a `float` NaN is narrowed to its
bits by hand, as the hardware's narrowing would quiet it.

### A function's constant floating values are clang's folds where its -O0 build folds them {#local-folds}

Clang's -O0 build decides constrained floating point for a function as a whole: it is constrained
where any block of it (its body included, under a file-scope pragma) holds `fpoptions` (clang's
JSON dump writes them on the compound statement a pragma opens) of `FENV_ACCESS ON`, rounding
math, a `FENV_ROUND` other than to nearest, or an exception mode other than `ignore`
(`SpecifiedExceptionMode`: `#pragma clang fp exceptions(strict)`, `float_control(except, on)`),
code before and after that block and an inner `FE_TONEAREST` block alike (`fn_constrained`).
Outside a constrained function the build folds every floating operation of constant operands, in
the default mode; a constant operand is built of literals, `sizeof`, conversions, negations, the
four operations and direct reads of a `const` scalar local that takes its fold (below: `const
double z = 0.0; double zz = z / z;` folds), never a `volatile` one, a read through a pointer or a
non-constant variable. das computes the same value, but for an invalid operation of operands that are
no NaN (`0.0 / 0.0`, `inf - inf`, `0 * inf`, in a local, an argument, a return value, a compound
literal, an arm of `?:`), which clang folds to the positive quiet NaN and the hardware computes as
the negative one, and for an operation of a NaN operand, which clang folds to that operand (the
left one first, sign and payload kept) and das's own folding may negate (`(0.0 / 0.0) * -1.0`). The
dump writes such a node as clang's NaN literal (`invalid_operation_fold`): a direct read das computes
alike keeps its spelling and holds the fold for the nodes enclosing it, within its statement
(`read_fold`); a node with a non-constant operand, or a call (`sqrt(-1.0)`), computes at run time
on both sides.

In any function two kinds of automatic variable take clang's evaluator's fold of an initializer
without a side effect as clang's evaluator meets one (`evaluated_effect`), in the rounding mode of
the initializer's block: a call it does not fold, an assignment, `++`, `--`, a statement
expression, or a discarded operand it does not fold (`(g, 1.0 / 3.0)` with `g` a variable, where
`(0, 1.0 / 3.0)` folds). An operand clang does not evaluate holds none, whatever it spells: a
`sizeof` or `_Alignof` operand, the arm of `?:` its folded condition does not take, the right
operand of `&&` or `||` its folded left one decides; `1 ? 1.0 / 3.0 : f()` folds. A `const` non-volatile scalar holds its initializer's
run-time value in its storage, and each direct read of it (an lvalue-to-rvalue conversion of a
reference to it: no address, no read through a pointer) is the fold: under `FE_UPWARD`, `const
double c = 1.0 / 3.0` reads `0x1.5555555555556p-2` and `*&c` `0x1.5555555555555p-2`, in any later
block, inside another const's initializer too; so does a `const` scalar initialized by a scalar
compound literal, `(const double){1.0 / 3.0}`, whose root folds. An array or record initialized by
a list, or by a compound literal's list, whose every item is a constant is copied from a constant,
so its memory holds the fold, read directly or through a pointer (`struct S s = (struct S){1.0 /
3.0}` reads `0x1.5555555555556p-2` under `FE_UPWARD`). An item is a constant where clang folds it
or it is a list or compound literal of constants, a designation of one (`[999] = 2.0 / 3.0`, `.in.y
= ...`; the subobjects no item names are zero), a string literal, the address of a function or of
a static-storage variable, or a conversion of a value of no arithmetic type to one of those (an
array's or a function's decay, a null pointer); the floating items of a record beside a string or
address member take the fold, the address of a local leaves the whole aggregate to run time
(`constant_item`). A compound literal that is no variable's whole initializer (assigned later,
passed, addressed, read by member) and a non-`const` scalar from one compute at run time. So the
libclang pass records the fold tree of each such initializer by the variable's instance
(`register_local_folds`, counting every automatic variable with an initializer at its key, as the
dump does) where its root, or every item of an aggregate's list, folds. The dump writes a scalar's initializer as spelled and the fold at its direct reads where das
computes the initializer to another value, or, in a unit spelling `FENV_ROUND`, reads no value of it,
whatever the scalar's type: floating, integer or enum, an enum's fold its `int` literal converted to the
enum (`note_read_fold`, `read_fold`, `fold_literal`); it joins an aggregate's tree as [a static
initializer's](#static-folds) (`dump_local_initializer`), and dumps it as spelled where a node needing
a fold has none. Under `FENV_ACCESS ON` the evaluator folds no inexact operation and does fold an
invalid one, as the build does: such a variable needs no parse with the pragma blanked, which [the
refold](#static-folds) does for statics alone. An initializer holding a `long double` node, or a
`sizeof` or `_Alignof` of one, folds as its `double` twin does, both whether and to what, the
libclang pass laying the type out as `double` ([the frontend flags](ARCHITECTURE_DUMPER_MACROS.md#predefined)):
`const long double c = 1.0L / 3.0L` reads `0x1.5555555555556p-2` under `FE_UPWARD`, and
`9007199254740992.0L + 1.0L` is computed under `FENV_ACCESS ON`.

A call of `__builtin_copysign`, `f`, `l` or a quiet comparison (`__builtin_isgreater` to
`__builtin_isunordered`) clang's evaluator folds, which the -O0 build stores as a constant in any
function, constrained or not, is the literal of that fold (`register_fp_call_fold`, `fp_call_fold`):
the NaN sign clang's `APFloat` gives, the `FENV_ROUND` direction, under `FENV_ACCESS ON` no inexact
operation; over a `long double` operand it is the `double` twin's fold, the libclang pass laying
the type out as `double`. One whose dumped operands are not the constants `constant_operand` reads
is refused.

### A condition clang's -O0 build folds in a directed rounding is its fold {#condition-folds}

In a block whose `#pragma STDC FENV_ROUND` sets a directed rounding (`FE_UPWARD`, `FE_DOWNWARD`,
`FE_TOWARDZERO`, `FE_TONEARESTFROMZERO`; `FE_DYNAMIC` and `FE_TONEAREST` round to nearest, and
under `FENV_ACCESS ON` it folds none) clang's -O0 code generation asks its evaluator for an
integer value at fixed places of a function's code and emits only the path that value takes, the
value computed in the pragma's direction, where the converted program computes to nearest. The
dump writes such a value at these places: the whole condition of an `if`, unless the arm it drops
holds a label, a `case` or `default` label included; the condition of a `?:` computed as a value;
the left operand of `&&` and `||` computed as a value, inside a `while`, `do` or `for` condition
too; and in a branch - an `if` condition that does not fold whole, an operand of a `&&`, `||` or
`!` in one, a `?:`'s condition - the left operand of `&&` or `||` folding to the operator's
identity (1 for `&&`, 0 for `||`). A whole `while`, `do` or `for` condition, a `!` computed as a
value and a right operand of `&&` or `||` computed as a value compute at run time natively too.
A value is one where the node holds a floating operation (a floating
node but a lone literal, or a conversion of a floating operand), clang's evaluator gives it an
integer (`clang_Cursor_Evaluate`; a floating or pointer node it gives none), it has no side effect the evaluator meets (`evaluated_effect`),
and none of its operations is one C leaves undefined and the evaluator gives a value, which code
generation computes at run time (`defined_operations`). The clang-c API reports no such note
(`clang_Cursor_Evaluate` gives the wrapped value), so the guard is the list of C11 6.5's integer
operations whose result a constant operand makes undefined and the evaluator notes: a signed `+`,
`-` or `*` past its type, a signed unary `-` of the type's minimum, `/` and `%` of the minimum by
-1, a shift by a count below zero or past the left operand's width, a signed `<<` of a negative
value or one shifting a set bit past the sign bit (`undefined_shift`), and a conversion of a
floating value to an integer type it does not fit (`defined_conversion`, C11 6.3.1.4): a NaN, an
infinity, or a value whose truncation toward zero lies outside the type - for N value bits the
operand must lie in the open interval (-2^(N-1) - 1, 2^(N-1)) for a signed type and (-1, 2^N) for
an unsigned one, an enum by its underlying type; the truncation compares with the powers of two
exactly in double, which holds every float and 64-bit long double value. A conversion to `_Bool`
is no truncation: any value converts, a nonzero one or a NaN to 1. Clang folds exactly these
conversions at -O0, in every rounding direction, for float and double operands alike. A division
by zero gets no value from the evaluator, an increment or an assignment is a side effect, a
narrowing integer conversion and a negative `>>` are defined by the implementation, and a pointer
past its object or a NaN arithmetic result (`0.0 / 0.0`, `inf - inf`) leaves the fold to the
evaluator, which gives such a node no value, as natively; a NaN converted to an integer type gets
one and needs the guard. An operand of `sizeof`, `_Alignof` or
`_Generic`, an initializer list and a GNU `x ?: y`, whose common operand libclang's tree holds three
times, hold no such value.

Clang's evaluator reads a `const` object's initializer only once the parser has met it, and code
generation runs a function where clang generates it: a function of external linkage (`extern
inline` included) or with a `used` attribute at its definition, every other function at the unit's
end. So in a function generated at its definition a node reading a file-scope variable whose definition with an initializer the walk
has not met yet (`reads_later_definition`; a tentative definition's is the later one with `= ...`, a
block-scope `extern` reads the file-scope definition) computes at run time natively, to nearest,
and holds no value; libclang's evaluator, which sees the whole unit, would give one. The libclang
pass knows the linkage; libclang exposes `used` only as an `UnexposedAttr`, so a full expression
of a function of internal linkage with such a read keeps two trees, one for each place clang
generates it, and the dump takes the eager one where the function's node holds a `UsedAttr` -
any spelling, inherited from an earlier declaration too; one on a later redeclaration only is not
the definition's (`register_full_expression`, `join_full_expression`).

The libclang pass, in a unit whose main file or an included program file spells `FENV_ROUND`,
decides these values on the cursor tree of each full expression of a function
definition - an expression of a statement or an automatic variable's initializer; a `case` label,
a `static`'s initializer and a type's expressions are no full expression - and records the tree by
the function, the expression's first token and its index among the function's full expressions
there (`register_condition_folds`). The dump walks a function's body the same way before dumping
it, joins each full expression to its tree by position as [the join](#fold-join) does, and where
the block's `fpoptions` hold a directed `ConstRoundingMode` and no `AllowFEnvAccess` it writes each
value as the decimal literal of its node's type, both arms of the `if` or `?:` kept
(`join_condition_folds`, `condition_fold`). The dump's initializer list is the semantic form,
libclang's the syntactic one: each syntactic item - a designation's value - pairs with the
semantic entry whose first token it shares, past implicit values, a filler and the implicit list
of an elided brace, items one macro spells pairing in order (`note_list_items`,
`dump_list_items`). Two shapes pair with none and compute at run time, to nearest: designated items
that share a first token out of order (one macro spelling them), and an item a designator path of
more than one level names (`.s.b = ...`, `[1].s.a = ...`), its value under the implicit list the
path creates. A value whose node the trees part over elsewhere fails closed.

### An integer static initializer is clang's fold where das computes another value {#integer-folds}

Clang folds an integer expression of a static initializer with its own evaluator, which defines
what C leaves undefined: a shift count past the width shifts by the width less one (`1 << 40` is
`INT_MIN`, `1u << 32` is 2147483648, `1 >> 40` is 0), a negative count shifts the other way by its
magnitude (`1 << -1` is 0), and `INT_MIN / -1` is `INT_MIN`. das shifts as the hardware does, the
count masked to the width (`1 << 40` is 256), and refuses the division; every other integer
operation (wrapping `+ - *`, `/` and `%` toward zero, conversions modulo the width) is computed
alike on both sides (`docs/lowering-examples.md`, "Semantics that match with NO shim").

So the libclang pass records clang's fold of every integer expression of a static-storage
initializer too, joined as the floating ones are, and the dump evaluates each integer node as das
will compute it (`default_integer_binary` and the integer arms of `default_value`: literals,
`sizeof`, `- + ~ !`, the binary operators, `&& ||`, an integer `?:`, conversions between integer
types). For a node whose operands are integers (`computes_in_integers`) the fold is written as a
literal where the evaluation differs, and where it reads no value for an arithmetic node (`un`,
`bin`, `cast`, `cond`: a shift count out of range, a division by zero or of a signed type's least
value by -1). Where libclang gives such a node no fold, its evaluator answering a
`__builtin_constant_p` below it only in the static's constant context, the dump computes the
shift or division over its known operands as clang's evaluator does (`evaluated_alone`: a count
past the width is the width less one, a negative count shifts the other way, the least value by
-1 is itself); a node of any other kind (an enumerator, `offsetof`, a reference to a constant)
holds the value clang gives it on both sides, so it keeps its spelling and lends that value to
the nodes enclosing it (`held_value`). A node with a floating or pointer operand keeps the rule
above. An initializer das computes as clang folds it keeps every expression as
spelled (`sizeof(int) * 2`, `E3 | 4`, `1 << 31`, `INT_MAX + 1`). Run-time shifts are not folds:
the -O0 build shifts as the hardware does, as das does; an automatic `int x = 1 << 40` is
`poison` in clang's IR and has no value to match.

### The fold table joins by tree position {#fold-join}

A fold is joined to the dump's node by instance and tree position, never by location text alone:
one macro expansion gives many nodes one location (each `X(n)` of an X-macro list, the body `4 * n`
and its operand `4`), so a location key hands a node another node's fold. Every table that joins
libclang to the dump starts from such an instance key.

The variable's instance pairs the initializer's root with the dump's. From there `pair_folds` walks
the two trees in lockstep: a node is paired with the cursor at its place where both have one kind
(the kinds libclang exposes as `UnexposedExpr`, `__builtin_choose_expr` among them, counted as
that), one operator and one count of expression operands (a `sizeof` or `_Alignof` shaped without its
operand: libclang exposes a type operand's expressions, `sizeof(char[n])`'s `n`, the dump does not;
a cast or a compound literal counts its last expression alone, the type's own, `__typeof__(e)`'s `e`
or an array bound, coming before it); an implicit conversion or `ConstantExpr`
only one tree holds is passed over.

An initializer list is paired leaf by leaf. Clang's semantic form of a list (the dump's) holds one
entry per subobject, with elided braces restored, designators resolved, a range's value at each of
its elements and a later item over an earlier one, and its leaves are the very expressions of the
syntactic form (libclang's), converted to the subobject's type; designations, ranges and elided
braces exist only in the syntactic form, where libclang spells `[i ... j]` and `[i][j]` alike. So a
semantic leaf is paired with the syntactic leaf of its shape, its type and the places of its nodes'
first tokens (`pair_list_items`: each `X(n)` of an X-macro list has one first token, but its
argument's tokens are spelled apart). Leaves alike in all three are one token sequence up to the
tokens no node begins at, type names: where their folds differ, the nodes' types and the values of
their traits tell them apart (`sizeof(char[n])`; `_Alignof`; GNU `__alignof__`,
`__builtin_types_compatible_p` and `__builtin_classify_type` by clang's value of their instance); a
trait over a type is shaped and placed without its operand on both sides. Leaves alike in those too
hold the same folds, and any of them gives the item its folds. A list under a leaf (a compound
literal's) that designates one subobject twice keeps the later initializer (C99 6.7.8p19) and its
semantic form drops the earlier, whose tokens only the syntactic leaf holds: a semantic leaf no
syntactic leaf has the key of takes the leaves of its shape that hold all its places, and the list's
own items pair by their keys, the overridden one with none. A node where the trees part, and
everything under it, is paired with none.

A node paired with no fold keeps its spelling where it needs none: das computes it as clang folds
it. Where it may need one (an integer operation whose operands das computes and which itself it
does not: a shift count out of range, a division by zero or of the least value by -1; a floating
operation in a unit spelling `FENV_ROUND`, or of a NaN value; a conversion of a floating operand
outside its integer type), the nearest paired node enclosing
it is written as clang's fold of that whole node (`static_fold`'s pending count); with none, the
initializer fails closed at its variable.

### Twins in a designated list pair by their places in the object {#designated-places}

Clang's dump writes an initializer list's semantic form, its items in the object's order; libclang
walks the syntactic form, in the source's. Where a list holds a designation the two differ, so the
instances one macro expansion spells there (`ARCHITECTURE_DUMPER_TAGS.md`, instances) are ordered
by place, never by source: the pass gives each item of the outermost list holding a designation,
nested lists and compound literals in it included, its place - one position per level of the
object down to the subobject the item initializes - as C99 6.7.8p17-20 place it
(`walk_designated_list`). A designation sets the levels its designators name: a member reference
its position among the record's members (a named field or an anonymous member, whose implicit
reference libclang spells with no name; an unnamed bit-field takes none), an index expression
clang's fold of it, two index expressions a GNU range (its first position the place, its last the
one the next item follows) where the element is no array, or the text from the first to the
second spells the `...`, or, the two spelled apart, the first designator's own text does (a macro
body `[a ... b]`). An item without one takes the subobject after the previous one, a level past
its last handing on to the level above, the members of a union sharing one place; an expression
of no aggregate type for an aggregate subobject goes down to its first scalar, braces elided, as a
string literal for a character array does not. The GNU `member: value` form is a designation too.
Places compare as text, each position in 20 digits. A cursor of an item a later item overrides
(its place or one enclosing it, a range's places each) takes no instance, as the dump holds the
later item only. A range's node, and the nodes of a range's braced list, are one node at every
place the range spans, which the dump's tree meets first at the first such place no later item
overrides: the cursor takes that place (`surviving_place`), found over the ranges whose node holds
it, its own and its enclosing braced items', trying each range's first position and the positions
one past what a later item covers, so the cost follows the items as written, never a range's
length. A list with an item whose place this does not give - an excess item, after which clang
drops the items, an item inside an earlier expression of aggregate type, a range over rows whose
spelling decides nothing - fails closed at a key it holds two cursors of, before the counts are
compared, which fail closed too where the walks count a key apart.
