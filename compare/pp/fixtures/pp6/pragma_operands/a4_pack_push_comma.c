#define foo _Pragma("pack(2)")
#pragma pack(push, foo)
struct S { char c; int i; };
_Static_assert(sizeof(struct S) == 8, "");
#pragma pack(pop)
