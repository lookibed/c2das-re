#define V _Pragma("pack(2)")
#pragma STDC FP_CONTRACT V
struct S { char c; int i; };
_Static_assert(sizeof(struct S) == 8, "");
