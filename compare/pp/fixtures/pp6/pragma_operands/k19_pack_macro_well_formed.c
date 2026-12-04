#define N 2
#define A push
#pragma pack(N)
struct S { char c; int i; };
_Static_assert(sizeof(struct S) == 6, "");
#pragma pack(A, 4)
struct T { char c; int i; };
_Static_assert(sizeof(struct T) == 8, "");
#pragma pack(pop)
struct U { char c; int i; };
_Static_assert(sizeof(struct U) == 6, "");
