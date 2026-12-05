# frontend Architecture - system headers

Companion to `ARCHITECTURE.md` in this folder; section numbers are unique across the family. It
describes which lines of a unit the directive layer (`ARCHITECTURE_PP.md`) reads as a system
header's, as clang does, and what that changes: which warnings are shown.

## 96. System headers {#pp-system-headers}

Clang shows no warning whose place, the expansion's file location, is a system header's line, and
shows every error there; `#warning` is the one warning it shows there too (clang's
`ShowInSystemHeader`), while `#pragma GCC warning` is hidden. A warning PP places at a macro's use
is placed in the file of the use, so a macro a system header defines warns at its use in a user
file (the `defined` an object-like body brings into an `#if` warns there).

A line is a system header's per inclusion of its file: `PpFile.system_lines` holds the latest
inclusion's switches, system from the first line listed, user from the second, and so on
(`pp_system_line`). An inclusion starts as a system header when the line of its `#include` is one,
or when the file was found in a system folder of the include path - the folders from
`Preprocessor.system_from` on, which `pp_start` takes as `system_from` (clang's `-isystem` folders
follow its `-I` ones, so they are the path's tail); a quoted name found beside its includer takes
the includer's folder, and so its system state. `#pragma GCC system_header` or
`#pragma clang system_header` in an included file makes the lines from its own on a system
header's - its own extra-token warning is hidden -, and the next inclusion of the file starts over.
In the main file the pragma is clang's warning "#pragma system_header ignored in main file" and
changes nothing. A line marker that names a file makes the lines after it a system header's with
flag 3 and a user file's without; a marker with no name and `#line` keep the state.

One gate decides: every directive-layer and expansion diagnostic goes through `pp_add_diag`, which
drops a warning at a system header's line unless the caller says clang shows it there; the lexer's
warnings (`PpDiag.warning`: the look-alike characters, an unterminated literal, an empty character
constant) are dropped the same way when the directive layer consumes their token
(`mark_lexer_diags`). PP prints no line markers, so the flag 3 clang's `-E` writes for a system
header has no counterpart in its output.
