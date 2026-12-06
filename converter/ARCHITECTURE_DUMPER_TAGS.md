# converter Architecture - Dumper A's tags defined again, GNU type keywords and the pinned clang

Companion to `ARCHITECTURE.md` in this folder, continuing section 3 of `ARCHITECTURE_DUMPER.md`.

### A tag defined again in a block {#shared-tags}

C lets a block define a tag again (`struct T { int y; }` inside a block of a function, beside a
file-scope `struct T`), which hides the outer definition until the block ends. The JSON dump
spells both types `struct T`, so its spelling alone cannot tell them apart; libclang can.

- **Naming.** The libclang pass registers every definition. The first definition of a tag
  keeps the tag. Each later one takes the first numbered tag that no record, enum, typedef,
  function or variable of the unit spells (das spells a record's constructor as a call of its
  name): `struct T` again is `struct T1`, or `struct T2` when the program has its own `T1`.
  Its das struct has that name. C scopes a record nested inside another with the outer one,
  and libclang's semantic parent of a nested record is then the unit: it is a file-scope
  record.
- **Units.** The free-name set is per unit. The link merges records of several units by
  spelling (`ARCHITECTURE_LINK.md`): two units' `T1` with one layout and the same field names
  are one das struct, and any difference, field names included, fails the link, naming both
  definitions (`converter/tests/test_link.das`, `numbered_tag_fields`).
- **Declarations.** The walk opens a tag scope for each block (`SCOPE_STMTS`): a compound
  statement, a selection or iteration statement (a `for`'s declarations through its body), and
  each substatement of one (C99 6.8.4p3, 6.8.5p5). When it meets a definition of a tag defined
  more than once, the tag names that record from the definition to the end of the enclosing
  block. A spelled type (a variable's, a cast's, a `sizeof`'s,
  a typedef's) takes the innermost binding, else the file-scope definition. A tag that only
  blocks define, spelled outside them (a file-scope `struct S *h(void)`, a new incomplete type
  in C), fails closed.
- **Expressions.** An expression's type follows its operands, not the scope it stands in:
  `s1.x` inside a block that hides `s1`'s tag is the outer record's member. When the file
  defines a tag more than once, a second libclang walk notes the record each expression's type
  names (through pointers and arrays), keyed by the expression's function and first token (a
  file included in two functions spells two expressions at one token), and the walk reads
  an expression's type from that note alone. Where one tag's notes at the token disagree
  (`(s2.y, &s1)->x`, or a `.def` defining an enum included in two blocks of one function, each
  its own definition), the expression's record is the one libclang gives the node at its site:
  its scope, first token, spelling and ordinal there, as a shared typedef's expression is read
  (`expr_site_records`, `site_record`), where the two walks count the site alike. Neither walk
  numbers an initializer list, which the dump reads as its object's type, and a list item's
  conversion to its own type, which clang's semantic form holds and libclang's walk of the
  source form does not, is its operand's site. An expression with no note at its first token,
  or whose site the walks count apart, fails closed.
- **Members.** A member's type is the record its declaration names through pointers and
  arrays, read before any note or scope: libclang's record of each field (an anonymous member's
  record too), and for a member expression the record of the field it names, by the dump's id
  of the `FieldDecl` (the dump's field declarations, implicit ones included, are libclang's
  fields in order; `note_member_records`). One macro expansion spells the unnamed records of
  several members (`#define TWO union { int a; } u1; union { int b; } u2`) at one location.
- **Type operands.** A tag's scope begins just after the tag in the specifier that defines it
  (C99 6.2.1p7), so within one statement `sizeof(struct T) + sizeof(struct T { int a[3]; })`
  names two records. The same walk notes the records the type operand of a `sizeof` or an
  `_Alignof` names (libclang's references and definitions under the operator, not its operand's
  own expressions), keyed by the operator's first token, and the operand reads that note before
  the block scopes (`note_operand_records`, `scoped_record`).
- **Fields.** A record's fields are read when its type is first reached. A file-scope record
  first reached inside a block (a pointer to it, its definition later in the file) reads its
  fields past the block scopes and past any expression's note, so they name the file-scope tags.
- **Refused declarations.** A block's `struct T;`, or a first `struct T *p` there, declares a
  new incomplete type, and so does a tag defined in a parameter list, which the dump's spelling
  would read as a definition elsewhere. `struct T;` alone fails closed when the file defines the
  tag; the other two fail closed when the file defines it more than once. A first `struct W *b`
  of a tag defined once is that definition, as before (W's one file-scope definition later).

An enum tag defined again in a block is one more such tag: the block's enum is numbered (`enum
E1`), bound from its definition to its scope's end, noted for expressions (a function type's
parameters and result included, `int (*)(enum E)`) and type operands, and anchored like a
record. Its constants bind by location, so the block's `B` hides the file's until the block
ends. An enum whose tag a record of the unit has (`struct E` outside, `enum E` in a block: one
name space of tags) is keyed apart the same way, so the two are two das types
(`share_enum_tags`).

### GNU `typeof` and `__alignof__`

clang resolves a `typeof`, and the dump desugars the whole spelling of a type (`typeof (x)` beside
`int`), but spells one under a declarator by its operand (`typeof (x) *`, `typeof (big)
(typeof(int))`). The libclang pass notes the canonical spelling of every `typeof` under the type of
a declaration (a record's members and their parameters included), a cast and a compound literal,
through pointers, arrays and function types, keyed by clang's spelling of the `typeof`
(`register_typeof`), and the canonical spelling of each such whole type; once the program spells
one, a second walk notes those of every file of the unit (`note_typeofs`), since a header's
declaration gives a program expression its type. A declaration's type that spells a `typeof` is
libclang's canonical type of that declaration, by its key and its spelling (`typeof_decls`), so
`typeof (x) *p` in two functions whose `x` differ is each function's. A `typeof (e)` in the type
operand of a `sizeof` or an `_Alignof`, whose operand expressions the JSON leaves out, is libclang's
type of `(e)`, the operator's child that the file or a macro's body spells after `typeof`, in source
order by the operator's key and, where its instances differ, its instance
(`register_typeof_operands`), paired with the operand's `typeof`s as the source spells them (the
JSON's `qualType`: the desugared `typeof (n)[3]` of `typeof (b)` holds `b`'s
declared type, and of a typedef name its declaration's); where the dump's `typeof`s there do not
pair with those one by one (a `typeof` of a type name beside one), the operand fails closed. Any
other spelling takes a whole spelling's canonical one where every place that spells it whole names
one type, else puts the canonical spelling in the place of each `typeof (...)` before it reads the
text (`without_typeof`), resolving only when every place that spells it names one type. Under a
declarator the type stands as a name of the dump's own read through its canonical spelling
(`typeof_name`), so `typeof (fn) *` and `typeof (arr) (*)[4]` read as clang's pointer to the
function and to the array. An expression's type that spells a `typeof` (`&p` of a `typeof (arr)
*p`, a `va_arg`'s) is libclang's type of the node, where the two walks number it alike
(`ARCHITECTURE_DUMPER.md`, `note_typed_exprs`). A name that only holds the word
(`my_typeof_t`, C23's `typeof_unqual`) is no `typeof`.

GNU `__alignof__` (clang's trait `__alignof`) is the preferred alignment, and of an expression
naming a declaration the declaration's own (`__alignof__(f)` of a function declared
`aligned(256)`), neither of which the interned type tells: its value is the fold of clang's
evaluator over the node (`register_trait_value`, keyed like a `__builtin_constant_p` call). It is
an `alignof_v` with that value, so the emitter spells das's alignment of the type where the two
agree and the value elsewhere (a function's, an aligned declaration's). Two at one key that clang
values apart are each their instance's ([instances](#instance-keys)). `sizeof` and `_Alignof` of a function
type or of `void`, GNU extensions, take clang's value the same way (`dump_clang_trait`): a size of
1 and the target's alignment, never the pointer width the interned type would give.

### Records clang's dump declares nowhere {#unwalked-records}

clang's dump writes a block's record definition only in its declaration statement, so one that the
operand of a `typeof`, a `sizeof`, a cast or a compound literal defines in a block, or a function's
parameter list, has no node the walk anchors. The libclang pass knows such a record by where it first
meets it, outside a declaration statement (`anchor_unwalked`); it and every record nested in it are
anchored where the walk first interns them, as an external record is. Such a record whose tag the file
defines again hides the other definitions, for a typedef or a member that spells the tag alone, from the
statement holding it to the end of the innermost block around it (`open_unwalked_tags`), as a declaration
statement's definition does: an `if`'s condition's
ends with the `if`, a non-compound substatement's with the substatement;
the dump spells its variable's type by the tag alone. A record a statement expression's block
defines is met in a declaration statement, which the dump does not write where the statement
expression is a `typeof`'s operand: the libclang walk counts the statement expressions it stands in,
and such a record is anchored where it is first interned too, its declaration statement, where the
dump writes one, adding no second declaration (`anchor_type`). Its tag ends with that block, and a
block variable's type names it past the block, so the variable's type is libclang's record, noted
at the declaration's first token (`decl_records`, read by `scoped_record`). Every other block record
is declared where the dump walks its declaration statement, and at file scope the dump declares every
record, so no record reaches the text undeclared. A block's enum is anchored alike
(`register_walked_enum`, `enum_type`), and the walk enters a program typedef, under which a
`typeof`'s operand defines a record or an enum.

### Folded builtins {#folded-builtins}

`__builtin_classify_type(e)` and `__builtin_types_compatible_p(T, U)` are the `int_lit` of clang's
value, never derived here: the libclang pass evaluates the node (`register_trait_value`, the key
and the table `__alignof__` uses) and the dump's node reads it (`dump_folded`), so the operand of
the first is neither dumped nor evaluated, as C leaves it. libclang shows the trait as an
unexposed expression, which the pass knows by the text at its spelling location (`spells_types_compatible`).
Two at one key (one macro expansion spelling both from one token, or two inclusions of one file)
that clang values apart are each their instance's ([instances](#instance-keys)), an implicit
conversion of a trait, unexposed as well, not counted (`wraps_own_location`); a node the pass gave
no value (a trait spelled by token pasting) fails closed, and so does `__builtin_classify_type` of a
`_Bool`, which clang values 4 and GCC 1. `__builtin_choose_expr(c, a, b)` (clang's
`ChooseExpr`) is the operand clang chose, by the value the dump gives the `ConstantExpr` over
`c`: the node of `a` or of `b` itself, an lvalue where it is one, and neither `c` nor the other
operand is dumped; a condition with no value fails closed. A call is `__builtin_classify_type` or
`__builtin_constant_p` only where its callee is clang's builtin declaration: a parameter, a local
or a global the program names alike is that declaration, called indirectly (`calls_builtin` in the
libclang pass, `callee_is_builtin` in the dump).

### Instances of one location {#instance-keys}

The pass and the dump meet at a location key (an expansion and a spelling offset), which names a
place in a file, not in the unit: every inclusion of a file, and every expansion of one macro
argument a body names twice, gives its declarations and references the same key. A table of a
family whose instances differ by inclusion (a block's `typedef T *T` in a `.def` included under
two outer `T`s, an enum constant a `.def` names under two enums) is keyed by the key and the
instance: the pass collects every cursor of the family at a key, a repeat visit of one cursor
dropped (`clang_equalCursors`), and orders them by `clang_isBeforeInTranslationUnit`, which
orders two inclusions as the preprocessor read them and two expansions of one argument as the
expansion spells them (equal locations keep the visit order), two in one initializer list holding a
designation by their places in the object (`ARCHITECTURE_DUMPER_FOLDS.md`, designated places); the dump numbers the family's nodes
at each key in tree order, each node id once, before the walk. A node's instance is its ordinal
at its key. Where the pass meets the key and the two counts differ, or the ordinal has no cursor,
the node fails closed at its location; a key the pass never meets pairs nothing, as before.
A designation's index expressions (`[n - 1] = ...`) are the syntactic form's alone, which libclang
walks; the dump writes an initializer list's semantic form, which holds none of them, so the pass
counts no enum constant reference nor trait under them (`designated_value`), nor under the
expressions of a type a cursor spells (`sizeof(char[n])`, a cast's or a compound literal's type,
an array bound), which the JSON leaves out as the case labels' walk does (`in_type_operand`).
Families keyed so: typedef declarations (`TypedefDecl`), enum definitions (`EnumDecl` with
enumerators), record definitions (`RecordDecl` with `completeDefinition`), and references to enum
constants (`DeclRefExpr` whose declaration is an `EnumConstantDecl`), each naming its own enum's
instance, `offsetof` expressions (`OffsetOfExpr`) at a key whose types or members differ, and
`__builtin_constant_p` calls at a key whose answers differ. Two unnamed enums or records at one location, which clang spells alike as
`(unnamed at f:l:c)`, are a tag defined again ([shared tags](#shared-tags)), each unnamed still,
and a member names its own (the Members bullet there); at
file scope one names the declarations that follow it, up to the next; the values of `sizeof`-like traits
(`UnaryExprOrTypeTraitExpr`, `TypeTraitExpr`, a `__builtin_classify_type` call) are paired so only at
a key whose instances clang values apart, since libclang also walks a trait inside a declarator's
array bound, which the dump does not write: a key where all agree keeps its one value. The
`typeof` operands of a `sizeof` or an `_Alignof` type operand are keyed by that trait's instance
too, and read so only where the key's instances differ (one `.def` included under two `T`s).

### glibc's `jmp_buf` tag

glibc's `jmp_buf`, which the own `<setjmp.h>` keeps, `struct __jmp_buf_tag[1]`, and the bare tag
`struct __jmp_buf_tag` are the one opaque record `jmp_buf` of one `int` field, which the lowering
spells as the protocol's `CJmpBuf`; a spelling built over them is read as any other, down to that
record: the decay `struct __jmp_buf_tag *` and a pointer to the array, `(*)[1]`, are a pointer to
it, and a function taking one (`void (struct __jmp_buf_tag *)`) is a function; a main-file
definition of `struct __jmp_buf_tag` (a file that includes no header declares glibc's tag itself)
adds no record.

### The pinned clang {#clang-pin}

Every dump, Dumper A's or Dumper C's, runs the clang `default_clang()` names (the libclang
archive's `bin/clang` under `PATH_TO_LIBCLANG`, else `clang` on PATH) or the one the caller
passes, and reads that clang's AST and predefined state, so a clang of another major version than
the libclang `VERSIONS.md` pins (`libclang: LLVM <version>`, the line preflight's `env` gate
reads) dumps another program with no error. The pipeline refuses such a dump before clang runs
(`pinned_clang_refusal`), naming the clang's path, its version and the pin, and how to select the
pinned one; the major version decides, as the AST and the predefined state change with it. The
pin is read from `VERSIONS.md` at run time, and each clang's `--version` is asked once a process, again after a failed or timed-out query.
