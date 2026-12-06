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
