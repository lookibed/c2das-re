struct S { char c;
#pragma pack(2)
int i; };
_Static_assert(sizeof(struct S) == 8, "");
