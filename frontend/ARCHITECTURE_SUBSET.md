# frontend Architecture - the rest of Dumper A's subset

Companion to `ARCHITECTURE.md` in this folder: the forms of Dumper A's subset beside expressions,
records, initializers and constants, sections 123-131. Each is written as Dumper A writes it
(`converter/ARCHITECTURE_DUMPER.md`); what Dumper A refuses, or where the builder cannot give
clang's answer, is refused at its place.

## 123. Builtin functions {#c-subset-builtins}

A `__builtin_*` name is typed from `BUILTIN_FUNCTIONS` (`c_exprs.das`): a reference is clang's
`<builtin fn type>`, read only as a callee, and its decay is a pointer to the prototype the pinned
clang declares (`c_builtin_spelled` reads the spellings: `size_t` and `uint64` follow the dialect,
a pointee keeps its `const`; a pointer's own `restrict` is dropped, as no slot reads it), so each
argument converts to its parameter's type and a variadic one's extra arguments take the default
argument promotions. The builtins clang checks itself (`__builtin_signbit`, the classifications
`__builtin_isinf`, `isfinite`, `isnan` and `isnormal`, the `add`, `sub` and `mul` overflow builtins, the quiet comparisons `__builtin_isgreater` to `__builtin_isunordered`)
have the prototype `()`: their arguments are made values and take no other conversion, as clang
leaves them, and clang's own checks stand (`builtin_operands`): `__builtin_signbit` and a classification take one
floating value, a quiet comparison two arithmetic values whose usual arithmetic conversions,
which clang applies to them, give a floating type, an overflow builtin two integers and a pointer
to a non-const integer, else the call is invalid C. `__builtin_choose_expr(c, a, b)` is the operand the
folded `c` chooses; the other one is typed and dropped; a `c` the builder cannot fold is refused,
and other than three operands is invalid C. A builtin the table lacks stays an unknown identifier.

## 124. `va_list` and `va_arg` {#c-subset-va}

clang's `__builtin_va_list` is one opaque record named `va_list` (section 125), one field `words`
of `unsigned long long[N]`: under linux `N` is 3 (24 bytes) and the type is clang's
`struct __va_list_tag[1]`, an array of one record, so a variable of it decays where it is used and
a parameter is a pointer to the record; the table holds the array as the record itself (section
126). Under msvc `N` is 1 (8 bytes) and the type is clang's `char *`, named `__builtin_va_list` in
the pool: every expression on a `char *` takes it, and the table writes it as the record where its
spelling names it (`ARCHITECTURE_TYPES_SUGAR.md` section 134).

`__builtin_va_start`, `__builtin_va_end` and `__builtin_va_copy` take their lists as linux's
decayed pointer and msvc's list as written (clang's builtins take it by reference there, so a
const one is invalid C);
`va_start`'s last argument stands as written, no conversion on it. `va_arg(list, T)` is the
spec's `va_arg`: typed `T`, `arg_t` `T`, `list` decayed or read under linux, as written under
msvc. Under linux a `va_arg` of another type is refused, so is a builtin's list that is no `va_list`
object; under msvc both are invalid C, as are a const list and a `va_arg` list no assignment can
take, each at clang's place (the list, or the `va_arg` for one it cannot assign);
`va_start` outside a function taking `...` or with other than two operands, and a `va_arg` of
`void`, are invalid C. A pointer to a `va_list` and an array of them (linux's array of the array of
one record, msvc's of the named `char *`) are refused, as Dumper A refuses their spellings.

## 125. Opaque records {#c-subset-opaque}

A record Dumper A holds opaque is written as its `COpaque` entry (`c_make_opaque`): a name, one
field and its type, a size and an alignment. The field's type enters the table before the record,
as Dumper A builds the record from it, and the record is anchored nowhere (`opaque_use`). The
`va_list` record carries the `builtin` mark `va_list` (`converter/ARCHITECTURE.md` section 2).

## 126. Opaque spellings in the table {#c-subset-spellings}

`c_types_use` asks `opaque_spelling` before it interns a pool type: glibc's `jmp_buf` (section 127)
and linux's `va_list`, each an array of one record, are interned as the record. Every other type is interned by its own parts. The pool keeps the
C types, so conversions and calls follow C; only the table reads as Dumper A spells.

## 127. glibc's `jmp_buf` {#c-subset-jmp-buf}

The own `<setjmp.h>`'s `struct __jmp_buf_tag` is laid out from its members as clang lays it out,
so a record holding a `jmp_buf` has clang's size and offsets, and the table writes it as the opaque
record `jmp_buf` of one `int`, 4 bytes (section 125): Dumper A reads the spellings
`struct __jmp_buf_tag` and `struct __jmp_buf_tag[1]` as that record. So `jmp_buf`, an array of one
record, and `sigjmp_buf` are the record in the table and decay as arrays do; every other type
holding it (a pointer, an array of other than one, a function, a typedef) is built from its parts
down to the record, as Dumper A reads such a spelling; an array of one record whose element a
typedef name spells is an array of the record (`ARCHITECTURE_TYPES_SUGAR.md` section 133). Its
definition in the unit adds no anchor.
`sizeof` and an alignment of the record or an array of it, and a member of the record, are refused:
Dumper A writes 4 for both where clang has the real record's, and fails the member.

## 128. Function names {#c-subset-func-name}

`__func__`, `__FUNCTION__` and `__PRETTY_FUNCTION__` are clang's predefined arrays, a string
literal typed `const char[N]`: the first two hold the enclosing function's C name, the third its
signature as clang prints it (`pretty_signature`, `ARCHITECTURE_TYPES_SUGAR.md` section 135) - the
result type around the name and the parameter types, each as declared, typedef names as written,
an array parameter adjusted to a pointer, `(void)` for a prototype with none, `()` for no
prototype or an old-style definition, `, ...` for a variadic one. A definition whose tokens before
its body spell `typeof`, a record body or a typedef name section 135 does not print, or whose
signature holds a function type, has its `__PRETTY_FUNCTION__` refused. Outside a function each is the empty
array, as clang has it.

## 129. The `mode` attribute {#c-subset-mode}

clang gives a declaration the type its `mode` names, and Dumper A writes it, so `c_moded` applies
it where a variable, a typedef, a member, a parameter or an old-style parameter is typed: the last
`mode` of the specifiers, the declarator's parentheses and the list past the declarator. An
integer, an enum or `_Bool` becomes the integer of the mode's width - `QI` and `byte` a `char`,
`HI` a `short`, `SI` an `int`, `DI`, `word`, `pointer` and `unwind_word` the dialect's 64-bit
`long` or `long long` - signed for a signed one but plain `char`, as clang chooses; a floating
type becomes `SF`'s `float`, `DF`'s `double` or linux's `XF` `long double`; qualifiers stay. The
reader's lists let the `mode` pass (`c_plain_attributes` with `moded`, `mode_applied` for the
specifiers); a type name's is ignored, as clang ignores it. clang's errors stand at the attribute:
a declarator other than a name or a type other than an integer, an enum or a floating type
(`mode attribute only supported for integer and floating-point types`), a mode of the other kind
(`type of machine mode does not match type of base type`), msvc's `XF` and `TF` (`unsupported
machine mode`). A mode whose type Dumper A refuses to spell (`TI`'s `__int128`, `TF`'s
`__float128`, `HF`'s `__fp16`, a complex or a vector mode) is refused at the attribute. One on a
pointer's own list is clang's first error above there; one on a tag keeps the refusal of
`ARCHITECTURE_TYPES.md` section 119.

## 130. Asm labels and attributed null statements {#c-subset-attributes}

An asm label (`__asm__("name")` after a declarator) renames the declaration's symbol, which the
C-IR does not carry, so a declaration with one is refused at the label (`no_asm_label`), as Dumper
A refuses it; clang rejects one on a definition first. The attributes are judged as
`ARCHITECTURE_TYPES.md` section 119 says: the calling conventions x86-64 ignores (`stdcall`,
`cdecl`, `fastcall`, `thiscall`, `vectorcall`, `ms_abi`, `sysv_abi`, `regparm`), `sentinel` and
any attribute clang does not know convert dropped, where Dumper A refuses `regparm` (its type
spelling) and `sentinel`. An attributed null statement (`__attribute__((fallthrough));`) stands at
its `;` (`attributed_end`), as clang puts it.

## 131. C library functions {#c-subset-library}

`LIBRARY_BUILTINS` holds the C library functions clang declares itself: the pinned clang's library
builtins of C and GNU C (`LIBBUILTIN` with a header) whose prototypes need no header's type
(`FILE`, `jmp_buf`, `va_list`, `wchar_t` and `_Complex` ones are not in it), spelled for
`c_builtin_spelled`, `size_t` the dialect's. The unit's first declaration of one, not `static` and
not a definition, meets the library's type as clang merges it (`c_library_redeclared`), as Dumper
A lowers it: the library's type itself, or one with no prototype compatible with it (the same
result, no `...`, every parameter its own promoted type), takes the library's prototype as its
composite (`extern void exit();` is `void (int)`), its declaration listing those parameters
unnamed; any other type has the library's interned first, as Dumper A reads it before the
declaration, and keeps its own, and another integer result (`int strlen(char *)`, `_Bool` aside)
types each call by the library's result converted to the declared one (`IntegralCast`) until a
definition of the name, which makes it the program's function, as Dumper A erases it there. A
prototype with other parameters (a data pointer for a data pointer aside) or another result than
one integer for another is refused, as Dumper A refuses it. The value of a function redeclared
with another integer result, other than as a callee (a parenthesized one, `(f)(1)`, is a callee too,
`paren_callee`), is Dumper A's static wrapper of the declared
type (`library_wrapped`): `<tu>__<name>__fn`, its C name `<name>__fn` free among the file-scope
names, made at the first value and appended to the declarations there, parameters `a0..`, its body
returning the library's call converted; a redeclaration without a prototype refuses the value, as
Dumper A refuses it. A block declaration of one binds the
library's function with no declaration of its own, as Dumper A binds clang's implicit one, and
is refused with another type (`c_library_kept`); a file-scope object of a library function's name,
not `static`, is clang's error, as clang declares the function first; a `static` one declares no
library function in clang and is the unit's own object.
