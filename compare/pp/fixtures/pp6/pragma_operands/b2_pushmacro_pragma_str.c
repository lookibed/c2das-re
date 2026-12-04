#define X 1
#define foo "X" _Pragma("pack(2)")
#pragma push_macro(foo)
struct S { char c; int i; };
_Static_assert(sizeof(struct S) == 8, "");
