typedef
#pragma pack(2)
struct S { char c; int i; } T;
_Static_assert(sizeof(T) == 6, "");
