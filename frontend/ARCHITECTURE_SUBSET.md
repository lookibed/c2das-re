# frontend Architecture - the rest of Dumper A's subset

Companion to `ARCHITECTURE.md` in this folder: the forms of Dumper A's subset beside expressions,
records, initializers and constants, sections 91 to 98 and 106. Each is written as Dumper A writes it
(`converter/ARCHITECTURE_DUMPER.md`, sections "Statements" and "Attributes and asm", and
`converter/ARCHITECTURE.md` section 2 for the opaque records); what Dumper A refuses, or where the
builder cannot give clang's answer, is refused at its place.

## 106. Builtin functions {#c-subset-builtins}

A `__builtin_*` name is typed from `BUILTIN_FUNCTIONS` (`c_exprs.das`): a reference is clang's
`<builtin fn type>`, read only as a callee, and its decay is a pointer to the prototype the pinned
clang declares (`c_builtin_spelled` reads the spellings: `size_t` and `uint64` follow the dialect,
a pointee keeps its `const`; a pointer's own `restrict` is dropped, as no slot reads it), so each argument converts to its
parameter's type and a variadic one's extra arguments take the default argument promotions. The
builtins clang checks itself (`__builtin_signbit`, the `add`, `sub` and `mul` overflow builtins)
have the prototype `()`: their arguments are made values and take no other conversion, as clang
leaves them, and clang's own checks stand (`builtin_operands`): `__builtin_signbit` takes one
floating value, an overflow builtin two integers and a pointer to a non-const integer, else the
call is invalid C. `__builtin_choose_expr(c, a, b)` is the operand the folded `c` chooses; the other one
is typed and dropped. A builtin the table lacks stays an unknown identifier.

## 91. `va_list` and `va_arg` {#c-subset-va}

clang's `__builtin_va_list` is one opaque record named `va_list`, one field `words` of `unsigned
long long[N]`: under linux `N` is 3 (24 bytes) and the type is clang's `struct __va_list_tag[1]`,
an array of one record, so a variable of it decays where it is used and a parameter is a pointer
to the record; the table holds the array as the record itself (section 93). Under msvc `N` is 1
(8 bytes) and the type is the record, held whole: a call reads it (`LValueToRValue`). Its field
type enters the table before the record, as Dumper A builds the record from it.

`__builtin_va_start`, `__builtin_va_end` and `__builtin_va_copy` take their lists as linux's
decayed pointer and msvc's record as written (clang's builtins take it by reference there);
`va_start`'s last argument stands as written, no conversion on it. `va_arg(list, T)` is the
spec's `va_arg`: typed `T`, `arg_t` `T`, `list` decayed or read under linux, as written under
msvc. A `va_arg` of another type is refused, so is a builtin's list that is no `va_list` object;
`va_start` outside a function taking `...` or with other than two operands, and a `va_arg` of
`void`, are invalid C. A pointer to a `va_list` and an array of them (linux's array of the array of
one record, msvc's of the record) are refused, as Dumper A refuses their spellings.

## 92. glibc's `jmp_buf` {#c-subset-opaque}

The own `<setjmp.h>`'s `struct __jmp_buf_tag` is laid out from its members as clang lays it out,
so a record holding a `jmp_buf` has clang's size and offsets, and the table writes it as the opaque
record `jmp_buf` of one `int`, 4 bytes (`c_make_opaque`, `opaque_use`); `jmp_buf`, an array of
one, decays as an array does. `sizeof`, an alignment and a member of the record are refused:
Dumper A's 4 bytes are not clang's. Dumper A reads a type by its spelling, so a table entry of a
type holding the record is the record, or a pointer to it when the spelling ends in `*` or holds a
literal `(*)` (`jmp_form`): `jmp_buf` itself the record, a pointer to the record or to `jmp_buf` a
pointer, a function whose parts are plain the record, or a pointer when a part is an unqualified
pointer to a function, and an unqualified pointer to such a function a pointer. Any other shape
(`jmp_buf *x[4]`, `jmp_buf **`, `int (*const)(jmp_buf)`) is refused, and so is a function with a
part that points to `jmp_buf`: clang spells that part `jmp_buf *`, with no record in it, or
`struct __jmp_buf_tag (*)[1]`, with a `(*)`, and the pool keeps no typedef name to tell which.
For the same reason a typedef name over a type holding the record is refused at its declaration
unless the type is an array of one record (`jmp_buf`, `sigjmp_buf`), whose use as a parameter
decays to a pointer clang spells as the record (`c_jmp_typedef_hides`); a use of any other such
name is spelled by the name, without the record. Its definition in the unit
adds no anchor, and the record enters the table where a type names it, its field type first.

## 93. Opaque spellings in the table {#c-subset-spellings}

`c_types_use` asks `opaque_spelling` before it interns a pool type: the `jmp_buf` rule above, and
linux's `va_list` array of one record interned as the record. Every other type is interned by its
own parts. The pool keeps the C types, so conversions and calls follow C; only the table reads as
Dumper A spells.

## 94. The asm barrier

The asm compiler barrier is a statement form: `ARCHITECTURE_STATEMENTS.md`, section "Statements".

## 95. The `mode` attribute {#c-subset-mode}

clang gives a declaration the type its `mode` names, so `c_mode_type` does: an integer or an enum
becomes the integer of the mode's width and its own sign - `QI` and `byte` a `signed char` or
`unsigned char`, `HI` a `short`, `SI` an `int`, `DI` and `word` the dialect's 64-bit `long` or
`long long` - read in the specifiers, a member's specifiers, or after a declarator that is a name
alone. clang ignores a `mode` in a type name, so does the builder. A `mode` in the specifiers of a
pointer, an array or a function declarator is invalid C (`c_mode_on_name`). Another mode (`TI`, a
floating mode), another type (a pointer, a floating type, plain `char`, `_Bool`), a mode after a
derived declarator and one in an enum's own attribute list are refused.

## 96. GNU case ranges {#c-subset-case-range}

`case lo ... hi:` folds both ends as a single label does (`ARCHITECTURE_CONSTS.md` section 77) and
holds them in the switch's promoted controlling type, as clang converts them; it is a `case` with
`hi`, a character range marked when both ends are characters. An empty range, `lo` above `hi`
there, labels nothing and adds no marker; its statement stays. A range with no statement before
the block's `}` has its null statement at its `:`, as a single label does (`label_colon`). A range that meets another case
value of its switch, a single one or another range, compared in the controlling type, is invalid
C (`in_case_range`, `case_less`).

## 97. Library functions and the attribute lists {#c-subset-library}

`LIBRARY_BUILTINS` holds the C library functions clang declares itself, with the prototypes the
pinned clang gives them (its implicit declarations). A declaration of one, not `static` and the
first the unit makes, is merged as clang merges it (`c_library_redeclared`): one with no prototype
compatible with the library's (no `...`, every parameter its own promoted type) takes the library's
prototype as its composite (`extern void exit();` is `void (int)`); any other type has the
library's interned first, as Dumper A reads it before the declaration, and keeps its own; a
prototype with another integer result converts the library's result on each call (`int
strlen(char *)` calls give `IntegralCast` over the library's `size_t`), a reference to it other
than as a callee refused; a prototype with other parameters (data pointers aside) refused. Any
declaration with no prototype lists its composite type's parameters, unnamed.
A block-scope declaration of one with none before it (`extern void abort(void);` in a function) is
refused: clang's previous declaration of it is its own implicit one, and Dumper A, binding to that,
lists no declaration where its rule for a block-scope prototype lists the first.

### Attributes {#c-subset-attributes}

`c_plain_attributes` takes the attributes Dumper A drops (inlining and optimizer hints,
diagnostics, `visibility`, `section`, `gnu_inline`, `noreturn`, `weak` on a name the unit defines,
`may_alias`, `mode`), reads (`aligned`, `packed`) or accepts as a plain call (`musttail`), and those
clang ignores (`noclone`, `noipa`, `optimize`, `externally_visible`, `scalar_storage_order`) and
the calling conventions (`stdcall`, `cdecl`, `fastcall`, `thiscall`, `vectorcall`, `ms_abi`), which
x86-64 ignores or Dumper A strips from a type; any
other, `ms_struct`, `cleanup`, `constructor` and `transparent_union` among them, is refused at
its name. A `weak` name the unit never defines at file scope (`note_weak`, checked at the unit's
end) is refused; so are an asm label and an `aligned` attribute on an object (`object_attributes`),
which Dumper A refuses. A `noreturn` is refused anywhere but on the declaration of a function
(`noreturn_lists`: a function declarator's list, and the specifiers of a declaration declaring
functions alone): clang puts it in the type of every function the declared type holds, a pointer
slot's (`void (*fp)(int) __attribute__((noreturn))`) among them, which the pool does not keep. An attributed null statement (`__attribute__((fallthrough));`) stands at
its `;`.

## 98. Function names {#c-subset-func-name}

`__func__` and `__FUNCTION__` are the string literal of the enclosing function's C name, typed
`const char[N]`. `__PRETTY_FUNCTION__`, whose text is clang's spelling of the signature, and a name
outside a function are refused.
