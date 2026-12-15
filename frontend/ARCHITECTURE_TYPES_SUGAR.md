# frontend Architecture - typedef and typeof entries of the type pool

Companion to `ARCHITECTURE_TYPES.md` in this folder; section numbers are unique across the family.
It describes how `c_types.das`'s pool holds a type as written beside its canonical type, the way
clang's `QualType` carries a sugared type and its canonical one.

## 132. Sugar entries {#c-types-sugar}

A pool type is canonical or sugared. A use of a typedef name in a specifier makes its typedef entry
(`named_type`), over the type the name is bound to where the use stands, so a block's own typedef
of a name and the outer one are two entries of one symbol; a `typeof` of a type name or of an
expression makes a `typeof` entry over its type. msvc's `__builtin_va_list` is an entry of its own
over `char *` (`C_SUGAR_VA_LIST`, section 134); linux's makes none. A typedef entry
(`c_sugared`, keyed `td:<symbol>:<target>`) names a pool type by a typedef name's symbol, a
`typeof` entry (keyed `typeof:<target>`, `CTypes.sugar_of` `C_SUGAR_TYPEOF`) by a `typeof`; each
holds a copy of its target's `CirType` and its target's qualifiers, `CTypes.written` its target as
written, `CTypes.sugar_of` what names it (-1 for any other entry). A pointer, an array or a
function whose parts are not all canonical is an entry of its own, keyed by its parts as written. A
qualified type's entry is keyed by its base as written, which `written` holds, so `const T` keeps
`T`; an array's qualifiers still go to its element, and a function type's parameters drop their
qualifiers, a parameter with none kept as written. Where specifiers write a qualifier over a typedef
name that this loses - one over a typedef of an array, or one the typedef's type already carries
(`const CI`, else `CI` itself) - `c_spelled_qualified` makes an entry of its own, a copy of the
qualified type with its `written`, its `CTypes.spelled_over` the typedef entry and its
`CTypes.spelled_quals` the qualifiers written, which only the printer reads.

`CTypes.unqualified` of every entry is its canonical type without qualifiers, every part
canonical, so a test of type identity through `unqualified` takes a sugared type for its canonical
one, and `CTypes.quals` holds every qualifier the type carries, through its typedef entries.
`c_canonical` is clang's `getCanonicalType`: the canonical unqualified type with those qualifiers;
`c_same_type` is clang's `hasSameType`, one canonical type, which an implicit conversion
(`c_implicit`) and the expression builders' tests of an operand against a type compare by.
A canonical type is its own canonical type, and building a canonical type adds no sugared entry,
so a pool without typedef or `typeof` entries is the pool of canonical types alone.

The table holds canonical types, as Dumper A desugars every node's type (`ARCHITECTURE_TYPES.md`
section 24): `c_types_use` of a type that is not its own canonical type is the use of its
canonical type, but where its spelling names an opaque record (sections 133 and 134).

A typedef name declared again in the scope that binds it names the same type when the two
canonical types are one pool type (C11 6.7p3), so `typedef int T; typedef T U; typedef int U;` is
taken. Otherwise `c_typedef_redefinition` gives clang's `typedef redefinition with different types`
at the second name, each type quoted as clang quotes it, a typedef entry as `'T' (aka '...')`; a
pair with a qualifier or a type `clang_type_text` does not spell is clang's rejection at that name.

## 133. Spellings that name an opaque record {#c-types-spelled}

Dumper A reads a type from clang's desugared spelling, which strips the typedef names at the top
of a type only, and reads a typedef name or a `typeof` inside it by its canonical type. A spelling
names glibc's `jmp_buf` record differently from the canonical type in one shape: an array of one
`struct __jmp_buf_tag` whose element a typedef name spells (`typedef T B[1]`, `T` the record) is
`T[1]`, an array of the record, where the canonical `struct __jmp_buf_tag[1]` is the record
itself (`ARCHITECTURE_SUBSET.md` section 127). `spelled_base` reads a type as Dumper A reads its
spelling (qualifiers stripped, at the top its typedef names too, a typedef name in a part or a
`typeof` anywhere its canonical type), `jmp_named` finds that shape at the top or in a part, and
`spelled_use` writes such a type from its spelled parts: the array of the record, a pointer, an
array or a function holding it built around it; every other part is its canonical type's use. So
`B`, `const B`, `B v` and `T a[1][1]` hold the array of the record, `B *` and a `B` parameter,
which spell `B` in a part or adjust it to `T *`, the record.

## 134. msvc's `va_list` {#c-types-va-list}

Under msvc clang's `__builtin_va_list` is `char *`, and the pool holds it as an entry over `char *`
(`va_builtin`, `CTypes.va_sugar`), so `*ap`, `ap + 1`, `ap[0]`, `sizeof`, a comparison and an
assignment either way with a `char *` are typed as on any `char *`. Dumper A writes a node's type as
the opaque `va_list` record wherever clang's type of the node is spelled by that name, and by its
canonical type everywhere else. The rule that reproduces its table: a type whose qualifiers and
typedef names at the top lead to the entry, no `typeof` among them (`c_va_named`), is the record; a
`typeof` of the list, a `char *` declared so and the type of `*ap` or `ap[0]` are the canonical
`char *` or `char`; a function type with a `va_list` part is built from its parts, so the part is the
record; a pointer to a `va_list` or an array of them is Dumper A's own refusal (`c_va_held`,
`va_parts_use`). The expressions keep the name where clang does: a read of the list
(`LValueToRValue`) and an assignment to it are typed by the list's type without its qualifiers, a
read of a type that holds it (a pointer to a function taking one) likewise (`unq_value` in
`c_exprs.das`), pointer arithmetic by its pointer operand's type, a null pointer
constant compared with it is converted to that type. A subscript's base is the operand Dumper A's
table holds a pointer or the `va_list` record for, so `ap[0]` is written with `ap` as the base and `0` as the index.

## 135. Printing a type as clang does {#c-types-print}

`c_type_print` (`c_exprs.das`) writes a pool type around a declarator text as clang's type
printer does, reading the entries as written: a typedef entry is its name without its target's
qualifiers, after the qualifiers written over it (a qualified entry's qualifiers less its base's:
`const T`, `restrict IP`; an entry's `spelled_quals` over its `spelled_over`: `const CI`, `const A`), with
no parentheses around a pointer to it (`F *` for a typedef of a function type); msvc's
`__builtin_va_list` entry is that name and linux's `va_list` record `struct __va_list_tag`; a
pointer, an array and a parenthesised declarator are printed from the entry's parts as written
(`T (*)[2]`, `T *const`); any other type by its keyword or tag, `void` too, whose pool entry
carries no spelling. A function type is `?`, the pool
keeping no prototype flag. `__PRETTY_FUNCTION__` (`ARCHITECTURE_SUBSET.md` section 128) prints the
result type as written and each parameter by its declaration's type, an array or function
parameter by its adjusted type with the declaration's qualifiers (`buf8 b` is `byte *`). A
signature spelling `typeof` (the pool keeps no text of it) or a record body (clang prints its place)
is refused before printing.
