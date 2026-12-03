#define P _Pragma("pack(2)") _Pragma("pack(4)")
P
struct S { char c; int i; };
_Static_assert(sizeof(struct S) == 8, "");
