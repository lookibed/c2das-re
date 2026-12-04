#define foo _Pragma("message(\"m\")") 4
_Pragma("pack(foo)")
struct S { char c; int i; };
_Static_assert(sizeof(struct S) == 4, "");
