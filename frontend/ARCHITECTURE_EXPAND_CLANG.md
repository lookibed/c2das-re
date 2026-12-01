# frontend Architecture - where the macro expansion differs from clang

Companion to `ARCHITECTURE_EXPAND.md` in this folder (the macro expansion, sections 29 to 36 and 55
to 57); this file holds section 37.

## 37. Known differences from clang

A nesting deeper than section 30's 1 MB stack holds overflows it where clang's own stack still
holds. A directive met while looking for a call's `(` is done before the name is handed out, so a
`#pragma` there is placed one token earlier than clang's `-E` prints it. `defined` produced by a
macro in an `#if` line is taken without clang's warning "macro expansion producing 'defined' has
undefined behavior".
