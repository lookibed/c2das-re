#define foo ) _Pragma("pack(2)")
#pragma pack(4 foo
struct S { char c; int i; };
_Static_assert(sizeof(struct S) == 8, "");
