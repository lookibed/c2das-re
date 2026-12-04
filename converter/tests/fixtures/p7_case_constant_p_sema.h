/* the macros of p7_case_constant_p_sema.c: a name alone, a call whole, a call inside a body */
#define CPN __builtin_constant_p
#define CPM(x) __builtin_constant_p(x)
#define INSIDE(x) (__builtin_popcount(__builtin_constant_p(x) + 6) + 100)
#define SPLIT(x) (__builtin_popcount(__builtin_constant_p \
    (x) + 6) + 110)
