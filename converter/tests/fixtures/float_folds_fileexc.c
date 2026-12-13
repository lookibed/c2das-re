#include <stdio.h>
#include <string.h>
#include <math.h>
static void b(const char *n, double d) { unsigned long long u; memcpy(&u, &d, 8); printf("%s %016llx %a\n", n, u, d); }
static void fb(const char *n, float f) { unsigned u; memcpy(&u, &f, 4); printf("%s %08x %a\n", n, u, (double)f); }
static void bp(const char *n, const double *p) { unsigned long long u; memcpy(&u, p, 8); printf("%s %016llx\n", n, u); }
static void ip(const char *n, long long v) { printf("%s %lld\n", n, v); }
#pragma clang fp exceptions(strict)
static void f(void) {
    double l = 0.0 / 0.0;
    b("fe_local", l); b("fe_arg", 0.0 / 0.0);
}
int main(void) { f(); return 0; }
