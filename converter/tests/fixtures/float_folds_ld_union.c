/* a program choosing its view of a long double's bytes by the predefined macros takes the
   -mlong-double-64 build's view */
#include <stdio.h>
#include <string.h>

int main(void) {
#if __SIZEOF_LONG_DOUBLE__ == 16 && __LDBL_MANT_DIG__ == 64
    union { long double v; struct { unsigned long long m; unsigned short e; } p; } u;
    memset(&u, 0, sizeof u);
    u.v = 1.0L;
    printf("x87 m %llx e %x size %zu\n", u.p.m, u.p.e, sizeof u);
#else
    union { long double v; unsigned long long bits; } u;
    u.v = 1.0L;
    printf("dbl %llx size %zu\n", u.bits, sizeof u);
#endif
    return 0;
}
