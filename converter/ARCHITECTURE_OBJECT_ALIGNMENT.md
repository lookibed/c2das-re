# converter Architecture - an object's alignment

Companion to `ARCHITECTURE.md` in this folder, continuing section 3 of `ARCHITECTURE_DUMPER.md`
(attributes) and the frontend's `ARCHITECTURE_TYPES.md` (`aligned`).

### What das places an object at, and what both dumpers refuse {#object-alignment}

The C-IR holds no object's alignment: an `aligned` on an object, its own or its type's typedef's,
changes where the object is placed, not any layout, so the marshal-only rule for aligned TYPES
(`docs/c-feature-matrix.md`, `packed/aligned/_Alignas`) does not reach it. The converted object is a
das module global (a file-scope object, a block's `static` hoisted out, a file-scope compound
literal) or a das local (an automatic object, a block's compound literal, a parameter whose address
the body takes), and das places it as follows on the four tiers (daScript d1a56bff29):

- a global sits at a 16-byte multiple of the globals block (`src/ast/ast_simulate.cpp` rounds each
  global's offset to 16), whose base is at least 16-aligned (`src/runtime/context.cpp`,
  `das_aligned_alloc16` in `include/daScript/misc/platform.h`); the JIT and exe address it inside
  the same block (`src/builtin/jit_runtime.cpp`) and AOT as `__context__->globals + offset`
  (`include/daScript/simulate/aot.h`): `STATIC_OBJECT_ALIGN`, 16;
- a local is a 16-aligned stack slot under the interpreter (`src/ast/ast_allocate_stack.cpp`) and an
  `alloca` aligned 16 under the JIT and exe (`modules/dasLLVM/daslib/llvm_jit.das`), but under AOT a
  plain C++ local of a struct with no `alignas` (`daslib/aot_cpp.das`), so the alignment every tier
  gives is the type's own.

The alignment an object needs is the larger of its own largest `aligned` and an `aligned` typedef's
its type names (through typedefs and as an array's element); the type's clang alignment does not
enter. `object_alignment_refusal` states the rule both dumpers read: an object of static storage
converts while that alignment is at most `STATIC_OBJECT_ALIGN` or its type's, an automatic one while
it is at most its type's; past that the object is refused with one text, ``<name>`: an alignment of
<N> past the <G> a static object is placed at (fix queue row 295)` (for an automatic object `an
automatic object of its type`), each dumper's own ending after it. Dumper C refuses such an object where a reference takes its
address or where it has external linkage, since another unit of the program may take its address
(`references_unread`); nothing else observes an object of internal or no linkage, since `_Alignof`
and `__alignof__` fold to clang's constants and offsets are clang's. Dumper A has no address
analysis and refuses at the declaration, so an object of internal or no linkage past the guarantee
whose address the unit never takes is a named divergence: Dumper A refuses it, Dumper C converts it.
The typedef an object's type names is also the one a `__typeof__` names: of a type name, or of an
expression whose type is written with it, a name's declared type or a dereference's pointee
(`c_written_alignment` in Dumper C, clang's type in Dumper A); a typedef of such a `__typeof__`
keeps it. Dumper C types a cast by its canonical type, so an object whose type a `__typeof__` of a
cast names converts there with the alignment dropped, where Dumper A applies the rule (fix queue
row 312's hand-in names it). A parameter of a definition is an automatic object, refused at its own
largest `aligned` where that one alone places it past its type's alignment, else at its name;
Dumper A refuses it at the declaration, so a raised parameter whose address the body never takes
is the same named divergence. A compound literal is an object with no name: outside every function
of static storage, any other one automatic. Both dumpers decide it at the literal, whatever the
expression around it does - `&`, an array's decay, a member's address or a value read alone - and
refuse it at its opening parenthesis with `a compound literal` in place of the name, so they
agree on every literal; one read only as a value is refused though nothing observes its address. Dumper A refuses
`_Alignas` and any alignment attribute not spelled `aligned` or `__aligned__` (`gnu_aligned_value`
reads the spelling at the attribute's location), and an `aligned` typedef whose value the dump does
not give.
