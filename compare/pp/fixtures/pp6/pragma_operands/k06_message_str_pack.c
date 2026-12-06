#define foo "m" _Pragma("pack(2)")
#pragma message(foo)
struct S { char c; int i; };
_Static_assert(sizeof(struct S) == 8, "");
