#define foo _Pragma("pack(2)") 4
#pragma pack(foo)
struct S { char c; int i; };
_Static_assert(sizeof(struct S) == 8, "");
