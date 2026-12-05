#define foo _Pragma("pack(push)")
#pragma pack(foo)
struct S { char c; int i; };
_Static_assert(sizeof(struct S) == 8, "");
