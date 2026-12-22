# frontend Architecture - constants

Companion to `ARCHITECTURE.md` in this folder: `c_consts.das`, the constant forms of Dumper C's
C-IR builder beside the integer folder `c_fold` (`ARCHITECTURE_EXPRS.md` section 41), sections
73 to 77. Each form is written as Dumper A writes it: Dumper A reads clang's evaluated value
where clang's JSON holds none (`converter/dumper_a.das`'s `register_trait_value`,
`register_constant_p`, `register_offsetof`), so each rule here states what clang's evaluator
gives. Where the builder cannot be certain of clang's answer it refuses; it never guesses a
value. `tests/test_c_consts.das` holds each form and refusal.

## 73. The forms {#c-consts-forms}

`c_constant_expr` types the nodes `c_expr` hands it through `CTypes.constant_expr`:

- `__builtin_offsetof(T, m)` is Dumper A's `offsetof` node: typed `size_t`, `of_t` the record `T`
  names unqualified (a typedef resolved), `field` the index of its direct member `m`. The byte
  offset from the record's layout rides in `trait_v` for `c_fold` (an array size, a `case`) and is
  cleared when `c_exprs_use` interns the node, since Dumper A's node holds none. A member path
  (`a.b`, `a[i]`, a member an anonymous member holds) is the `size_t` `int_lit` of clang's offset,
  as Dumper A writes it: each member's offset from its record's layout, each index an integer
  folded as clang's evaluator folds the whole `offsetof` (Dumper A's `clang_Cursor_Evaluate`): a
  `const` integer object with a constant initializer read as its value, a comma whose left operand
  folds too, sign-extended from its own type's width (a `_Bool` 1 bit wide), as clang's evaluator
  reads it (`getSExtValue`), times its element's size; an index the evaluator does not fold (a
  run-time read, a `volatile` one, an `extern` the unit never defines) is refused, as Dumper A
  refuses it. Two indices Dumper A folds are refused with their queue row named: a comma whose left
  operand does not fold (queue row 298), and a read of a `const` object whose initializer reads
  another `const` or whose definition follows the use (queue row 300). A type other than a complete struct or union and a record
  defined only after the use (as `sizeof` reads it, `c_defined_later`) are invalid C in the
  builder's words. A member the record lacks, first or deeper, is clang's `no member named` error,
  an unnamed record spelled `struct (unnamed at <file>:<line>:<col>)` from its record declaration's
  place; a bit-field, direct or along a path, a member of other than a record and an index of other
  than an array are clang's errors in its words too. Where `__builtin_offsetof` is written, the place is clang's (the
  builtin, the member's name, the `]`); through the `offsetof` macro it is the macro's use, as a
  macro argument's tokens stand at the macro's name, which is the place Dumper A's libclang gives.
  A type such an error prints is the typedef-resolved one: clang's `'I' (aka 'int')` for a typedef
  is not written.
- `__builtin_types_compatible_p(T, U)` is the `int` literal of clang's answer: the two types
  compatible once their own qualifiers are dropped (`c_composite`), an array's element's at every
  level too, as clang drops them for GCC (`getUnqualifiedArrayType`): `const int[3]` and `int[3]`
  are compatible, while a pointer to a qualified array keeps its element's. The operands add pool types only, as Dumper A dumps neither. A function type with no
  parameter anywhere in either type is refused: the pool keeps `()` and `(void)` as one type.
- GNU `typeof (e)` is the type of `e` with no conversion and its qualifiers kept
  (`c_expr_type`, through `CTypes.expr_type`); `typeof` of a bit-field is invalid C.
- `__builtin_constant_p` (section 75); `_Alignof` and `__alignof__` (section 74).

## 74. Alignments {#c-consts-alignof}

Both are Dumper A's `alignof_v`: typed `size_t`, the value in `trait_v`, `of_t` the operand type,
an operand expression's types interned after the node's as `sizeof_v`'s are. `_Alignof` is the
type's alignment as Dumper A computes it from the C-IR type (`c_type_align`). GNU `__alignof__`
is clang's preferred alignment, which is that same value on both dialects. `long double` is the
C-IR's 64-bit `double`, aligned to 8 under both spellings, as the `-mlong-double-64` build has it;
a record holding one has its layout's alignment, its `double` twin's (`ARCHITECTURE_RECORDS.md`
section 63).

clang gives an expression that names a declaration the declaration's own alignment, which an
`aligned` attribute or `_Alignas` raises and a packed record lowers; the pool's types hold
neither. So a member operand is refused, and when the unit spells `aligned` or `_Alignas`
anywhere, so is any other expression operand and a type name whose specifiers name a typedef or
a `typeof`. A function designator under `__alignof__` is the largest `aligned(N)` its file-scope
declarations before the use spell, refused when none does, when a declaration spells an
`aligned` its specifier and attribute lists do not show, and when the definition holding the use
spells `aligned` before it, where a block's redeclaration can raise clang's answer; under `_Alignof` it is refused (Dumper
A gives a function no alignment). A type without an alignment - an array of unknown size, an
incomplete record - is refused; `void` and a function type are clang's GNU values.

## 75. `__builtin_constant_p` {#c-consts-constant-p}

Dumper A writes clang's answer as an `int` literal and never dumps the argument. The pinned
clang's `-O0` answer is its evaluator's fold of the call: 1 when the argument, converted to a
value (an array and a function decay), is an integer, floating or pointer value the evaluator
folds - a null or integer-cast pointer and a pointer to a string literal's first character
included, `&"abc"[0]` too - and 0 otherwise, an aggregate always. Where the evaluator gives no answer and the
argument holds a comma operator or another such call, the answer is the code generator's, which
Dumper A refuses; the builder refuses any argument holding a comma, another such call, a
compound literal or a statement expression. A declaration of `__builtin_constant_p` as a function
or a file-scope object is invalid C, as clang rejects it; a parameter or a block's object of that
name binds it, and a call through it is an ordinary call.

The builder's verdict on the argument walks it as clang's evaluator does. It folds literals,
enumerators, `sizeof`, `_Alignof` and `offsetof`, the arithmetic and bitwise operators, a signed
overflow, a shift past the width and a NaN included, and the casts between arithmetic types. It
follows `&&`, `||` and `?:` past a deciding left operand. It finds no value in a read of a
variable that is not const, a call, an assignment or an increment, an integer division by zero,
or the address of an object or a function (the evaluator holds an address, not a constant
value). A read of a const object (whose initializer clang may fold), a dereference, a builtin's
call and an address used as anything but a pointer or a pointer-wide integer have answers the
builder cannot give: refused. `compare/types/fixtures/constants.c`
holds the pinned clang's answers.

## 76. Static initializers {#c-consts-statics}

A file-scope object's and a block's `static` object's initializer must be a constant (C11 6.7.9p4),
else clang rejects the unit. `c_static_initializer` walks each item of the initializer with the
evaluator of section 75 and takes an arithmetic constant, a string literal, a null or integer-cast
pointer, and an address constant: the address of an object of static storage or a function, a
member of one, an element at a constant index, a pointer step from one, a string literal stepped,
a file-scope compound literal whose items are constants (a block's is automatic), and an address
as an integer of the pointer's width. A read of a variable, a call, an effect, an integer division
by zero and the address of a parameter, an automatic object (`CId.automatic`) or a thread-local
one (`CId.thread_local`), a comma over one of those, and the difference of two objects' addresses
are invalid C, each told by the reference's own identifier (`CTypes.no_address_refs`), since a
parameter can spell a file static's C-IR name. Clang's error names the part its walk stops at: a
list's first failing item, a file-scope compound literal's (under `&` too), through parentheses and
a conversion that keeps the type (a read, a null pointer, a cast to the same type); a conversion
that changes the type is the part named, placed at the first token of the expression it converts
(`CTypes.expr_starts`, an enclosing parenthesis included); another part's place is the token
`CTypes.expr_toks` holds for its node (an operator's, a member name's, else the expression's first).
What the builder cannot decide - a const object's value, an address narrowed - is refused.
Inside a static initializer a compound literal's array size folds as GNU folds it
(`CSizeSite.COMPOUND_LITERAL`; clang's compound-literal error at its `(` where it does not fold), a
cast's type name stands where a variable-length array may (clang takes a cast to a variably modified
type unfolded, which the builder refuses: spec: docs/very-detailed-plan.md:33), and a `sizeof` of a
variable-length type is clang's constant-initializer error at the item.

## 77. A `case` value {#c-consts-case}

A `case` label's value is clang's (`c_fold` - through every cast and in the label's own width, so a
narrowing cast, an overflow of a narrower type and unsigned 64-bit arithmetic fold as clang folds
them), held as Dumper A writes it: in the switch's promoted controlling type, but under an unsigned
one a signed label keeps its own value where that type's width holds the held value as that signed
value (`case -1:` and `case -2L:` under `unsigned` are -1 and -2, `case -5000000000LL:` is
3589934592), so both dumpers give one C-IR of a label. Two labels are duplicates when their values
converted to the switch's promoted controlling type are equal, as clang compares them (`case 0` and
`case 4294967296L` under an `int`), which is invalid C. A GNU range `case lo ... hi` keeps
both ends converted to that type (`case_range`), compared unsigned under a 64-bit unsigned switch;
an empty range labels nothing. A value two labels share is invalid C, placed as clang places it
(`case_taken`): at the later of two values, at the range of a value and a range, at the
higher-starting of two ranges, each at the label's first value. A `case` outside a switch is
invalid C.

## 109. A loop hint's count {#c-consts-loop-hints}

A loop hint's count the parser read as an expression is checked where the builder lowers the loop
after it, in the scope the hint stands in (`c_loop_hint_values`), as `Sema::CheckLoopHintExpr` checks
it: a count of no integer type, or of `_Bool` or a character type, is "invalid argument of type
'<T>'; expected an integer type"; one `c_fold` gives no value is "expression is not an integer
constant expression" where clang's `CheckICE` (`ice_kind`) finds none: a variable, a call other than a
builtin's that folds, an assignment, a cast other than an integer one or a floating constant's that fits,
or an operand clang evaluates that holds a comma, a division by zero or `INT_MIN / -1`; such an operand
left unevaluated by `?:`, `&&` or `||` is taken, a variable there is not. A `sizeof` of an array of
variable length is no integer constant expression either: while a count is typed, an array size no
integer constant expression gives an array of `C_VARIABLE_COUNT` elements, whose `sizeof` has
no value and whose alignment is its element's. The error stands where clang's evaluator stops
(`evaluation_stop`): at the `getExprLoc` of a part it cannot evaluate in its order of evaluation - a
variable other than a static const one or an array, a call, an assignment, a variable-length
`sizeof`, `__builtin_expect`'s first argument, a cast of an address to an integer narrower than the
address, the left operand of `&&` or `||` - else at the count's first token, where a part it rejects
with a note of its own (a division by zero, a difference of pointers into two objects,
`pointer_base`) also leaves it. A count `CheckICE` takes has `c_fold`'s value, which every such count has; a negative one, or
0 where the hint takes no 0, is "invalid value '<v>'; must be positive", and one past 31 bits "value
'<v>' is too large", an unsigned one printed unsigned. The type and value errors stand where clang's
`getExprLoc` puts the count: a binary operator's operator, else its first token. A `#pragma unroll`
or `unroll_and_jam` count of 0 or 1 is a `disable`, as a literal one is. The counts are checked before
the loop is built and the hints' options, as the parser checks them (`c_loop_hint_conflict`), once it
is built, as clang checks a count at its hint and the options after the loop. Each error is clang's
text at clang's place (`c_clang_error`).

## 118. Shifts past the width {#c-consts-wide-shifts}

A shift whose count is below 0 or past its promoted left operand's width less one folds in clang's
evaluator to a value (`ARCHITECTURE_EXPRS.md#c-exprs-constants`), and clang's code generation writes that value where it
writes a constant: a static object's initializer, an automatic `const` scalar's, an automatic
array's or record's whose items all fold (`c_fold_constants`; `__builtin_expect` folds to its first
argument in an automatic one, as in an evaluated constant). das's run-time shift masks the count
to the width instead, so `fold_item` hands each such shift on as its folded value's literal of the
shift's type (`wide_shifts_folded`), under casts, operators and an address's index alike; the rest
of the item stays as written. An enumerator, a case label and an array size take the folded value
already. An automatic shift computed at run time stays as written: clang's code there has no
defined value.

## 122. Pointer values in a folded size {#c-consts-pointer-values}

Where an array size is folded as GNU's extension folds it (`CTypes.folds_consts`), clang's evaluator
reads a pointer as a value: one with no object, or a base object and a byte offset into it (`CPointerValue`). The
bases are an object of static storage, a function and a string literal; an automatic or thread-local
object's address is no value, but in a condition (`c_condition_value`) it is one, as clang's
evaluator folds it in the function's own frame. A `const` pointer's initializer, and a pointer
item of a `const` aggregate, are recorded as such values (`c_const_init`) with no automatic or
thread-local object's address among them, so a read of one gives its value, and an item its
initializer leaves out is null. A non-`const` or `volatile` pointer, or one with no
initializer, is no value, and the size stays clang's error.

A pointer with no object is null or an integer converted to a pointer (`(struct S *)16`); its offset
is that integer, and a member (`->`, `.`), an index or arithmetic moves it by the record's layout or
the pointee's size as for an object, so `(long)&((struct S *)0)->y` is `y`'s offset; a dereference
of it (`*`, `&(*(struct S *)0).y`) folds nothing.

A value is used where clang's evaluator uses it: as a truth value (`!`, `&&`, `||`, a `?:`
condition, a conversion to `_Bool`) it is true when it has an object or a nonzero offset; converted
to an integer a pointer with no object folds to its offset held in the integer type, and an address
is clang's error. Pointer arithmetic moves the offset by the pointee's size, 1 byte for a function
or `void` as GNU sizes both (`step_size`), so `(char *)(f + 1)` is `(char *)f + 1` while an array of
function pointers steps by the pointer's 8. A value also holds the subobject its arithmetic steps
in, as clang's designator does: the object for an object's address, the member for a member's, the
array for an array's decay, a non-array object counted as an array of one element. A step out of
that subobject (one past its end is still in it), a member or an array entered from one past its end
(`(sa[0] + 1)->x`), and a cast between pointers that changes more than qualifiers (`BitCast`:
through `char *` or `void *`, from a record to its member's type, from an array to its element's)
make it a value the evaluator reads nothing through; a cast of qualifiers only keeps it. `==` and
`!=` compare two pointers into one object, or two with no object, by offset, and two distinct
objects - or an object and null - as unequal unless one pointer is one past its object's end, which
a function's address never is; an object's address and a pointer with no object at a nonzero offset
do not fold. `-` folds within one object, or between two with no object, and a difference of no
whole elements truncates toward zero (`(int *)10 - (int *)8` is 0). `<`, `<=`, `>`, `>=` fold
between two with no object, and within one object while both offsets lie in it or one past its end,
a function's only at offset 0 (`order_extent`), whatever subobject they step in (`a + 3 > a` of
`int a[2]` does not fold, `m[0] + 3 > m[0]` of `int m[2][2]` does). A read through a value - `*p`,
`p[i]`, `p->m` - folds only through a value the evaluator reads through and at an item inside the
subobject it steps in (`*(m[0] + 2)` and `*(m[1] - 1 + 1)` of `double m[2][2]` do not fold,
`*(m[0] + 2 - 1)` does). It walks the base
object's type down to the scalar item the offset names and reads it as a `const` object's member or
element is read: a string literal's byte, a `const` scalar, an item of a `const` aggregate, a
union's initialized member only; any other read does not fold.

These rules - the subobject, the reinterpreting cast, the order's bounds, the read - hold wherever
the builder folds a pointer value: in a condition, over an object of static, automatic or
thread-local storage, and in an array size and every other site `folds_consts` folds, over an
object of static storage, a function and a string literal. There a read or an order they do not
fold leaves the size clang's error, as clang refuses it: `int a[*(gcm[0] + 2)];` and
`int a[(garr + 3 > garr) + 1];` at file scope are "variable length array declaration not allowed
at file scope" (`tests/test_c_types.das`).

## 148. Conditions clang's code generation folds {#c-consts-condition-folds}

Under a directed rounding (`c_round_mode`: `FE_UPWARD`, `FE_DOWNWARD`, `FE_TOWARDZERO`,
`FE_TONEARESTFROMZERO`; `FE_DYNAMIC` is nearest) clang's -O0 code generation asks its evaluator for
an integer value at five places and emits only the path that value takes: the whole condition of an
`if`, unless the arm it drops holds a label, or a `case` or `default` label outside a `switch` in
that arm (`holds_label`); the whole controlling expression of a `switch` whose body it cuts to the
reached statements (`switch_cut`); the condition of a `?:`
computed as a value, an `assert`'s too; the left operand of every `&&` and `||` computed as a value;
and in a branch - an `if`'s condition that does not fold whole, an operand of a `&&`, `||` or `!` or
a `?:` in one, and a `?:` value's condition unless both its arms are constants the evaluator
evaluates - the left operand of `&&` or `||` folding to the operator's identity (1 for `&&`, 0 for
`||`), else the right one doing so. Such an arm (`evaluated`) is an arithmetic constant whose
operations make no NaN, or a pointer constant: an address of an object of static storage or of a
function, a string literal, a null or integer pointer. The evaluator (`c_condition_value`) folds an
integer expression without a side effect, reading `const` objects, pointers' truth and commas as it
does for an array size, in the direction in force at the expression. A read gives a `const`
scalar's fold, a string literal's byte, or a scalar item of a `const` array or record - by `.` and
constant indexes, or through a pointer into an object of static, automatic or thread storage that section 122 reads through - as
its initializer folded in the direction in force there; an automatic aggregate whose initializer holds an item the
evaluator does not fold gives none (`c_fold_const_object`). A volatile read gives none: an item
whose type is volatile-qualified - by its own qualifier or by a member or element it lies in, a
cast to a pointer to volatile, a string literal's byte read so included - or one a pointer reaches
in a volatile member of its object (`aggregate_read`, `item_of`). A floating operation whose
result is a NaN (`0.0 / 0.0`, `inf - inf`, `0 * inf`) stops it, an infinite, overflowing or
underflowing one folds; under `FENV_ACCESS ON` an inexact floating operation stops it, and an
automatic `const` object whose initializer holds one is no constant to it (`c_fold_const_object`).
Every other condition computes at run time, which natively is to nearest: the whole condition of
`while`, `do` and `for`, a `!` and a right operand of `&&` or `||` computed as a value, a floating
condition or operand. The builder writes each such fold of an operand holding a floating operation
as its literal (`c_condition_folded`), in the statement sites of `c_ir.das` and over each expression
of a function's code (`c_fold_conditions`) - never in the shared builders, whose nodes are also case
labels, array sizes and initializers. clang cuts a `switch` body as `CollectStatementsForCase`
does: it scans the body's own `case` labels, those under a nested `switch` aside, last first for
the controlling value and keeps the `switch` at run time on a GNU case range it meets before that
label, or on any range where no label has the value; with no such label and no `default` it drops
the body unless the body holds a label. Else it walks the body to that label: a statement before it
is skipped unless it holds a label, and skipping a declaration gives up; from the label on the
statements are reached, through nested blocks, up to a `break` of this `switch` - one under a loop
or a nested `switch` is theirs - and every statement after it is dropped unless it holds a label; a
reached statement holding such a `break` deeper, as in an `if`, gives up, and so does falling out of
the body, or of a block entered while skipping, past a declaration reached in it. A `case` the walk
reaches only inside a loop or an `if` gives up too. The cut keeps fall-through into later labels
and runs what native code runs, so the builder keeps the `switch` with its folded controlling value
(`finds` holds clang's label, `break` and declaration tests).
