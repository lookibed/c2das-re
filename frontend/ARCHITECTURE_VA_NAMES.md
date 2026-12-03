# frontend Architecture - `__VA_ARGS__` and `__VA_OPT__` outside a variadic body

Companion to `ARCHITECTURE.md` in this folder; section numbers are unique across the family. It
describes how the directive layer (`ARCHITECTURE_PP.md`) and the expansion
(`ARCHITECTURE_EXPAND.md`) take the two names C reserves for a variadic macro's replacement list
when they stand anywhere else.

## 59. The variadic names outside a variadic body {#pp-va-names}

C99 6.10.3p5 lets `__VA_ARGS__` occur only in the replacement list of a macro whose parameter list
ends in `...`. Clang accepts it anywhere else as an ordinary name - a macro's name, a parameter's,
text, an operand - and gives the `-pedantic` warning "__VA_ARGS__ can only appear in the expansion
of a C99 variadic macro"; `__VA_OPT__` is handled alike with a default warning, "__VA_OPT__ can only
appear in the expansion of a variadic macro". The preprocessor gives both: the names stay names, its
stream is clang's `-E` stream, and each occurrence is a `PpSeverity.warning` (`pp_va_name_warning`)
at clang's place. The `__VA_ARGS__` warning is the one `-pedantic` text the preprocessor gives by
default: the occurrence breaks a constraint of C99 6.10.3p5, and the project lets no violation of
the standard pass silently, so it is given at every occurrence clang `-pedantic` warns at.

- A name read from the source is warned at as it is consumed (`consumed`), the moment section 53
  marks a lexer diagnostic: in text and in a call's argument, kept, dropped or stringified; on a
  `#define` line in its name, its parameter list and the replacement list of any macro but a C99
  variadic one - a named variadic macro (`args...`) included, as clang unpoisons the names for
  `...` alone; on the lines of `#undef`, `#ifdef`, `#ifndef`, `#if` and `defined`, of an `#elif` or
  `#elifdef` read, of `#line` and `#include`. A C99 variadic macro's replacement list is read with
  `va_args_param` set and gives none.
- A pragma's line is checked as its pragma reads it (`pp_pragma_line`), a `#pragma`'s at the name
  and a `_Pragma` operand's at the `_Pragma`, as poisoned names are (`ARCHITECTURE_PP.md#pp-poison`):
  the line of `#pragma GCC poison` gives none, as clang's poison pragma names them unchecked.
- A skipped group gives none, nor does an `#error` or `#warning` line, read as text to its end.
- Tokens a replacement list holds are not read again: a macro body's names were warned at, or not,
  when the `#define` was read, and an expansion handing them out gives none.
- A name `##` forms is warned at as clang warns at it, at the outermost macro name of the call
  (`diag_in_body`), in a C99 variadic macro's expansion too.

A parameter spelled `__VA_ARGS__` is a parameter: the replacement list's `__VA_ARGS__` is replaced
by its argument, and in `(__VA_ARGS__, ...)` the first of the two parameters of that spelling is
the one the body names, as clang reads it.
