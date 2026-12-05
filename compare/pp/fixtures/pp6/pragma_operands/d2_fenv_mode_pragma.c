#define foo FE_UPWARD _Pragma("pack(2)")
#pragma STDC FENV_ROUND foo
struct S { char c; int i; };
_Static_assert(sizeof(struct S) == 8, "");
