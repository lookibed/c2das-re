# frontend Architecture - typedef and typeof entries of the type pool

Companion to `ARCHITECTURE_TYPES.md` in this folder; section numbers are unique across the family.
It describes how `c_types.das`'s pool holds a type as written beside its canonical type, the way
clang's `QualType` carries a sugared type and its canonical one.

## 132. Sugar entries {#c-types-sugar}

A pool type is canonical or sugared. A use of a typedef name in a specifier makes its typedef entry
(`named_type`), over the type the name is bound to where the use stands, so a block's own typedef
of a name and the outer one are two entries of one symbol; a `typeof` of a type name or of an
expression makes a `typeof` entry over its type. `__builtin_va_list` makes none. A typedef entry
(`c_sugared`, keyed `td:<symbol>:<target>`) names a pool type by a typedef name's symbol, a
`typeof` entry (keyed `typeof:<target>`, `CTypes.sugar_of` `C_SUGAR_TYPEOF`) by a `typeof`; each
holds a copy of its target's `CirType` and its target's qualifiers, `CTypes.written` its target as
written, `CTypes.sugar_of` what names it (-1 for any other entry). A pointer, an array or a
function whose parts are not all canonical is an entry of its own, keyed by its parts as written. A
qualified type's entry is keyed by its base as written, which `written` holds, so `const T` keeps
`T`; an array's qualifiers still go to its element, and a function type's parameters drop their
qualifiers, a parameter with none kept as written.

`CTypes.unqualified` of every entry is its canonical type without qualifiers, every part
canonical, so a test of type identity through `unqualified` takes a sugared type for its canonical
one, and `CTypes.quals` holds every qualifier the type carries, through its typedef entries.
`c_canonical` is clang's `getCanonicalType`: the canonical unqualified type with those qualifiers;
`c_same_type` is clang's `hasSameType`, one canonical type, which an implicit conversion
(`c_implicit`) and the expression builders' tests of an operand against a type compare by.
A canonical type is its own canonical type, and building a canonical type adds no sugared entry,
so a pool without typedef or `typeof` entries is the pool of canonical types alone.

The table holds canonical types only, as Dumper A desugars every node's type
(`ARCHITECTURE_TYPES.md` section 24): `c_types_use` of a type that is not its own canonical type
is the use of its canonical type.
