# converter Architecture - Dumper A's pragma section names from clang's text dump

Companion to `ARCHITECTURE.md` in this folder, continuing section 3 of `ARCHITECTURE_DUMPER.md`
(attributes and asm).

### A pragma whose operands give no name {#dumped-section-names}

A `#pragma clang section` spelled so that neither its line nor libclang's expansion records give
the dumper its operands - `_Pragma(#x)` of an argument that is itself a macro, an operand or the
`_Pragma` operator built by token pasting - is read from clang's text dump, the only view that
prints the implicit attribute with its decoded name (`PragmaClangDataSectionAttr ... Implicit
".init_array"`; the bss, rodata, relro and text kinds alike). `dumped_section_name` runs it once
per unit, with the JSON dump's arguments (the frontend and input flags, `-working-directory`, the
entry overlay), on the first such attribute of an emitted declaration with no `section` of its
own; a unit with none runs no second clang (`text_dumps` counts the runs). `read_text_sections`
keys each implicit name by its declaration, the nearest `...Decl` line above it at a lower depth,
by that declaration's spelling place (`file:line:col`, the file as the JSON dump names it); the
dump omits a place's file and line where they repeat the last place it printed (`col:C`,
`line:L:C`), over every range and declaration place in print order, and the reader carries them
the same way. A table name is then refused at the pragma as a read one; another name converts.
A declaration the dump gives no name for converts as without the pragma.

### msvc's allocate and segment pragmas

On msvc `__declspec(allocate("<name>"))` writes the same `SectionAttr` as `section`; the
declaration's printing spells it `__declspec(allocate("<name>"))`, and `register_section` reads
the name from either spelling, so a `.CRT$X*` table is refused at the attribute as a `section`
one and any other name converts. A written section whose name no printed spelling gives converts
as main does, the attribute dropped; none is known.

### msvc's segment pragmas {#msvc-segments}

`#pragma data_seg`, `bss_seg` and `const_seg` place an object by an implicit `SectionAttr` clang
gives the declaration, located at the pragma's keyword; clang alone decides which object takes
it (an uninitialized pointer under `bss_seg` takes none, a `data_seg()` reset or a `pop` ends
it). Its name is printed only by clang's text dump (`SectionAttr ... Implicit allocate
"<name>"`), read as the pragma-section names are (`dumped_section_name`).
`check_segment_pragma` refuses an emitted variable's `.CRT$X*` table at the pragma; another
name converts. A function's (`code_seg`) places code, no pointer, and is not checked;
`init_seg` gives a C unit no attribute.
