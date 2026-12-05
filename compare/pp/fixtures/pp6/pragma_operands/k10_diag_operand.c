#define foo ignored "-Wunused-variable"
#define bar _Pragma("pack(2)")
#pragma clang diagnostic foo
#pragma GCC diagnostic bar
struct S { char c; int i; };
_Static_assert(sizeof(struct S) == 8, "");
