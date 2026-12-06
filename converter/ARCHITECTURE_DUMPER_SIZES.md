# converter Architecture - Dumper A's parameter size expressions

Companion to `ARCHITECTURE.md` in this folder, continuing section 3 of `ARCHITECTURE_DUMPER.md`.

### The sizes a definition evaluates on entry {#entry-sizes}

C99 6.9.1p10 evaluates the size expression of every variably modified parameter of a function
definition on each entry, in parameter order, before the body: `int f(int a[t(1)])` calls `t` on
every call although `a` is a pointer in the body. clang's AST keeps the size only inside the
parameter's type, which its JSON dump prints as text, so the dump alone does not give the
expressions. Dumper A gets them from clang itself, typed in the scope C gives them:

- The libclang pass (`register_entry_sizes`) finds, per definition, each parameter whose type is
  an array with a non-constant outer bound and no variably modified element. Per such parameter it
  forms one helper, `static void __c2das_size_<offset>(<earlier parameters>, int
  (*__c2das_bound)[<size>]) { <size>; }`, to append right after the definition's `}`. The earlier
  parameters are those declared before it, by their tokens on one line (`token_text`: joined by
  blanks, comments left out, a line splice inside a token dropped; K&R: `__typeof__` of their type
  and their name), so the size sees them and not the later ones, the body's names or the function.
- The size's text is the token stream libclang gives for the parameter's extent
  (`bound_text`): the tokens between the first `[` or `<:` past the name at the declarator's
  nesting and the matching `]` or `:>`, past `static` and the qualifiers C allows there, comment
  tokens left out, joined by blanks. A bracket inside a literal, a comment and a line splice are
  then not separate cases.
- The unit is dumped again by a fresh Dumper (`redump_with_entries`) through a `-ivfsoverlay`
  whose copy of each file holds its helpers. A helper sits after the `}` with no line break, so
  no line of the copy moves; on the `}`'s line the columns past a helper move in the copy by its
  length, and the re-dump reads them back (below); a helper holding one is an internal error of the writer
  (`write_entry_overlay`), naming the definition. A helper's name is its file's index in the overlay and
  its parameter's offset in the copy, `__c2das_size_<index>_<offset>`: the source offset plus the
  length of the helpers inserted at earlier `}`s, since the re-dump reports offsets in the copy,
  and the index since a header and the main file, or two headers, can hold a parameter at one
  offset. A unit with no variably modified parameter writes no copy and is dumped once
  (`libclang_passes`, `entry_overlays` count both); one whose sizes have no effect is dumped
  twice, its C-IR the same.
- No column of the copy reaches the C-IR or a message: the overlay records, per helper, its columns
  on its line and the column of each token of its two copies of the size; a place inside a helper
  reads back as the source's place of the token it lies in, a place past helpers on their line
  with their lengths taken off (`source_place`). The re-dump's places enter there: a node's
  (`loc_of`), a cursor's (`cursor_loc`) and a clang diagnostic's (`diagnostic_text`); offsets and
  the keys built from them stay the copy's, which the copy's text is read by.
- The re-dump drops the helpers from the C-IR and takes each one's statement as the entry
  expression (`entry_expressions`), in the parameters' declaration order, each of the helper's
  parameters standing for the definition's parameter of its name (a K&R helper lists them in the
  identifier list's order, which the declaration list may change). An expression that may have an effect - anything
  but a literal, an enumerator, a non-volatile object, a folded `sizeof` or `_Alignof`, a cast,
  `?:` and the unary and binary operators other than `++`, `--` and the assignments over such
  operands (`entry_has_effect`) - opens the body as an expression statement located at the
  body's `{`. A pure size adds nothing, so its C-IR equals the one-pass dump's.
- A parameter that would shadow a file-scope name a size before it reads takes a free name
  (`free_fn_name`), so the body's statement still reads the file-scope object. Dumper C names it
  the same way (`frontend/c_ir.das`, `entry_safe_name`); the entry statements of both dumpers
  are one C-IR.
- In the re-dump the libclang pass also compares (`check_entry_bound`) the bound clang prints for
  each variably modified parameter with the one it prints for the helper's `__c2das_bound`. The
  helper's text is expanded after the definition's `}`; a macro defined again before it expands
  another size there. Such a mismatch is refused at the size (queue row 129); a size that holds
  `__LINE__` or `__COUNTER__`, whose value at the size's place the conversion does not read, is
  refused naming it.
- A size that may have an effect and holds a `PredefinedExpr` (`__func__`, `__FUNCTION__`,
  `__PRETTY_FUNCTION__`, a macro's expansion included) is refused at the size
  (`entry_expressions`, queue row 129): typed in the helper it reads the helper's name, where clang
  gives the name outside any function. A pure size adds no statement, so it converts.
- A size whose brackets a macro spells, or whose definition a macro expands or spreads over
  files, has no text of the file to open the definition with: one whose size may have an effect
  (`cursor_has_effect`, the syntax alone) is refused at the size (queue row 129).
- An inner bound or a pointer to a variable-length array keeps a variably modified type, which
  the dumper refuses by its type (`docs/very-detailed-plan.md`, C99 minus VLAs), as Dumper C
  does; so is a size naming a variable-length array type (`sizeof(int[n])`), at that type's size,
  as in a body.

### Where the helper cannot read the definition {#entry-refusals}

The helper's text after the `}` reads the macros as they stand there. `place_entry_sizes` keeps a
definition's helpers off the overlay where that text would not read the definition's parameters,
and refuses such a definition at its size when a size may have an effect (`cursor_has_effect`);
with pure sizes, which add no entry statement, the definition takes no helper and converts:
- the definition's file shows, between its start and its `}`, a `#define` or `#undef` of a name
  the earlier parameters' text spells, or of a name the file's `#define` lines of such a name
  spell, or an `#undef` of a name the size spells that no later `#define` before the `}`
  restores (`macro_redefined_in_body`; a size's macro defined again is the bound comparison's);
- two definitions put sizes at one offset past one `}`: the file is included more than once, and
  one text after the `}` serves every inclusion.
In the re-dump a helper parameter that names no parameter of its definition or has another
canonical type (`entry_types_agree`; a macro a header included in the body defines again) is
refused at the size of a size that may have an effect, and an error clang gives the re-dump is
never shown: it is refused at the size of the helper it lies in, or the last one before it in
its file (`entry_error_size`), with no helper name or column of the copy.
