# frontend Architecture - the rest of Dumper A's subset

Companion to `ARCHITECTURE.md` in this folder: the forms of Dumper A's subset beside expressions,
records, initializers and constants, sections 121-124. Each is written as Dumper A writes it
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

## 122. `va_list` and `va_arg` {#c-subset-va}

clang's `__builtin_va_list` is one opaque record named `va_list` (section 123), one field `words`
of `unsigned long long[N]`: under linux `N` is 3 (24 bytes) and the type is clang's
`struct __va_list_tag[1]`, an array of one record, so a variable of it decays where it is used and
a parameter is a pointer to the record; the table holds the array as the record itself (section
124). Under msvc `N` is 1 (8 bytes) and the type is the record, held whole: a call reads it
(`LValueToRValue`).

`__builtin_va_start`, `__builtin_va_end` and `__builtin_va_copy` take their lists as linux's
decayed pointer and msvc's record as written (clang's builtins take it by reference there);
`va_start`'s last argument stands as written, no conversion on it. `va_arg(list, T)` is the
spec's `va_arg`: typed `T`, `arg_t` `T`, `list` decayed or read under linux, as written under
msvc. A `va_arg` of another type is refused, so is a builtin's list that is no `va_list` object;
`va_start` outside a function taking `...` or with other than two operands, and a `va_arg` of
`void`, are invalid C. A pointer to a `va_list` and an array of them (linux's array of the array of
one record, msvc's of the record) are refused, as Dumper A refuses their spellings.

## 123. Opaque records {#c-subset-opaque}

A record Dumper A holds opaque is written as its `COpaque` entry (`c_make_opaque`): a name, one
field and its type, a size and an alignment. The field's type enters the table before the record,
as Dumper A builds the record from it, and the record is anchored nowhere (`opaque_use`).

## 124. Opaque spellings in the table {#c-subset-spellings}

`c_types_use` asks `opaque_spelling` before it interns a pool type: linux's `va_list` array of one
record is interned as the record. Every other type is interned by its own parts. The pool keeps the
C types, so conversions and calls follow C; only the table reads as Dumper A spells.
