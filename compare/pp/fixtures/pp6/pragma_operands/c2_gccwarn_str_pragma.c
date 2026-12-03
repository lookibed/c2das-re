#define foo "w" _Pragma("pack(2)")
#pragma GCC warning foo
struct S { char c; int i; };
_Static_assert(sizeof(struct S) == 8, "");
